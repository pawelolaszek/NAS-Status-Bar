import SwiftUI
import AppKit
import NetFS
import Combine

@MainActor
final class NASManager: ObservableObject {
    enum ConnectionStatus: Equatable {
        case disconnected
        case connecting
        case connected(volumeURL: URL)
        case error(String)
        
        var isConnected: Bool {
            if case .connected = self { return true }
            return false
        }
        
        var title: String {
            switch self {
            case .disconnected:
                return "Disconnected"
            case .connecting:
                return "Connecting..."
            case .connected:
                return "Connected"
            case .error(let msg):
                return "Error: \(msg)"
            }
        }
        
        var color: Color {
            switch self {
            case .connected:
                return .green
            case .connecting:
                return .orange
            case .disconnected, .error:
                return .orange // Amber
            }
        }
        
        var nsColor: NSColor {
            switch self {
            case .connected:
                return .systemGreen
            case .connecting:
                return .systemOrange
            case .disconnected, .error:
                return .systemOrange // Amber
            }
        }
    }
    
    // Stored settings
    @Published var serverURLString: String {
        didSet {
            UserDefaults.standard.set(serverURLString, forKey: "nas_server_url")
            refreshStatus()
        }
    }
    
    @Published var autoConnectOnLaunch: Bool {
        didSet {
            UserDefaults.standard.set(autoConnectOnLaunch, forKey: "nas_autoconnect")
        }
    }
    
    @Published var showDriveIcon: Bool {
        didSet {
            UserDefaults.standard.set(showDriveIcon, forKey: "nas_show_drive_icon")
        }
    }
    
    @Published private(set) var status: ConnectionStatus = .disconnected
    @Published private(set) var mountedVolumeURL: URL? = nil
    @Published private(set) var lastCheckDate: Date = Date()
    @Published var isEditingSettings: Bool = false
    
    private var monitorTimer: AnyCancellable?
    private var notificationTokens: [NSObjectProtocol] = []
    
    init() {
        let savedURL = UserDefaults.standard.string(forKey: "nas_server_url")
        // Default to detected NAS or standard default
        self.serverURLString = savedURL ?? "smb://10.0.0.86/NASFiles"
        self.autoConnectOnLaunch = UserDefaults.standard.object(forKey: "nas_autoconnect") as? Bool ?? true
        self.showDriveIcon = UserDefaults.standard.object(forKey: "nas_show_drive_icon") as? Bool ?? true
        
        setupWorkspaceNotifications()
        refreshStatus()
        
        // Periodic background monitoring
        monitorTimer = Timer.publish(every: 4.0, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.refreshStatus()
            }
        
        if autoConnectOnLaunch && !status.isConnected {
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 800_000_000)
                await self?.connect()
            }
        }
    }
    
    deinit {
        notificationTokens.forEach { NotificationCenter.default.removeObserver($0) }
    }
    
    // MARK: - Notifications
    private func setupWorkspaceNotifications() {
        let center = NSWorkspace.shared.notificationCenter
        
        let mountToken = center.addObserver(
            forName: NSWorkspace.didMountNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshStatus()
            }
        }
        
        let unmountToken = center.addObserver(
            forName: NSWorkspace.didUnmountNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshStatus()
            }
        }
        
        let renameToken = center.addObserver(
            forName: NSWorkspace.didRenameVolumeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshStatus()
            }
        }
        
        notificationTokens.append(contentsOf: [mountToken, unmountToken, renameToken])
    }
    
    // MARK: - URL Parsing
    var parsedInfo: (url: URL?, host: String?, shareName: String?) {
        var raw = serverURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.contains("://") {
            raw = "smb://" + raw
        }
        guard let url = URL(string: raw) else { return (nil, nil, nil) }
        let host = url.host
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let shareName = path.components(separatedBy: "/").first
        return (url, host, shareName)
    }
    
    // MARK: - Status Checking
    func refreshStatus() {
        lastCheckDate = Date()
        
        if case .connecting = status {
            if let volume = findCurrentMountedVolume() {
                self.mountedVolumeURL = volume
                self.status = .connected(volumeURL: volume)
            }
            return
        }
        
        if let volume = findCurrentMountedVolume() {
            self.mountedVolumeURL = volume
            self.status = .connected(volumeURL: volume)
        } else {
            self.mountedVolumeURL = nil
            self.status = .disconnected
        }
    }
    
    private func findCurrentMountedVolume() -> URL? {
        let (_, host, shareName) = parsedInfo
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeURLForRemountingKey, .volumeIsLocalKey]
        guard let volumes = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) else {
            return nil
        }
        
        for vol in volumes {
            let values = try? vol.resourceValues(forKeys: Set(keys))
            let remount = values?.volumeURLForRemounting?.absoluteString.lowercased() ?? ""
            let volName = (values?.volumeName ?? vol.lastPathComponent).lowercased()
            
            // Match configured host and share name
            if let host = host?.lowercased(), !host.isEmpty,
               let share = shareName?.lowercased(), !share.isEmpty {
                if remount.contains(host) && (remount.contains(share) || volName == share) {
                    return vol
                }
            }
            
            // Match share name for SMB/network mount
            if let share = shareName?.lowercased(), !share.isEmpty {
                let isLocal = values?.volumeIsLocal ?? false
                if volName == share && (!isLocal || remount.contains("smb://")) {
                    return vol
                }
            }
        }
        return nil
    }
    
    // MARK: - Actions
    func toggle() {
        if status.isConnected {
            disconnect()
        } else {
            Task {
                await connect()
            }
        }
    }
    
    func connect() async {
        guard !status.isConnected else { return }
        
        let (url, _, _) = parsedInfo
        guard let targetURL = url else {
            self.status = .error("Invalid NAS URL")
            return
        }
        
        self.status = .connecting
        
        // Execute mount in background
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var mountpoints: Unmanaged<CFArray>?
                let status = NetFSMountURLSync(
                    targetURL as CFURL,
                    nil,
                    nil,
                    nil,
                    nil,
                    nil,
                    &mountpoints
                )
                
                // If NetFS returns error (not 0 and not 17/EEXIST), fallback to opening with NSWorkspace
                if status != 0 && status != 17 {
                    DispatchQueue.main.async {
                        NSWorkspace.shared.open(targetURL)
                    }
                }
                
                continuation.resume()
            }
        }
        
        // Wait and poll for volume mount detection (up to 10 seconds)
        for _ in 0..<20 {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if let vol = findCurrentMountedVolume() {
                self.mountedVolumeURL = vol
                self.status = .connected(volumeURL: vol)
                return
            }
        }
        
        // Final check
        if let vol = findCurrentMountedVolume() {
            self.mountedVolumeURL = vol
            self.status = .connected(volumeURL: vol)
        } else {
            self.status = .disconnected
        }
    }
    
    func disconnect() {
        guard let volumeURL = mountedVolumeURL ?? findCurrentMountedVolume() else {
            self.status = .disconnected
            self.mountedVolumeURL = nil
            return
        }
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try NSWorkspace.shared.unmountAndEjectDevice(at: volumeURL)
                DispatchQueue.main.async {
                    self?.status = .disconnected
                    self?.mountedVolumeURL = nil
                    self?.refreshStatus()
                }
            } catch {
                DispatchQueue.main.async {
                    self?.status = .error(error.localizedDescription)
                    self?.refreshStatus()
                }
            }
        }
    }
    
    func openInFinder() {
        if let volume = mountedVolumeURL ?? findCurrentMountedVolume() {
            NSWorkspace.shared.activateFileViewerSelecting([volume])
        }
    }
    
    // MARK: - Menu Bar Image
    var menuBarImage: NSImage {
        let isConnected = status.isConnected
        let isConnecting = status == .connecting
        
        let dotColor: NSColor
        if isConnecting {
            dotColor = .systemYellow
        } else if isConnected {
            dotColor = .systemGreen
        } else {
            dotColor = .systemOrange // Amber
        }
        
        if showDriveIcon {
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
            let baseSymbol = NSImage(systemSymbolName: "externaldrive.connected.to.line.below", accessibilityDescription: "NAS")?
                .withSymbolConfiguration(config)
            
            let canvasSize = NSSize(width: 27, height: 18)
            let image = NSImage(size: canvasSize, flipped: false) { rect in
                if let symbol = baseSymbol {
                    let symbolRect = NSRect(x: 0, y: 1, width: 16, height: 16)
                    symbol.draw(in: symbolRect)
                }
                
                dotColor.setFill()
                let dotRect = NSRect(x: 18, y: 5, width: 7.5, height: 7.5)
                let dotPath = NSBezierPath(ovalIn: dotRect)
                dotPath.fill()
                
                if isConnected {
                    let glowColor = NSColor.systemGreen.withAlphaComponent(0.35)
                    glowColor.setStroke()
                    let glowRect = dotRect.insetBy(dx: -1.2, dy: -1.2)
                    let glowPath = NSBezierPath(ovalIn: glowRect)
                    glowPath.lineWidth = 1.0
                    glowPath.stroke()
                }
                
                return true
            }
            image.isTemplate = false
            return image
        } else {
            // Pure status light dot
            let canvasSize = NSSize(width: 18, height: 18)
            let image = NSImage(size: canvasSize, flipped: false) { rect in
                dotColor.setFill()
                let dotRect = NSRect(x: 4.5, y: 4.5, width: 9, height: 9)
                let dotPath = NSBezierPath(ovalIn: dotRect)
                dotPath.fill()
                
                if isConnected {
                    let glowColor = NSColor.systemGreen.withAlphaComponent(0.35)
                    glowColor.setStroke()
                    let glowRect = dotRect.insetBy(dx: -1.5, dy: -1.5)
                    let glowPath = NSBezierPath(ovalIn: glowRect)
                    glowPath.lineWidth = 1.2
                    glowPath.stroke()
                }
                
                return true
            }
            image.isTemplate = false
            return image
        }
    }
}

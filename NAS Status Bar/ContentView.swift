import SwiftUI
import AppKit

struct ContentView: View {
    @ObservedObject var manager: NASManager
    @State private var serverAddress: String = ""
    @State private var showSettings: Bool = false
    
    var body: some View {
        VStack(spacing: 14) {
            // Header: Status Light & Server Name
            HStack(alignment: .center, spacing: 12) {
                // Status Light (Amber or Green)
                ZStack {
                    Circle()
                        .fill(manager.status.color.opacity(0.2))
                        .frame(width: 28, height: 28)
                    
                    Circle()
                        .fill(manager.status.color)
                        .frame(width: 14, height: 14)
                        .shadow(color: manager.status.color.opacity(0.8), radius: 4, x: 0, y: 0)
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(manager.parsedInfo.shareName ?? "NAS Server")
                        .font(.headline)
                        .lineLimit(1)
                    
                    HStack(spacing: 4) {
                        Text(manager.status.title)
                            .font(.subheadline)
                            .foregroundStyle(manager.status.color)
                        
                        if let host = manager.parsedInfo.host {
                            Text("• \(host)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                
                Spacer()
                
                // Settings button
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showSettings.toggle()
                        if showSettings {
                            serverAddress = manager.serverURLString
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: showSettings ? "chevron.up.circle.fill" : "gearshape.fill")
                            .font(.system(size: 14))
                        Text(showSettings ? "Done" : "Settings")
                            .font(.caption2)
                            .fontWeight(.medium)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(nsColor: .separatorColor).opacity(0.15))
                    .cornerRadius(12)
                }
                .buttonStyle(.plain)
                .help("Configure Server Address")
            }
            .padding(.horizontal, 2)
            
            // Server Address Quick Info (when settings not expanded)
            if !showSettings {
                Button {
                    withAnimation {
                        serverAddress = manager.serverURLString
                        showSettings = true
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "network")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(manager.serverURLString)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Image(systemName: "pencil")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .help("Click to edit server address")
            }
            
            // Big Hero Toggle Button
            VStack(spacing: 8) {
                Button {
                    manager.toggle()
                } label: {
                    HStack {
                        if manager.status == .connecting {
                            ProgressView()
                                .controlSize(.small)
                                .padding(.trailing, 4)
                            Text("Connecting...")
                                .fontWeight(.semibold)
                        } else if manager.status.isConnected {
                            Image(systemName: "eject.fill")
                            Text("Disconnect NAS")
                                .fontWeight(.semibold)
                        } else {
                            Image(systemName: "cable.connector")
                            Text("Connect to NAS")
                                .fontWeight(.semibold)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(manager.status.isConnected ? .red : (manager.status == .connecting ? .orange : .accentColor))
                .disabled(manager.status == .connecting)
                
                // Open in Finder button (when connected)
                if manager.status.isConnected {
                    Button {
                        manager.openInFinder()
                    } label: {
                        HStack {
                            Image(systemName: "folder.badge.gearshape")
                            Text("Open in Finder")
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            
            // Mount Location Info
            if let volumeURL = manager.mountedVolumeURL {
                HStack {
                    Image(systemName: "externaldrive")
                        .foregroundStyle(.secondary)
                    Text(volumeURL.path)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                }
                .padding(6)
                .background(Color(nsColor: .controlBackgroundColor))
                .cornerRadius(6)
            }
            
            // Settings Panel (Collapsible)
            if showSettings {
                VStack(alignment: .leading, spacing: 10) {
                    Divider()
                    
                    Text("NAS Configuration")
                        .font(.caption)
                        .fontWeight(.bold)
                        .foregroundStyle(.primary)
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text("SMB Server URL:")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        
                        HStack {
                            TextField("smb://10.0.0.86/NASFiles", text: $serverAddress)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                                .onSubmit {
                                    saveAddress()
                                }
                            
                            Button("Save") {
                                saveAddress()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(serverAddress.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        
                        Text("Example: smb://192.168.1.100/ShareName")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.tertiary)
                    }
                    
                    Toggle("Show drive icon next to status light", isOn: $manager.showDriveIcon)
                        .font(.caption)
                        .toggleStyle(.checkbox)
                    
                    Toggle("Auto-connect on app launch", isOn: $manager.autoConnectOnLaunch)
                        .font(.caption)
                        .toggleStyle(.checkbox)
                }
                .padding(.top, 4)
                .transition(.opacity)
            }
            
            Divider()
            
            // Footer: Refresh and Quit
            HStack {
                Button {
                    manager.refreshStatus()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                
                Spacer()
                
                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Text("Quit")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 300)
        .onAppear {
            serverAddress = manager.serverURLString
        }
    }
    
    private func saveAddress() {
        let trimmed = serverAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        manager.serverURLString = trimmed
        withAnimation {
            showSettings = false
        }
    }
}

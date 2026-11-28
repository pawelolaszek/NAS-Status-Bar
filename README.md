# NAS Status Bar

A lightweight macOS menu bar utility (`MenuBarExtra`) for monitoring, mounting, and unmounting an SMB network-attached storage (NAS) share with one click.

## Features

- **Live Menu Bar Indicator**: Displays a status light (green when mounted, amber when disconnected, connecting, or on error) with an optional drive icon directly in the macOS menu bar.
- **Automatic Mount Detection**: Listens to `NSWorkspace` mount, unmount, and volume-rename notifications alongside a lightweight 4-second background check.
- **One-Click Connect & Eject**: Mounts SMB shares natively via macOS `NetFS` (`NetFSMountURLAsync`) and cleanly unmounts volumes via `NSWorkspace`.
- **Quick Finder Access**: Opens the mounted NAS volume directly in Finder when connected.
- **Persistent Settings**: Configure the SMB server URL (e.g., `smb://10.0.0.86/NASFiles`), toggle **Auto-connect on launch**, and toggle the menu bar drive icon—saved automatically in `UserDefaults`.

## Project Structure

```text
NAS Status Bar/
├── NAS Status Bar/
│   ├── MyApp.swift             # MenuBarExtra app entry point (.window style)
│   ├── ContentView.swift       # Popover UI, status header, connect/eject & settings
│   └── NASManager.swift        # NetFS mounting, NSWorkspace monitoring & UserDefaults state
├── NAS-Status-Bar-Info.plist   # App bundle configuration
└── NAS Status Bar.xcodeproj/   # Xcode project
```

## Getting Started

1. Open `NAS Status Bar.xcodeproj` in Xcode.
2. Select the **NAS Status Bar** scheme (`My Mac`) and press **Run** (`⌘R`).
3. Click the status icon in the macOS menu bar, open **Settings** to set your `smb://...` server address, and click **Connect to NAS**.

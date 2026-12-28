import AppKit

/// Single entry point for opening apps from the panel.
enum AppLauncher {
    static func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }
}
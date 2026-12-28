import AppKit

// MARK: - Launch screen tracking
enum LaunchScreenTracker {
    /// The screen the user most recently launched or reactivated the app from
    /// (e.g. clicked its Dock icon). Captured on launch and on every app
    /// activation, so the main window can open on that screen.
    static var screen: NSScreen?

    static func capture() {
        let location = NSEvent.mouseLocation
        screen = NSScreen.screens.first { $0.frame.contains(location) } ?? screen
    }
}
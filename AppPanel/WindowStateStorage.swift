import AppKit

// MARK: - Window frame storage
enum WindowStateStorage {
    private static let frameKey = "SavedMainPlainWindowFrame_v3"
    private static let bottomInsetKey = "SavedMainWindowBottomInset_v1"
    private static let defaultBottomInset: CGFloat = 100

    /// Saves the window frame (for the size) plus the distance from the bottom
    /// of the screen the window sits on, which drives the vertical position
    /// on the next open.
    static func save(_ window: NSWindow) {
        let frame = window.frame
        UserDefaults.standard.set(NSStringFromRect(frame), forKey: frameKey)
        if let screen = window.screen ?? NSScreen.main {
            UserDefaults.standard.set(Double(frame.minY - screen.frame.minY), forKey: bottomInsetKey)
        }
    }

    static func loadFrame() -> NSRect? {
        guard let str = UserDefaults.standard.string(forKey: frameKey) else { return nil }
        let rect = NSRectFromString(str)
        return rect.isEmpty ? nil : rect
    }

    static func loadSize() -> CGSize {
        loadFrame()?.size ?? CGSize(width: 500, height: 360)
    }

    /// Bottom-edge distance of the window from the bottom of its screen.
    static func loadBottomInset() -> CGFloat {
        if let stored = UserDefaults.standard.object(forKey: bottomInsetKey) as? Double {
            return CGFloat(stored)
        }
        // Migrate from the legacy saved frame
        if let frame = loadFrame(),
           let screen = NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: frame.midX, y: frame.midY)) }) {
            return frame.minY - screen.frame.minY
        }
        return defaultBottomInset
    }
}
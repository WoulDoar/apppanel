import AppKit
import QuartzCore

// MARK: - Frame-by-frame animation controller (120 FPS) with re-entrancy guards
final class WindowAnimator {
    static let shared = WindowAnimator()
    private var activeTimer: Timer?
    private(set) var isClosing = false
    private(set) var isOpening = false

    func animateOpen(window: NSWindow, slideOffset: CGFloat = 45, duration: TimeInterval = 0.35) {
        NSLog("AppPanel: animateOpen called, isOpening=\(isOpening), isClosing=\(isClosing)")
        guard !isOpening, !isClosing else { return }
        activeTimer?.invalidate()
        isOpening = true

        let targetFrame = Self.resolvedTargetFrame(for: window)
        let startOrigin = NSPoint(x: targetFrame.origin.x, y: targetFrame.origin.y - slideOffset)

        window.alphaValue = 0.0
        window.setFrame(NSRect(origin: startOrigin, size: targetFrame.size), display: false)

        let startTime = CACurrentMediaTime()

        activeTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 120.0, repeats: true) { [weak self, weak window] timer in
            guard let self, let window else {
                timer.invalidate()
                self?.isOpening = false
                return
            }

            let elapsed = CACurrentMediaTime() - startTime
            let progress = min(max(elapsed / duration, 0.0), 1.0)
            // Smooth deceleration at the end (Cubic Ease-Out)
            let eased = 1.0 - pow(1.0 - progress, 3.0)

            window.alphaValue = CGFloat(eased)
            let currentY = startOrigin.y + (targetFrame.origin.y - startOrigin.y) * CGFloat(eased)
            window.setFrameOrigin(NSPoint(x: targetFrame.origin.x, y: currentY))

            if progress >= 1.0 {
                timer.invalidate()
                self.activeTimer = nil
                self.isOpening = false
            }
        }
    }

    /// Decide where the window should open: horizontally centered on the
    /// screen chosen by the user's settings, vertically at the saved
    /// bottom-edge inset.
    private static func resolvedTargetFrame(for window: NSWindow) -> NSRect {
        guard let screen = resolveTargetScreen() ?? window.screen else {
            return window.frame
        }
        let size = window.frame.size
        var target = NSRect(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.minY + WindowStateStorage.loadBottomInset(),
            width: size.width,
            height: size.height
        )
        // Keep the window fully inside the screen
        target.origin.y = min(max(target.origin.y, screen.frame.minY), screen.frame.maxY - target.height)
        return target
    }

    /// Pick the screen to open the window on, based on the saved setting.
    private static func resolveTargetScreen() -> NSScreen? {
        let mode = UserDefaults.standard.string(forKey: "mainWindowScreen") ?? ScreenOption.current.rawValue
        let option = ScreenOption(rawValue: mode) ?? .current
        switch option {
        case .main:
            return primaryScreen
        case .active:
            return activeWindowScreen() ?? LaunchScreenTracker.screen ?? primaryScreen
        case .current:
            return LaunchScreenTracker.screen ?? primaryScreen
        }
    }

    /// The primary (menu bar) display. In the global NSScreen coordinate space
    /// the primary display sits at the origin.
    private static var primaryScreen: NSScreen? {
        NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    /// The screen containing the frontmost normal window of another app —
    /// i.e. where the user is currently working, regardless of where they
    /// clicked to launch the app.
    private static func activeWindowScreen() -> NSScreen? {
        let ownPID = Int(ProcessInfo.processInfo.processIdentifier)
        let options = CGWindowListOption(arrayLiteral: .optionOnScreenOnly, .excludeDesktopElements)
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        // CG window bounds use a top-left origin; NSScreen uses a bottom-left origin.
        let spaceTop = NSScreen.screens.map(\.frame.maxY).max() ?? 0

        for entry in list {
            guard let pid = entry[kCGWindowOwnerPID as String] as? Int, pid != ownPID else { continue }
            guard let layer = entry[kCGWindowLayer as String] as? Int, layer == 0 else { continue }
            guard let boundsDict = entry[kCGWindowBounds as String] as? [String: Any],
                  let cgBounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else { continue }
            let center = NSPoint(
                x: cgBounds.midX,
                y: spaceTop - (cgBounds.origin.y + cgBounds.height / 2)
            )
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) {
                return screen
            }
        }
        return nil
    }

    func closeCurrentWindow(slideOffset: CGFloat = 45, duration: TimeInterval = 0.25) {
        // The window may never become key (plain style, state restoration),
        // so fall back to any visible window before giving up.
        guard let window = NSApp.keyWindow
            ?? NSApp.mainWindow
            ?? NSApp.windows.first(where: { $0.isVisible && !$0.isMiniaturized })
            else { return }
        close(window: window, slideOffset: slideOffset, duration: duration)
    }

    func close(window: NSWindow, slideOffset: CGFloat = 45, duration: TimeInterval = 0.25) {
        guard !isClosing else { return }
        activeTimer?.invalidate()
        isOpening = false
        isClosing = true

        let originalFrame = window.frame
        WindowStateStorage.save(window)

        let endY = originalFrame.origin.y - slideOffset
        let startTime = CACurrentMediaTime()

        activeTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 120.0, repeats: true) { [weak self, weak window] timer in
            guard let self, let window else {
                timer.invalidate()
                self?.isClosing = false
                return
            }

            let elapsed = CACurrentMediaTime() - startTime
            let progress = min(max(elapsed / duration, 0.0), 1.0)
            // Smooth acceleration on the way down (Cubic Ease-In)
            let eased = pow(progress, 3.0)

            window.alphaValue = CGFloat(1.0 - eased)
            let currentY = originalFrame.origin.y + (endY - originalFrame.origin.y) * CGFloat(eased)
            window.setFrameOrigin(NSPoint(x: originalFrame.origin.x, y: currentY))

            if progress >= 1.0 {
                timer.invalidate()
                self.activeTimer = nil

                // Return coordinates to place and leave alphaValue = 0,
                // so on the next open the window starts transparent without a flash
                window.setFrame(originalFrame, display: false)
                window.orderOut(nil)
                self.isClosing = false
            }
        }
    }
}
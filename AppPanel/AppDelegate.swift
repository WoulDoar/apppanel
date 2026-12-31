import AppKit
import QuartzCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var monitor: Any?
    private var mouseUpMonitors: [Any] = []

    // MARK: - Temporary debug: per-frame window state logger
    private var debugTimer: Timer?
    private var debugFrameCount = 0
    private var lastWindowState: [ObjectIdentifier: String] = [:]

    private func debugLogWindowStates() {
        debugFrameCount += 1
        if debugFrameCount > 600 {
            debugTimer?.invalidate()
            debugTimer = nil
            return
        }
        for window in NSApp.windows {
            let oid = ObjectIdentifier(window)
            let state = "frame=\(NSStringFromRect(window.frame)) alpha=\(window.alphaValue) visible=\(window.isVisible) level=\(window.level.rawValue) title='\(window.title)'"
            if lastWindowState[oid] != state {
                lastWindowState[oid] = state
                NSLog("AppPanel: WINSTATE f=\(self.debugFrameCount) \(state)")
            }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSLog("AppPanel: applicationDidFinishLaunching")
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 240.0, repeats: true) { [weak self] _ in
            self?.debugLogWindowStates()
        }
        timer.tolerance = 0.0005
        RunLoop.main.add(timer, forMode: .common)
        debugTimer = timer
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        LaunchScreenTracker.capture()

        // Build the installed-apps list in the background and keep watching
        // for changes, independent of the main window's lifetime.
        Task { await InstalledAppsCatalog.shared.start() }

        // Click outside the window dismisses the main window.
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in
            WindowAnimator.shared.closeCurrentWindow()
        }

        // Mouse-release safety net: SwiftUI can cancel an in-progress drag
        // gesture without firing `onEnded` — notably when views are inserted
        // above the dragging cell mid-drag, such as the folder panel opening.
        // That leaves the drag overlay frozen on screen and blocks every
        // subsequent drag, so watch for releases at the system level as well.
        let localMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { event in
            NotificationCenter.default.post(name: .appPanelSystemMouseUp, object: nil)
            return event
        }
        if let localMonitor { mouseUpMonitors.append(localMonitor) }

        let globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { _ in
            NotificationCenter.default.post(name: .appPanelSystemMouseUp, object: nil)
        }
        if let globalMonitor { mouseUpMonitors.append(globalMonitor) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        for m in mouseUpMonitors { NSEvent.removeMonitor(m) }
        mouseUpMonitors.removeAll()

        Task { await InstalledAppsCatalog.shared.stop() }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        LaunchScreenTracker.capture()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        // Capture before the default behavior shows the window, so it opens
        // on the screen the user clicked in the Dock. Returning false keeps
        // the default reopening behavior intact.
        LaunchScreenTracker.capture()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        NSLog("AppPanel: applicationShouldTerminateAfterLastWindowClosed -> true")
        return true
    }
}
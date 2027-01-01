import AppKit
import ObjectiveC

final class WindowHookView: NSView {
    private var configuredWindow: NSWindow?
    private var observers: [NSObjectProtocol] = []

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NSLog("AppPanel: viewDidMoveToWindow called, window=\(String(describing: self.window)), configured=\(String(describing: configuredWindow)), isKey=\(self.window?.isKeyWindow ?? false), alpha=\(self.window?.alphaValue ?? -1), frame=\(NSStringFromRect(self.window?.frame ?? .zero)), visible=\(self.window?.isVisible ?? false)")
        guard let window = self.window, configuredWindow !== window else { return }
        configuredWindow = window

        // Basic appearance configuration — must happen BEFORE the window is
        // ordered front, otherwise it is composited once at its initial
        // (cascade, top-left) position with full opacity: the launch flash.
        window.isOpaque = false
        window.backgroundColor = .clear
        window.styleMask.insert(.resizable)
        window.hasShadow = true
        window.isMovableByWindowBackground = true
        window.alphaValue = 0.0
        window.level = .floating

        // Plain-style windows refuse keyboard focus by default (canBecomeKey
        // returns false), so TextField/buttons can never receive input.
        // Patch the window's runtime class so it can become key and main.
        enableKeyboardFocus(for: window)

        // The app theme is applied at the NSWindow level: SwiftUI's
        // preferredColorScheme cannot be cleared once set, so "auto" would
        // never return to the system appearance.
        let center = NotificationCenter.default

        applyTheme()
        let themeObs = center.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.applyTheme()
        }

        // 1. Listen for EVERY time the window gets focus (both on first launch
        //    and on reopening from the Dock)
        let keyObs = center.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: window,
            queue: .main
        ) { [weak window] _ in
            guard let window else { return }
            // If the window is hidden (alphaValue == 0), run the open animation
            if window.alphaValue == 0.0 {
                WindowAnimator.shared.animateOpen(window: window)
            }
            NotificationCenter.default.post(name: .appPanelWindowDidBecomeKey, object: window)
        }

        // 2. Kick off the open animation on the next run loop cycle. On first
        //    launch the window may never become key (e.g. when it is restored
        //    after the app was already activated), so we cannot rely solely on
        //    the key observer — the animation must run regardless. The
        //    animator's re-entrancy guard makes this safe even if the window
        //    becomes key first.
        DispatchQueue.main.async {
            if window.alphaValue == 0.0 {
                WindowAnimator.shared.animateOpen(window: window)
            }
            // enableKeyboardFocus called makeKeyAndOrderFront before the
            // observers above were registered, so the first become-key event
            // may have been missed. Re-emit it when the window is already key
            // so ContentView can focus the search field on first launch too.
            if window.isKeyWindow {
                NotificationCenter.default.post(name: .appPanelWindowDidBecomeKey, object: window)
            }
        }

        // 3. Save position and size when the window is fully open
        let resizeObs = center.addObserver(forName: NSWindow.didResizeNotification, object: window, queue: .main) { [weak window] _ in
            if let window, window.alphaValue == 1.0, !WindowAnimator.shared.isOpening, !WindowAnimator.shared.isClosing {
                WindowStateStorage.save(window)
            }
        }
        let moveObs = center.addObserver(forName: NSWindow.didMoveNotification, object: window, queue: .main) { [weak window] _ in
            if let window, window.alphaValue == 1.0, !WindowAnimator.shared.isOpening, !WindowAnimator.shared.isClosing {
                WindowStateStorage.save(window)
            }
        }

        observers = [keyObs, resizeObs, moveObs, themeObs]
    }

    private func applyTheme() {
        switch UserDefaults.standard.string(forKey: "appTheme") {
        case ThemeOption.light.rawValue:
            NSApp.appearance = NSAppearance(named: .aqua)
        case ThemeOption.dark.rawValue:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        default:
            NSApp.appearance = nil
        }
        window?.appearance = nil
    }

    private func enableKeyboardFocus(for window: NSWindow) {
        guard let windowClass = object_getClass(window) else { return }

        let keySelector = #selector(getter: NSWindow.canBecomeKey)
        let mainSelector = #selector(getter: NSWindow.canBecomeMain)

        let alwaysTrueBlock: @convention(block) (AnyObject) -> Bool = { _ in true }
        let imp = imp_implementationWithBlock(alwaysTrueBlock)

        // Replace canBecomeKey / canBecomeMain on this window's class only
        class_replaceMethod(windowClass, keySelector, imp, "B@:")
        class_replaceMethod(windowClass, mainSelector, imp, "B@:")

        // Make the window key immediately so TextField can receive focus
        window.makeKeyAndOrderFront(nil)
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }
}
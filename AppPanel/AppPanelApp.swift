import SwiftUI

@main struct AppPanelApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    // Read the saved size synchronously before the SwiftUI scene is created
    private let initialSize = WindowStateStorage.loadSize()

    /// Selected color theme (settings panel, "Вид" tab); `.auto` follows macOS.
    @AppStorage("appTheme") private var themeRawValue: String = ThemeOption.auto.rawValue

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(ThemeOption(rawValue: themeRawValue)?.colorScheme)
                .onExitCommand { WindowAnimator.shared.closeCurrentWindow() }
                // maxWidth and maxHeight must be .infinity for resizing to work
                .frame(minWidth: 480, maxWidth: .infinity, minHeight: 360, maxHeight: .infinity)
                // 1. Translucent blurred desktop background (draggable)
                .background(DraggableTranslucentBackground(material: .hudWindow, blendingMode: .behindWindow))
                // 2. Round the window corners
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                // 3. Thin system border along the contour
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(.separator, lineWidth: 1)
                )
                // 4. Window behavior (resize, transparency, open animation)
                .background(AnimatedPlainWindowBehavior())
        }
        .windowStyle(.plain)
        // Set the initial window size natively before it is created — SwiftUI won't reset it
        .defaultSize(width: initialSize.width, height: initialSize.height)
    }
}
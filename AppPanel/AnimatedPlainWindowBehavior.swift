import SwiftUI

// MARK: - Window behavior hookup
struct AnimatedPlainWindowBehavior: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowHookView {
        WindowHookView()
    }

    func updateNSView(_ nsView: WindowHookView, context: Context) {}
}
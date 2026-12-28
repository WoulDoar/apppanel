import SwiftUI
import AppKit

/// Subtle interaction feedback for tiles: the content grows slightly on hover
/// and shrinks slightly while the mouse button is held down.
///
/// Press state is tracked with a local NSEvent monitor instead of a gesture:
/// a zero-distance DragGesture would seize the press before the tile's tap
/// and drag gestures ever see it, breaking click-to-open.
private struct TileInteractionModifier: ViewModifier {
    @State private var isHovering = false
    @State private var isPressed = false
    @State private var tileFrame: CGRect = .zero
    @State private var pressMonitors: [Any] = []

    func body(content: Content) -> some View {
        content
            .scaleEffect(tileScale)
            .animation(.easeOut(duration: 0.12), value: tileScale)
            .onHover { hovering in
                isHovering = hovering
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                tileFrame = frame
            }
            .onAppear(perform: startPressTracking)
            .onDisappear(perform: stopPressTracking)
    }

    private var tileScale: CGFloat {
        if isPressed { return 0.96 }
        if isHovering { return 1.04 }
        return 1.0
    }

    private func startPressTracking() {
        guard pressMonitors.isEmpty else { return }

        let down = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { event in
            if Self.pressIsInsideTile(event, tileFrame: tileFrame) {
                isPressed = true
            }
            return event
        }
        let up = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp]) { event in
            isPressed = false
            return event
        }

        if let down { pressMonitors.append(down) }
        if let up { pressMonitors.append(up) }
    }

    private func stopPressTracking() {
        for token in pressMonitors { NSEvent.removeMonitor(token) }
        pressMonitors = []
        isPressed = false
    }

    /// True when the mouse-down happened inside this tile. NSEvent locations
    /// use a bottom-left origin, while the frame captured via `.global` uses a
    /// top-left origin, so the y axis is flipped against the content height.
    private static func pressIsInsideTile(_ event: NSEvent, tileFrame: CGRect) -> Bool {
        guard let window = event.window, tileFrame.width > 0 else { return false }
        let height = window.contentView?.frame.height ?? window.frame.height
        let point = CGPoint(x: event.locationInWindow.x, y: height - event.locationInWindow.y)
        return tileFrame.contains(point)
    }
}

extension View {
    func tileInteraction() -> some View {
        modifier(TileInteractionModifier())
    }
}
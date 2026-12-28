import AppKit

final class DraggableVisualEffectView: NSVisualEffectView {
    override var mouseDownCanMoveWindow: Bool { true }

    override func mouseDown(with event: NSEvent) {
        // Don't intercept clicks on the very edges (5 px) so standard resizing works
        let edgeMargin: CGFloat = 5
        let loc = event.locationInWindow
        let size = bounds.size
        if loc.x <= edgeMargin || loc.x >= size.width - edgeMargin ||
           loc.y <= edgeMargin || loc.y >= size.height - edgeMargin {
            super.mouseDown(with: event)
            return
        }
        window?.performDrag(with: event)
    }
}
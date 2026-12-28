import SwiftUI
import AppKit

/// Tooltip support for tile labels. Tile names truncate at the tile width,
/// so the full text is offered as a hover hint — but only for tiles whose
/// name is actually cut off.
enum TileNameHint {
    /// True when `text` cannot fit into `lineLimit` lines of `availableWidth`
    /// points at `font`.
    static func isTruncated(_ text: String, font: NSFont, availableWidth: CGFloat, lineLimit: Int) -> Bool {
        guard availableWidth > 0, !text.isEmpty, !text.contains("\n") else { return false }

        let attributes: [NSAttributedString.Key: Any] = [.font: font]

        // Height of a single rendered line at this font.
        let lineHeight = (text as NSString).boundingRect(
            with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin],
            attributes: attributes
        ).height
        guard lineHeight > 0 else { return false }

        // A word wider than the tile cannot wrap and is cut at the line end.
        let longestWord = text.split(separator: " ")
            .map { String($0) as NSString }
            .map { $0.size(withAttributes: attributes).width }
            .max() ?? 0
        if longestWord > availableWidth { return true }

        // Otherwise the name truncates when the wrapped text needs more lines
        // than the tile allows.
        let wrappedHeight = (text as NSString).boundingRect(
            with: CGSize(width: availableWidth, height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin],
            attributes: attributes
        ).height
        return wrappedHeight > CGFloat(lineLimit) * lineHeight
    }
}

/// Hover hint pill: the full label text in the tile's own label font, shown
/// over the tile's name. It is overlaid on the name label itself — not on the
/// whole tile with a computed offset — because the name's distance from the
/// tile's bottom edge differs per tile (padding vs. centered content) and
/// scales with the tile size. The native `.help()` tooltip, by contrast,
/// always renders with the fixed system font.
private struct TileHintPill: View {
    let text: String
    let font: Font

    var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(.primary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(.white.opacity(0.25), lineWidth: 1)
                    }
            )
            .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
            .fixedSize()
            .allowsHitTesting(false)
            .transition(.opacity)
    }
}

extension View {
    /// Overlays the hover hint pill on the receiver (a tile's name label),
    /// shown while `isHovering` is true. Pass nil text to attach nothing (the
    /// label is not truncated).
    @ViewBuilder func tileHoverHint(_ text: String?, font: Font, isHovering: Bool) -> some View {
        overlay(alignment: .bottom) {
            if isHovering, let text, !text.isEmpty {
                TileHintPill(text: text, font: font)
                    // Bottom alignment leaves the pill's own vertical padding
                    // (4pt) hanging above the label; shifting down by that
                    // padding puts the hint's text exactly where the label's
                    // text is.
                    .offset(y: 4)
            }
        }
        .animation(.easeOut(duration: 0.12), value: isHovering)
    }
}
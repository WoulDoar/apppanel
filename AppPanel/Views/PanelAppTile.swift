import SwiftUI

struct PanelAppTile: View {
    let app: InstalledApp
    let cellWidth: CGFloat
    /// Tile-size multiplier: 1 = base, 4 = maximum.
    var scale: CGFloat = 1
    /// Selection style matches the main list: rounded accent fill, same as
    /// `AppCell`/`FolderCell`.
    var isSelected: Bool = false
    /// The dragged tile: rendered as a semi-transparent placeholder with no
    /// drop targets.
    var isPlaceholder: Bool = false

    /// The label truncates at the cell width minus its padding.
    private var isNameTruncated: Bool {
        TileNameHint.isTruncated(
            app.name,
            font: NSFont.systemFont(ofSize: 9 * scale),
            availableWidth: cellWidth - 14 * scale,
            lineLimit: 1
        )
    }

    private var labelFont: Font { .system(size: 9 * scale) }

    /// Hover state driving the name hint pill.
    @State private var isHintHovering = false

    var body: some View {
        tile
            .tileInteraction()
            .onHover { isHintHovering = $0 }
    }

    @ViewBuilder
    private var tile: some View {
        let tileIcon = app.iconRepresentation(for: 44 * scale)
        VStack(spacing: 5 * scale) {
            Image(nsImage: tileIcon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 44 * scale, height: 44 * scale)
            Text(app.name)
                .font(labelFont)
                .lineLimit(1)
                .multilineTextAlignment(.center)
                .tileHoverHint(isNameTruncated ? app.name : nil, font: labelFont, isHovering: isHintHovering)
        }
        .padding(7 * scale)
        .frame(width: cellWidth, height: 90 * scale)
        .background(
            RoundedRectangle(cornerRadius: 10 * scale)
                .fill(isSelected ? Color.accentColor.opacity(0.25) : Color.clear)
        )
        .opacity(isPlaceholder ? 0.35 : 1.0)
    }
}

struct PanelCellFramePreferenceKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

#Preview("Panel App Tile") {
    HStack(spacing: 8) {
        PanelAppTile(app: PreviewHelpers.app("Safari"), cellWidth: 90, scale: 1)
        PanelAppTile(app: PreviewHelpers.app("Mail"), cellWidth: 90, scale: 1)
    }
    .padding()
}
import SwiftUI

struct AppCell: View {
    let app: InstalledApp
    let isSelected: Bool
    /// Tile-size multiplier: 1 = base, 4 = maximum.
    var scale: CGFloat = 1

    /// The label truncates at `64 * scale` points across two lines.
    private var isNameTruncated: Bool {
        TileNameHint.isTruncated(
            app.name,
            font: NSFont.systemFont(ofSize: 10 * scale),
            availableWidth: 64 * scale,
            lineLimit: 2
        )
    }

    private var labelFont: Font { .system(size: 10 * scale) }

    /// Hover state driving the name hint pill.
    @State private var isHintHovering = false

    var body: some View {
        tile
            .tileInteraction()
            .onHover { isHintHovering = $0 }
    }

    @ViewBuilder
    private var tile: some View {
        let cellIcon = app.iconRepresentation(for: 44 * scale)
        VStack(spacing: 6 * scale) {
            Image(nsImage: cellIcon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 44 * scale, height: 44 * scale)
            Text(app.name)
                .font(labelFont)
                .lineLimit(2)
                .truncationMode(.tail)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 64 * scale)
                .tileHoverHint(isNameTruncated ? app.name : nil, font: labelFont, isHovering: isHintHovering)
        }
        .padding(7 * scale)
        .background(
            RoundedRectangle(cornerRadius: 10 * scale)
                .fill(isSelected ? Color.accentColor.opacity(0.25) : Color.clear)
        )
    }
}

#Preview("Selected") {
    AppCell(app: PreviewHelpers.app("Safari"), isSelected: true)
        .padding()
}

#Preview("Default") {
    AppCell(app: PreviewHelpers.app("Messages"), isSelected: false)
        .padding()
}
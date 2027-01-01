import SwiftUI

/// Cursor-following drag indicator: an overlay with the image of the moved
/// tile, without its name.
struct DragIndicator: View {
    let app: InstalledApp
    let location: CGPoint
    /// Tile-size multiplier: 1 = base, 4 = maximum (shared grid scale).
    var scale: CGFloat = 1.0

    var body: some View {
        Image(nsImage: app.iconRepresentation(for: 44 * scale))
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: 44 * scale, height: 44 * scale)
            .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
            .position(location)
            .allowsHitTesting(false)
    }
}

/// Drag indicator for a dragged folder tile: the folder rendered exactly as
/// its tile in the list (2x2 icon grid, label, background), following the
/// cursor.
struct DragFolderIndicator: View {
    let item: GridItem
    let location: CGPoint
    /// Tile-size multiplier: 1 = base, 4 = maximum (shared grid scale).
    var scale: CGFloat = 1.0
    /// Displayed label for the folder; falls back to "Folder".
    var name: String = String(localized: "Folder")

    var body: some View {
        FolderCell(item: item, isSelected: false, name: name, scale: scale)
            .position(location)
            .allowsHitTesting(false)
    }
}

#Preview("Drag Indicator") {
    ZStack {
        DragIndicator(app: PreviewHelpers.app("Safari"), location: CGPoint(x: 120, y: 120), scale: 2)
    }
    .frame(width: 300, height: 300)
}

#Preview("Drag Folder Indicator") {
    ZStack {
        DragFolderIndicator(
            item: GridItem(apps: [PreviewHelpers.app("Safari"), PreviewHelpers.app("Mail"), PreviewHelpers.app("Notes")]),
            location: CGPoint(x: 120, y: 120),
            scale: 2,
            name: "Рабочее"
        )
    }
    .frame(width: 300, height: 300)
}
import SwiftUI

struct FolderCell: View {
    let item: GridItem
    let isSelected: Bool
    /// Displayed label for the folder; falls back to "Folder".
    var name: String = String(localized: "Folder")
    /// Tile-size multiplier: 1 = base, 4 = maximum.
    var scale: CGFloat = 1
    /// Automatic sort applied to the folder's apps; the 2x2 preview shows
    /// the first four apps in this order.
    var sortOption: SortOption = .notSet

    /// The label truncates at the tile width minus its padding.
    private var isNameTruncated: Bool {
        TileNameHint.isTruncated(
            name,
            font: NSFont.systemFont(ofSize: 9 * scale),
            availableWidth: 72 * scale,
            lineLimit: 1
        )
    }

    private var labelFont: Font { .system(size: 9 * scale) }

    /// Side of one icon inside the 2x2 folder grid.
    private var gridIconSize: CGFloat { 26 * scale }

    /// Hover state driving the name hint pill.
    @State private var isHintHovering = false

    var body: some View {
        tile
            .tileInteraction()
            .onHover { isHintHovering = $0 }
    }

    @ViewBuilder
    private var tile: some View {
        VStack(spacing: 4 * scale) {
            folderGrid(apps: item.apps)
                .frame(height: 56 * scale)
                .contentShape(Rectangle())

            Text(name)
                .font(labelFont)
                .lineLimit(1)
                .foregroundColor(.primary)
                .padding(.top, 2 * scale)
                .tileHoverHint(isNameTruncated ? name : nil, font: labelFont, isHovering: isHintHovering)
        }
        .padding(6 * scale)
        .frame(width: 84 * scale, height: 84 * scale)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 14 * scale, style: .continuous)
                    .fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 14 * scale, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [.white.opacity(0.16), .clear],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
            }
            .shadow(color: .black.opacity(0.2), radius: 8 * scale, x: 0, y: 4 * scale)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14 * scale, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.55), .white.opacity(0.1)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13 * scale, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.25) : Color.clear)
        )
    }

    /// Static 2x2 grid of the folder's first four apps, read row-major and
    /// ordered by the folder's sort option. Apps missing a slot leave that
    /// cell empty instead of shifting the remaining icons.
    private func folderGrid(apps: [InstalledApp]) -> some View {
        let ordered: [InstalledApp]
        switch sortOption {
        case .name:
            ordered = apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .dateAdded:
            ordered = apps.sorted { $0.addedDate < $1.addedDate }
        case .notSet:
            ordered = apps
        }

        let cells: [InstalledApp?] = (0..<4).map { index in
            ordered.indices.contains(index) ? ordered[index] : nil
        }
        return VStack(spacing: 2 * scale) {
            HStack(spacing: 4 * scale) {
                iconCell(app: cells[0])
                iconCell(app: cells[1])
            }
            HStack(spacing: 4 * scale) {
                iconCell(app: cells[2])
                iconCell(app: cells[3])
            }
        }
    }

    /// One grid cell: the app icon when a slot is filled, an empty placeholder
    /// otherwise. Icons are bundled representations scaled to the cell, not
    /// small ones blown up to fit.
    @ViewBuilder
    private func iconCell(app: InstalledApp?) -> some View {
        if let app {
            Image(nsImage: app.iconRepresentation(for: gridIconSize))
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: gridIconSize, height: gridIconSize)
        } else {
            Color.clear
                .frame(width: gridIconSize, height: gridIconSize)
        }
    }
}

#Preview("Selected") {
    FolderCell(
        item: GridItem(apps: [PreviewHelpers.app("Safari"), PreviewHelpers.app("Mail"), PreviewHelpers.app("Notes")]),
        isSelected: true
    )
    .padding()
}

#Preview("Default") {
    FolderCell(
        item: GridItem(apps: [PreviewHelpers.app("Safari"), PreviewHelpers.app("Mail")]),
        isSelected: false
    )
    .padding()
}
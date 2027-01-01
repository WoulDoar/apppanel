import SwiftUI

struct AppGridItem: View {
    let item: GridItem
    let isSelected: Bool
    /// The dragged tile: rendered as a semi-transparent placeholder with no
    /// drop targets.
    var isPlaceholder: Bool = false
    let cellWidth: CGFloat
    /// Folder label shown on the tile; ignored for single-app cells.
    var folderName: String? = nil
    /// Automatic sort of the folder, applied to its 2x2 icon preview.
    var folderSortOption: SortOption = .notSet
    /// Scale applied to the cell content; the frame grows to fit it.
    var contentScale: CGFloat = 1.0
    let onSelect: () -> Void
    /// Single activation handler for both apps and folders.
    let onActivate: () -> Void
    let onDragBegan: (CGPoint) -> Void
    let onDragMoved: (CGPoint) -> Void
    let onDragEnded: (CGPoint) -> Void

    @State private var dragGestureActive = false

    var body: some View {
        itemContent
            .frame(width: cellWidth, height: cellWidth)
            .contentShape(Rectangle())
            .opacity(isPlaceholder ? 0.35 : 1.0)
            .onTapGesture {
                onActivate()
            }
            .highPriorityGesture(
                DragGesture(minimumDistance: 8, coordinateSpace: .global)
                    .onChanged { value in
                        if !dragGestureActive {
                            dragGestureActive = true
                            onDragBegan(value.location)
                        } else {
                            onDragMoved(value.location)
                        }
                    }
                    .onEnded { value in
                        dragGestureActive = false
                        onDragEnded(value.location)
                    }
            )
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: CellFramePreferenceKey.self, value: [item.id: geo.frame(in: .global)])
                }
            )
    }

    @ViewBuilder
    private var itemContent: some View {
        if item.isFolder {
            FolderCell(item: item, isSelected: isSelected, name: folderName ?? String(localized: "Folder"), scale: contentScale, sortOption: folderSortOption)
        } else if let app = item.primaryApp {
            AppCell(app: app, isSelected: isSelected, scale: contentScale)
        }
    }
}

struct CellFramePreferenceKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

#Preview("App - Selected") {
    AppGridItem(
        item: GridItem(apps: [PreviewHelpers.app("Safari")]),
        isSelected: true,
        cellWidth: 96,
        onSelect: {},
        onActivate: {},
        onDragBegan: { _ in },
        onDragMoved: { _ in },
        onDragEnded: { _ in }
    )
    .padding()
}

#Preview("App - Placeholder") {
    AppGridItem(
        item: GridItem(apps: [PreviewHelpers.app("Safari")]),
        isSelected: false,
        isPlaceholder: true,
        cellWidth: 96,
        onSelect: {},
        onActivate: {},
        onDragBegan: { _ in },
        onDragMoved: { _ in },
        onDragEnded: { _ in }
    )
    .padding()
}

#Preview("Folder") {
    AppGridItem(
        item: GridItem(
            apps: [PreviewHelpers.app("Safari"), PreviewHelpers.app("Mail")]
        ),
        isSelected: false,
        cellWidth: 96,
        onSelect: {},
        onActivate: {},
        onDragBegan: { _ in },
        onDragMoved: { _ in },
        onDragEnded: { _ in }
    )
    .padding()
}
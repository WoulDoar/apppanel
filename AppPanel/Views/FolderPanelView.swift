import SwiftUI

// The app's GridItem enum shadows SwiftUI's layout GridItem, so bind the
// SwiftUI one under a distinct local name where needed.
private typealias SwiftUIGridItem = SwiftUI.GridItem

struct FolderPanelView: View {
    let apps: [InstalledApp]
    let folderName: String
    let folderId: UUID?
    let isVisuallyClosed: Bool
    /// Tile-size multiplier: 1 = base, 4 = maximum (shared grid scale).
    var tileScale: Double = 1
    @Binding var columnsPerRow: Int
    @Binding var cellFrames: [UUID: CGRect]
    @Binding var panelFrame: CGRect
    /// Id of the app currently dragged from this panel. Its tile is rendered
    /// as a semi-transparent placeholder with no drop targets.
    var draggedAppId: UUID? = nil
    /// Id of the dragged app that has already left the panel and now lives in
    /// the destination list. Its cell stays in the tree as a bare, invisible
    /// anchor so the drag gesture survives, but renders no element data — the
    /// source list must not show a second copy of the dragged tile.
    var anchorAppId: UUID? = nil
    /// Whether the anchored dragged app is one of this folder's members. When
    /// it is, the cell is the dragged tile and renders as a placeholder; when
    /// it is not, the appended anchor is invisible so the source list does not
    /// show a second copy of the dragged tile.
    var anchorInFolder: Bool = false
    /// Currently keyboard-selected app within the panel, if any.
    var selectedAppIndex: Int?
    var onOpen: (InstalledApp) -> Void
    var onDragBegan: (UUID, CGPoint) -> Void
    var onDragMoved: (CGPoint) -> Void
    var onDragEnded: (CGPoint) -> Void
    var onClose: () -> Void
    var onTitleEdited: (String) -> Void
    /// Invoked when the folder is dissolved from the panel's context menu.
    var onDissolve: (() -> Void)? = nil
    /// Invoked when an app tile's context menu asks to reveal it in Finder.
    var onOpenInFinder: ((InstalledApp) -> Void)? = nil
    /// Current automatic sort of this folder, shown in the title's context menu.
    var sortOption: SortOption = .notSet
    /// Invoked when the title's context menu picks a sort option.
    var onSortOptionChanged: ((SortOption) -> Void)? = nil
    /// Whether the folder name is currently being edited in this panel.
    /// Reported to the parent so it can release the global navigation
    /// key handlers while the text field owns the keyboard.
    @Binding var isEditing: Bool
    /// When true, the panel opens straight into rename mode with the title
    /// field focused. Used for folders created by drag & drop.
    var autoEditTitle: Bool = false

    @State private var editingTitle: Bool = false
    @State private var titleText: String = ""
    @FocusState private var titleFieldFocused: Bool
    @Environment(\.colorScheme) private var colorScheme

    private let gridSpacing: CGFloat = 0
    private let gridPadding: CGFloat = 11.2
    private let gridTopPadding: CGFloat = 4
    private let itemHeight: CGFloat = 90
    private let panelPadding: CGFloat = 56

    private var tileScaleWidth: CGFloat { CGFloat(tileScale) }

    /// Title color follows the system appearance: white on the dark
    /// frosted-glass panel, black on the light one, so it stays legible.
    private var titleForeground: Color {
        colorScheme == .dark ? .white : .black
    }

    var body: some View {
        ZStack {
            if editingTitle {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        // Tapping outside the title editor commits the name.
                        commitTitleEdit()
                    }
            }

            VStack(spacing: 0) {
                header
                    .zIndex(1)

                GeometryReader { geo in
                    let availableWidth = geo.size.width - gridPadding * 2
                    let computedColumns = max(1, Int((availableWidth + gridSpacing) / (itemHeight * tileScaleWidth + gridSpacing)))
                    let cell = cellWidth(columnCount: computedColumns, availableWidth: availableWidth)

                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: true) {
                            LazyVGrid(
                                columns: Array(repeating: SwiftUIGridItem(.fixed(cell), spacing: gridSpacing), count: computedColumns),
                                spacing: gridSpacing
                            ) {
                                ForEach(Array(apps.enumerated()), id: \.element.id) { (index, app) in
                                    panelCell(app: app, cellWidth: cell, isSelected: selectedAppIndex == index)
                                }
                            }
                            .padding(.top, gridTopPadding)
                            .padding(.horizontal, gridPadding)
                            .padding(.bottom, gridPadding)
                            .animation(.easeInOut(duration: 0.15), value: apps.map(\.id))
                            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                                panelUpdateColumns(width: width)
                            }
                            .onPreferenceChange(PanelCellFramePreferenceKey.self) { frames in
                                cellFrames = frames
                            }
                        }
                        .scrollIndicators(.visible, axes: .vertical)
                        .clipped()
                        .padding(.bottom, 11.2)
                        .onChange(of: selectedAppIndex) { _, newValue in
                            if let index = newValue, apps.indices.contains(index) {
                                proxy.scrollTo(apps[index].id, anchor: .center)
                            }
                        }
                    }
                }
                .contentShape(Rectangle())
                .contextMenu {
                    sortMenu
                }
                .onTapGesture {
                    if editingTitle {
                        commitTitleEdit()
                    } else {
                        onClose()
                    }
                }
            }
        }
        .padding(1)
        .background(
            RoundedRectangle(cornerRadius: 18)
                .fill(.ultraThinMaterial)
        )
        .overlay {
            panelBorder
        }
        .shadow(color: .black.opacity(0.3), radius: 20 * tileScaleWidth, y: 10 * tileScaleWidth)
        .contentShape(Rectangle())
        .opacity(isVisuallyClosed ? 0 : 1)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            panelFrame = frame
        }
        .padding(panelPadding * tileScaleWidth)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .transition(.opacity)
        .onDisappear {
            // Reset the "editing" flag so the parent restores navigation
            // key handling even if the panel was closed mid-rename.
            if editingTitle {
                editingTitle = false
                isEditing = false
                titleFieldFocused = false
            }
        }
        .task(id: autoEditTitle) {
            guard autoEditTitle, !editingTitle else { return }
            try? await Task.sleep(nanoseconds: 150_000_000)
            if Task.isCancelled { return }
            guard autoEditTitle, !editingTitle else { return }
            startEditingTitle()
        }
    }

    private func panelUpdateColumns(width: CGFloat) {
        let columns = max(1, Int(((width - gridPadding * 2) + gridSpacing) / (itemHeight * tileScaleWidth + gridSpacing)))
        if columns != columnsPerRow { columnsPerRow = columns }
    }

    @ViewBuilder
    private var panelBorder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.7), .white.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1.5
                )
            RoundedRectangle(cornerRadius: 19)
                .strokeBorder(Color.black.opacity(0.18), lineWidth: 1)
        }
    }

    private var header: some View {
        ZStack {
            if editingTitle {
                TextField("Название папки", text: $titleText)
                    .font(.system(size: 12 * tileScaleWidth, weight: .medium))
                    .foregroundStyle(titleForeground)
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 18 * tileScaleWidth)
                    .padding(.vertical, 8 * tileScaleWidth)
                    .contentShape(Rectangle())
                    .background(
                        RoundedRectangle(cornerRadius: 18 * tileScaleWidth)
                            .fill(.white.opacity(0.16))
                            .overlay {
                                RoundedRectangle(cornerRadius: 18 * tileScaleWidth)
                                    .strokeBorder(.white.opacity(0.28), lineWidth: 1)
                            }
                            .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                    )
                    .frame(width: editorWidth, height: editorHeight)
                    .onSubmit {
                        commitTitleEdit()
                    }
                    .focused($titleFieldFocused)
            } else if let onDissolve {
                Text(folderName)
                    .font(.system(size: 12 * tileScaleWidth, weight: .medium))
                    .foregroundStyle(titleForeground)
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 18 * tileScaleWidth)
                    .padding(.vertical, 8 * tileScaleWidth)
                    .contentShape(Rectangle())
                    .contextMenu {
                        Button {
                            onDissolve()
                        } label: {
                            Label("Расформировать", systemImage: "square.on.square.dashed")
                        }

                        sortMenu
                    }
                    .onTapGesture(count: 2) {
                        startEditingTitle()
                    }
            } else {
                folderTitleText
                    .contextMenu {
                        sortMenu
                    }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12.6 * tileScaleWidth)
        .padding(.bottom, 0)
    }

    @ViewBuilder
    private var sortMenu: some View {
        if let onSortOptionChanged {
            Picker("Сортировка", selection: Binding(
                get: { sortOption },
                set: { onSortOptionChanged($0) }
            )) {
                ForEach(SortOption.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.inline)
        }
    }

    private var folderTitleText: some View {
        Text(folderName)
            .font(.system(size: 12 * tileScaleWidth, weight: .medium))
            .foregroundStyle(titleForeground)
            .multilineTextAlignment(.center)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 18 * tileScaleWidth)
            .padding(.vertical, 8 * tileScaleWidth)
            .contentShape(Rectangle())
    }

    private var editorWidth: CGFloat {
        let inner = max(0, panelFrame.width - panelPadding * 2 * tileScaleWidth)
        return min(inner, 320 * tileScaleWidth)
    }

    private var editorHeight: CGFloat { 34 * tileScaleWidth }

    private func startEditingTitle() {
        titleText = folderName
        editingTitle = true
        isEditing = true
        titleFieldFocused = true
    }

    private func commitTitleEdit() {
        let trimmed = titleText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            onTitleEdited(trimmed)
        }
        editingTitle = false
        isEditing = false
        titleFieldFocused = false
    }

    private func cellWidth(columnCount: Int, availableWidth: CGFloat) -> CGFloat {
        let total = CGFloat(max(0, columnCount - 1)) * gridSpacing
        return min((availableWidth - total) / CGFloat(columnCount), itemHeight * tileScaleWidth)
    }

    private func panelCell(app: InstalledApp, cellWidth: CGFloat, isSelected: Bool) -> some View {
        // The dragged tile that has left the panel is kept in the tree only as
        // an invisible anchor (the gesture lives here), rendering no element:
        // its data now lives exclusively in the destination list. When the
        // dragged app is in this folder, the cell is the dragged tile itself
        // and renders as a placeholder.
        let isAnchor = app.id == anchorAppId
        let anchorOpacity: Double = isAnchor && !anchorInFolder ? 0 : 1

        return PanelAppTile(app: app, cellWidth: cellWidth, scale: tileScaleWidth, isSelected: isSelected, isPlaceholder: draggedAppId == app.id)
            .opacity(anchorOpacity)
            .id(app.id)
            .contextMenu {
                if let onOpenInFinder {
                    Button {
                        onOpenInFinder(app)
                    } label: {
                        Label("Показать в Finder", systemImage: "arrow.forward.square")
                    }
                }
            }
            .onTapGesture {
                onOpen(app)
            }
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    // onDragBegan is idempotent in the parent: it only
                    // initializes state while no drag proxy exists yet, so
                    // calling it on every change is safe and self-healing.
                    .onChanged { value in
                        onDragBegan(app.id, value.location)
                        onDragMoved(value.location)
                    }
                    .onEnded { value in
                        onDragEnded(value.location)
                    }
            )
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: PanelCellFramePreferenceKey.self, value: [app.id: geo.frame(in: .global)])
                }
            )
    }
}

private struct FolderPanelPreviewWrapper: View {
    @State private var columnsPerRow = 4
    @State private var cellFrames: [UUID: CGRect] = [:]
    @State private var panelFrame: CGRect = .zero
    @State private var isEditing = false

    var body: some View {
        FolderPanelView(
            apps: PreviewHelpers.apps(["Safari", "Mail", "Notes", "Terminal", "Photos"]),
            folderName: "Утилиты",
            folderId: UUID(),
            isVisuallyClosed: false,
            tileScale: 2.0,
            columnsPerRow: $columnsPerRow,
            cellFrames: $cellFrames,
            panelFrame: $panelFrame,
            draggedAppId: nil,
            anchorAppId: nil,
            selectedAppIndex: nil,
            onOpen: { _ in },
            onDragBegan: { _, _ in },
            onDragMoved: { _ in },
            onDragEnded: { _ in },
            onClose: {},
            onTitleEdited: { _ in },
            isEditing: $isEditing
        )
    }
}

#Preview("Folder Panel") {
    FolderPanelPreviewWrapper()
}
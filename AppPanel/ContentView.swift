import SwiftUI

private typealias SwiftUIGridItem = SwiftUI.GridItem

struct ContentView: View {
    @StateObject private var store = InstalledAppsStore()
    @FocusState private var searchFocused: Bool

    private let gridMinimumWidth: CGFloat = 96
    private let gridSpacing: CGFloat = 0
    private let gridPadding: CGFloat = 16
    private let gridIconSide: CGFloat = 48

    @State private var columnsPerRow = 4
    @State private var gridTileWidth: CGFloat = 96
    @State private var cellFrames: [UUID: CGRect] = [:]
    @State private var lastGridWidth: CGFloat = 0

    @State private var panelColumnsPerRow = 4
    @State private var panelCellFrames: [UUID: CGRect] = [:]
    @State private var panelPanelFrame: CGRect = .zero

    @State private var closingFolderPanel = false
    /// True while the folder panel is animating open. Drag input is ignored
    /// during this window: the cursor is already over the panel, but routing
    /// it to main-grid hit testing would act on cells hidden behind it.
    @State private var panelOpening = false
    @State private var titleEditing = false
    private let panelFadeDuration: Double = 0.25

    /// Folder whose panel should open straight into rename mode. Set when a
    /// new folder created by drag & drop opens automatically; consumed once
    /// editing starts or the panel closes, so a later manual open of the same
    /// folder never re-triggers it.
    @State private var pendingAutoRenameFolderId: UUID?
    /// Folder created by drag & drop during the current drag, if any. Used to
    /// recognize a release inside the panel of a freshly created folder.
    @State private var dragCreatedFolderId: UUID?

    /// Whether the settings modal is open. While open, the main panel is
    /// locked behind a dimming layer (input is not forwarded to the grid).
    @State private var showSettings = false

    /// Tile scale multiplier: 1 = base size (small), 4 = maximum (huge).
    /// Written by SettingsPanel (shared through @AppStorage storage).
    @AppStorage("gridTileScale") private var tileScale: Double = 1

    @State private var panelScale: Double = 1.0
    @State private var panelScaleOffset: CGSize = .zero
    @State private var panelSourceTileFrame: CGRect?

    // MARK: - Drag & drop state

    @State private var dragOrigin: DragOrigin = .none
    @State private var dragLocation: CGPoint?
    @State private var draggedItem: GridItem?
    @State private var draggedAppId: UUID?
    @State private var ghostCellId: UUID?
    @State private var panelAnchorAppId: UUID?
    @State private var tempFolderCellId: UUID?
    @State private var dwellTask: Task<Void, Never>?
    @State private var dwellKey: String?
    /// Incremented on every drag start. The mouse-release safety net captures
    /// the generation it saw at release time and only acts while that
    /// generation is still current, so a cleanup can never clear a drag that
    /// has already restarted.
    @State private var dragGeneration = 0

    // MARK: - System-level drag tracking

    /// System mouse monitors that keep feeding move/end events while a drag
    /// is active. SwiftUI cancels in-progress drag gestures when the view
    /// hierarchy changes around the dragging view — most notably when the
    /// folder panel opens mid-drag — which would freeze the drag indicator and
    /// stop all drag interaction. These monitors make the drag independent of
    /// the gesture's lifetime, so it keeps working after the panel opens.
    @State private var dragMonitors: [Any] = []
    /// Maps NSEvent window coordinates into the SwiftUI `.global` coordinate
    /// space used by cell frames, hit testing and the drag overlay. Calibrated
    /// once per drag, when a known-good gesture location is available.
    @State private var dragCoordinateOffset: CGPoint = .zero

    var body: some View {
        ZStack {
            mainPanel
                .allowsHitTesting(!showSettings)

            if showSettings {
                settingsOverlay
            }

            if store.activeFolderId != nil, !closingFolderPanel, !panelApps.isEmpty {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .allowsHitTesting(false)

                Rectangle()
                    .fill(Color.white.opacity(0.0001))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        closeFolderPanel()
                    }
            }

            if store.activeFolderId != nil, !panelApps.isEmpty {
                FolderPanelView(
                    apps: panelApps,
                    folderName: store.activeFolderName,
                    folderId: store.activeFolderId,
                    isVisuallyClosed: false,
                    tileScale: tileScale,
                    columnsPerRow: $panelColumnsPerRow,
                    cellFrames: $panelCellFrames,
                    panelFrame: $panelPanelFrame,
                    draggedAppId: draggedAppId,
                    anchorAppId: panelAnchorAppId,
                    anchorInFolder: anchorInFolder,
                    selectedAppIndex: store.selectedFolderAppIndex,
                    onOpen: { app in
                        openAppFromPanel(app)
                    },
                    onDragBegan: { appId, location in
                        beginPanelDrag(appId: appId, location: location)
                    },
                    onDragMoved: { location in
                        handleDragMove(location: location)
                    },
                    onDragEnded: { location in
                        handleDragEnded(at: location)
                    },
                    onClose: {
                        closeFolderPanel()
                    },
                    onTitleEdited: { newTitle in
                        guard let folderId = store.activeFolderId else { return }
                        store.renameFolder(folderId: folderId, newName: newTitle)
                    },
                    onDissolve: {
                        guard let folderId = store.activeFolderId else { return }
                        closeFolderPanel()
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: UInt64(panelFadeDuration * 1e9) + 60_000_000)
                            if Task.isCancelled { return }
                            store.dissolveFolder(folderId: folderId)
                        }
                    },
                    onOpenInFinder: { app in
                        revealInFinder(app.url)
                    },
                    sortOption: store.activeFolderId.map { store.effectiveSortOption(for: $0) } ?? .notSet,
                    onSortOptionChanged: { option in
                        guard let folderId = store.activeFolderId else { return }
                        store.setFolderSortOption(option, folderId: folderId)
                    },
                    isEditing: $titleEditing,
                    autoEditTitle: panelAutoEditTitle
                )
                .opacity(closingFolderPanel ? 0 : 1)
                .scaleEffect(panelScale)
                .offset(panelScaleOffset)
            }

            if let location = dragLocation {
                if let item = draggedItem, item.isFolder {
                    DragFolderIndicator(
                        item: item,
                        location: location,
                        scale: CGFloat(tileScale),
                        name: store.folderNames[item.id] ?? "Папка"
                    )
                } else if let app = draggedItem?.primaryApp {
                    DragIndicator(app: app, location: location, scale: CGFloat(tileScale))
                } else if let appId = draggedAppId, let app = store.liveApp(for: appId) {
                    DragIndicator(app: app, location: location, scale: CGFloat(tileScale))
                }
            }
        }
        .ignoresSafeArea(edges: .top)
        .onReceive(NotificationCenter.default.publisher(for: .appPanelSystemMouseUp)) { _ in
            clearStuckDragIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: .appPanelWindowDidBecomeKey)) { _ in
            // Hand keyboard focus to the search field as soon as the window is
            // key, so the user can type a filter or drive navigation at once.
            // Skip while the settings modal or a folder rename owns the input.
            guard !showSettings, !titleEditing else { return }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 60_000_000)
                searchFocused = true
            }
        }
        .onKeyPress(keys: [.escape]) { _ in
            if showSettings {
                closeSettings()
                return .handled
            }
            if store.activeFolderId != nil {
                closeFolderPanel()
                return .handled
            }
            return .ignored
        }
        .task { await store.load() }
        .task(id: store.activeFolderId) {
            guard let folderId = store.activeFolderId else { return }
            guard closingFolderPanel else {
                // The panel appeared without the open animation (stale path):
                // clear any shrink scale a previous close left behind.
                panelScale = 1.0
                panelScaleOffset = .zero
                return
            }

            var panelFrame = panelPanelFrame
            var stableFrame = panelFrame
            for _ in 0..<30 {
                if Task.isCancelled { return }
                try? await Task.sleep(nanoseconds: 20_000_000)
                panelFrame = panelPanelFrame
                guard panelFrame.width > 0, panelFrame.height > 0 else {
                    stableFrame = panelFrame
                    continue
                }
                if panelFrame == stableFrame { break }
                stableFrame = panelFrame
            }

            let cellFrame = cellFrames[folderId] ?? panelSourceTileFrame ?? .zero

            guard cellFrame.width > 0, stableFrame.width > 0, stableFrame.height > 0 else {
                panelScale = 1.0
                panelScaleOffset = .zero
                closingFolderPanel = false
                panelOpening = false
                return
            }

            panelScale = panelStartScale(for: cellFrame)
            panelScaleOffset = panelShrinkOffset(toScale: panelScale, tileFrame: cellFrame, panelFrame: stableFrame)
            await Task.yield()

            withAnimation(.easeInOut(duration: panelFadeDuration)) {
                panelScale = 1.0
                panelScaleOffset = .zero
                closingFolderPanel = false
                panelOpening = false
            }
        }
        .onChange(of: closingFolderPanel) { _, isClosing in
            guard isClosing, store.activeFolderId != nil else { return }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(panelFadeDuration * 1e9) + 60_000_000)
                if Task.isCancelled { return }
                guard closingFolderPanel else { return }
                // While a drag is still active the panel must stay mounted so
                // the drag gesture (hosted on its anchor cell) survives; the
                // drag-end handler closes the folder once the drag finishes.
                guard draggedAppId == nil else { return }
                store.closeFolder()
                closingFolderPanel = false
            }
        }
        .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .return]) { press in
            let panelIsOpen = store.activeFolderId != nil && !closingFolderPanel

            // While renaming the folder, leave the arrow keys and Return to
            // the text field so they navigate/edit the name instead of
            // navigating the panel grid.
            if titleEditing {
                return .ignored
            }

            if panelIsOpen {
                let columns = max(1, panelColumnsPerRow)
                switch press.key {
                case .upArrow:
                    store.moveFolderSelection(in: .up, columnsPerRow: columns)
                    return .handled
                case .downArrow:
                    store.moveFolderSelection(in: .down, columnsPerRow: columns)
                    return .handled
                case .leftArrow:
                    store.moveFolderSelection(in: .left, columnsPerRow: columns)
                    return .handled
                case .rightArrow:
                    store.moveFolderSelection(in: .right, columnsPerRow: columns)
                    return .handled
                case .return:
                    // A selection opens that app. With nothing selected, close
                    // the panel through the same shrink animation Esc uses —
                    // the store's openFolderSelection() would drop the panel
                    // abruptly via closeFolder() instead.
                    if let index = store.selectedFolderAppIndex,
                       store.currentFolderApps.indices.contains(index) {
                        store.openFolderSelection()
                    } else {
                        closeFolderPanel()
                    }
                    return .handled
                default:
                    return .ignored
                }
            }

            switch press.key {
            case .upArrow: store.moveSelection(in: .up, columnsPerRow: columnsPerRow); return .handled
            case .downArrow: store.moveSelection(in: .down, columnsPerRow: columnsPerRow); return .handled
            case .leftArrow: store.moveSelection(in: .left, columnsPerRow: columnsPerRow); return .handled
            case .rightArrow: store.moveSelection(in: .right, columnsPerRow: columnsPerRow); return .handled
            case .return:
                // Folders must open through the animated path, exactly like a
                // mouse click: the raw store call leaves the panel scale at
                // whatever value the previous close left behind.
                if let index = store.selectedIndex,
                   store.filteredGridItems.indices.contains(index),
                   store.filteredGridItems[index].isFolder {
                    openFolderAnimated(store.filteredGridItems[index].id)
                } else {
                    store.openSelected()
                }
                return .handled
            default: return .ignored
            }
        }
        .onChange(of: store.searchText) { _, _ in
            if store.isFilterActive { closeFolderPanel() }
        }
        .onChange(of: tileScale) { _, _ in
            syncColumnsPerRow(for: lastGridWidth)
        }
        .onChange(of: titleEditing) { _, editing in
            // Editing started (manually or via auto-rename): consume the
            // pending request so a later open of the same folder never
            // re-triggers rename mode.
            if editing {
                pendingAutoRenameFolderId = nil
            } else {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 60_000_000)
                    guard !showSettings, !titleEditing else { return }
                    searchFocused = true
                }
            }
        }
    }

    /// Whether the open folder panel should start in rename mode: true when
    /// the panel's folder is the one awaiting auto-rename.
    private var panelAutoEditTitle: Bool {
        guard let pending = pendingAutoRenameFolderId else { return false }
        return store.activeFolderId == pending
    }

    /// Apps rendered inside the open folder panel. While a dragged app has
    /// left the panel but its source cell is still the drag gesture's anchor,
    /// it is kept at the end of the list as an invisible anchor.
    private var panelApps: [InstalledApp] {
        var apps = store.currentFolderItems ?? []
        if let anchorId = panelAnchorAppId,
           !apps.contains(where: { $0.id == anchorId }),
           let app = store.liveApp(for: anchorId) {
            apps.append(app)
        }
        return apps
    }

    /// Whether the anchored dragged app is one of the current folder's members.
    /// When it is, its cell is the dragged tile and renders as a placeholder;
    /// when it is not, the appended anchor is invisible.
    private var anchorInFolder: Bool {
        guard let anchorId = panelAnchorAppId else { return false }
        return store.currentFolderItems?.contains(where: { $0.id == anchorId }) ?? false
    }

    private var gridArea: some View {
        GeometryReader { geo in
            let availableWidth = geo.size.width - gridPadding * 2
            let columnCount = gridColumnCount(for: availableWidth)
            let cellWidth = gridCellWidth(columnCount: columnCount, availableWidth: availableWidth)

            if store.isFilterActive && store.filteredGridItems.isEmpty {
                Text("Нет результатов")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: true) {
                        grid(columnCount: columnCount, cellWidth: cellWidth)
                    }
                    .scrollIndicators(.visible, axes: .vertical)
                    .onChange(of: store.selectedIndex) { _, newValue in
                        if let index = newValue, store.filteredGridItems.indices.contains(index) {
                            proxy.scrollTo(cellScrollID(for: store.filteredGridItems[index]), anchor: .center)
                        }
                    }
                }
            }
        }
        // Taps on free space inside the grid area (the ScrollView swallows
        // plain clicks that never reach the outer panel gesture). Tiles claim
        // their own taps, so this only fires on empty cells' surroundings.
        .contentShape(Rectangle())
        .contextMenu {
            mainSortMenu
        }
        .onTapGesture {
            guard dragOrigin == .none else { return }
            WindowAnimator.shared.closeCurrentWindow()
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            lastGridWidth = width
            syncColumnsPerRow(for: width)
        }
    }

    /// Sort controls for the main list: the sort option as a radio picker
    /// (checked against the effective option, so the settings default shows
    /// as selected) plus the "folders first" toggle.
    @ViewBuilder
    private var mainSortMenu: some View {
        Picker("Сортировка", selection: Binding(
            get: { store.effectiveMainSortOption },
            set: { store.setMainSortOption($0) }
        )) {
            ForEach(SortOption.allCases) { option in
                Text(option.title).tag(option)
            }
        }
        .pickerStyle(.inline)

        Toggle("Папки в начале", isOn: Binding(
            get: { store.foldersFirst },
            set: { store.setFoldersFirst($0) }
        ))
    }

    private func syncColumnsPerRow(for width: CGFloat) {
        let columns = gridColumnCount(for: width - gridPadding * 2)
        if columns != columnsPerRow { columnsPerRow = columns }
    }

    /// Base (x1) width of a grid tile.
    private var tileBaseWidth: CGFloat { gridMinimumWidth * CGFloat(tileScale) }

    private func gridColumnCount(for width: CGFloat) -> Int {
        let columns = Int((width + gridSpacing) / (tileBaseWidth + gridSpacing))
        return max(1, columns)
    }

    private func gridCellWidth(columnCount: Int, availableWidth: CGFloat) -> CGFloat {
        let totalSpacing = CGFloat(max(0, columnCount - 1)) * gridSpacing
        return (availableWidth - totalSpacing) / CGFloat(columnCount)
    }

    private func grid(columnCount: Int, cellWidth: CGFloat) -> some View {
        LazyVGrid(
            columns: Array(repeating: SwiftUIGridItem(.fixed(cellWidth), spacing: gridSpacing), count: columnCount),
            spacing: gridSpacing
        ) {
            ForEach(Array(store.filteredGridItems.enumerated()), id: \.element.id) { index, item in
                gridCell(item: item, index: index, cellWidth: cellWidth)
            }
        }
        .padding(gridPadding)
        .animation(.easeInOut(duration: 0.2), value: store.filteredGridItems.map { $0.id })
        .onPreferenceChange(CellFramePreferenceKey.self) { frames in
            cellFrames = frames
            if let width = frames.values.first?.width, width > 0 {
                gridTileWidth = width
            }
        }
    }

    private func gridCell(item: GridItem, index: Int, cellWidth: CGFloat) -> some View {
        AppGridItem(
            item: item,
            isSelected: store.selectedIndex == index,
            isPlaceholder: store.draggedSourceIndex == index,
            cellWidth: cellWidth,
            folderName: store.folderNames[item.id],
            folderSortOption: item.isFolder ? store.effectiveSortOption(for: item.id) : .notSet,
            contentScale: CGFloat(tileScale),
            onSelect: { store.select(at: index) },
            onActivate: {
                if item.isFolder {
                    openFolderAnimated(item.id)
                } else if let app = item.primaryApp {
                    AppLauncher.open(app.url)
                    WindowAnimator.shared.closeCurrentWindow()
                }
            },
            onDragBegan: { location in
                beginGridDrag(item: item, location: location)
            },
            onDragMoved: { location in
                handleDragMove(location: location)
            },
            onDragEnded: { location in
                handleDragEnded(at: location)
            }
        )
        .id(cellScrollID(for: item))
        .contextMenu {
            if item.isFolder {
                Button {
                    store.dissolveFolder(folderId: item.id)
                } label: {
                    Label("Расформировать", systemImage: "square.on.square.dashed")
                }

                Picker("Сортировка папки", selection: Binding(
                    get: { store.effectiveSortOption(for: item.id) },
                    set: { store.setFolderSortOption($0, folderId: item.id) }
                )) {
                    ForEach(SortOption.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.inline)
            } else if let url = item.primaryApp?.url {
                Button {
                    revealInFinder(url)
                } label: {
                    Label("Показать в Finder", systemImage: "arrow.forward.square")
                }
            }

            mainSortMenu
        }
    }

    /// Reveals the app's bundle in Finder, selected, then dismisses the panel
    /// and window like opening an app does.
    private func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
        if store.activeFolderId != nil {
            closeFolderPanel()
        }
        WindowAnimator.shared.closeCurrentWindow()
    }

    private func cellScrollID(for item: GridItem) -> String {
        "cell-\(item.id.uuidString)"
    }

    // MARK: - Drag & drop

    private var panelIsOpen: Bool {
        store.activeFolderId != nil && !closingFolderPanel
    }

    private var currentDraggedCellId: UUID? {
        guard let idx = store.draggedSourceIndex, store.gridItems.indices.contains(idx) else { return nil }
        return store.gridItems[idx].id
    }

    private func mainGridHit(for location: CGPoint) -> CellHit? {
        guard let (cellId, frame) = cellFrames.first(where: { $0.value.contains(location) }),
              let index = store.gridItems.firstIndex(where: { $0.id == cellId }) else { return nil }

        let relativeX = location.x - frame.minX
        let zone: DragZone = relativeX < frame.width / 3 ? .left : (relativeX > frame.width * 2 / 3 ? .right : .center)
        return CellHit(cellId: cellId, index: index, zone: zone)
    }

    private func panelTileHit(for location: CGPoint) -> (appId: UUID, index: Int, zone: DragZone)? {
        guard let (appId, frame) = panelCellFrames.first(where: { $0.value.contains(location) }),
              let index = panelApps.firstIndex(where: { $0.id == appId }) else { return nil }

        let relativeX = location.x - frame.minX
        let zone: DragZone = relativeX < frame.width / 3 ? .left : (relativeX > frame.width * 2 / 3 ? .right : .center)
        return (appId: appId, index: index, zone: zone)
    }

    private func mainGridInsertIndex(for location: CGPoint) -> Int {
        guard let hit = mainGridHit(for: location) else { return store.gridItems.count }
        switch hit.zone {
        case .left: return hit.index
        case .right: return hit.index + 1
        case .center: return hit.index
        }
    }

    /// Insertion index for a reorder, accounting for the dragged tile being
    /// removed from its source position *first*. Removing the source shifts
    /// every element after it left by one, so the destination must be
    /// decremented whenever the source sits before the target. `placingAfterTarget`
    /// selects the right zone (drop after the target) versus the left zone
    /// (drop before it).
    private func reorderDestination(sourceIndex: Int, targetIndex: Int, placingAfterTarget: Bool) -> Int {
        let sourceBeforeTarget = sourceIndex < targetIndex
        if placingAfterTarget {
            return sourceBeforeTarget ? targetIndex : targetIndex + 1
        }
        return sourceBeforeTarget ? targetIndex - 1 : targetIndex
    }

    private func beginGridDrag(item: GridItem, location: CGPoint) {
        guard draggedAppId == nil, dragOrigin == .none else { return }
        guard !store.isFilterActive else { return }

        dragGeneration += 1
        draggedItem = item
        draggedAppId = item.primaryApp?.id
        dragOrigin = .grid
        dragLocation = location
        store.beginDrag(item: item)
        startSystemDragTracking(from: location)
    }

    private func beginPanelDrag(appId: UUID, location: CGPoint) {
        guard draggedAppId == nil, dragOrigin == .none else { return }
        guard !store.isFilterActive else { return }

        dragGeneration += 1
        draggedAppId = appId
        dragOrigin = .panel
        dragLocation = location
        store.beginPanelDrag(appId: appId)
        startSystemDragTracking(from: location)
    }

    // MARK: - System drag tracking

    private func startSystemDragTracking(from gestureLocation: CGPoint) {
        guard dragMonitors.isEmpty else { return }
        dragCoordinateOffset = Self.coordinateOffset(for: gestureLocation)

        let monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { event in
            // Once the drag state is cleared (by the gesture ending normally),
            // ignore further system events until the next drag begins.
            guard self.dragOrigin != .none else { return event }
            guard let location = self.globalDragLocation(for: event) else { return event }
            if event.type == .leftMouseDragged {
                self.handleDragMove(location: location)
            } else if event.type == .leftMouseUp {
                self.handleDragEnded(at: location)
            }
            return event
        }
        if let monitor { dragMonitors.append(monitor) }
    }

    private func stopSystemDragTracking() {
        for token in dragMonitors { NSEvent.removeMonitor(token) }
        dragMonitors = []
    }

    /// Converts an NSEvent into the SwiftUI `.global` coordinate space used by
    /// cell frames, hit testing and the drag overlay. NSEvent locations are in
    /// the window's base coordinate system (bottom-left origin); SwiftUI uses
    /// a top-left origin. With the full-size content view style the two spaces
    /// share an origin, so flipping the y axis against the content height is
    /// sufficient. The calibration offset absorbs any residual difference
    /// between coordinate spaces.
    private func globalDragLocation(for event: NSEvent) -> CGPoint? {
        guard let window = event.window else { return nil }
        let height = window.contentView?.frame.height ?? window.frame.height
        let inWindow = CGPoint(x: event.locationInWindow.x, y: height - event.locationInWindow.y)
        return CGPoint(
            x: inWindow.x + dragCoordinateOffset.x,
            y: inWindow.y + dragCoordinateOffset.y
        )
    }

    /// Calibrates `dragCoordinateOffset` by comparing the known gesture
    /// location with the current cursor position expressed in window
    /// coordinates. The offset makes system drag events land in the same
    /// coordinate space the gesture already uses.
    private static func coordinateOffset(for gestureLocation: CGPoint) -> CGPoint {
        guard let window = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible }) else {
            return .zero
        }
        let mouse = NSEvent.mouseLocation
        let contentHeight = window.contentView?.frame.height ?? window.frame.height
        let windowTopLeft = CGPoint(
            x: mouse.x - window.frame.minX,
            y: contentHeight - (mouse.y - window.frame.minY)
        )
        return CGPoint(
            x: gestureLocation.x - windowTopLeft.x,
            y: gestureLocation.y - windowTopLeft.y
        )
    }

    private func handleDragMove(location: CGPoint) {
        dragLocation = location

        if store.activeFolderId != nil {
            if panelOpening {
                // The panel is still animating open; ignore drag targets until
                // it settles so actions never land on cells behind it.
                cancelDwell()
                return
            }
            if closingFolderPanel {
                // The folder is closing after an exit: the drag continues in
                // the main list.
                handleMainGridDragMove(location: location)
            } else {
                handlePanelDragMove(location: location)
            }
        } else {
            handleMainGridDragMove(location: location)
        }
    }

    private func handlePanelDragMove(location: CGPoint) {
        guard draggedAppId != nil else { return }

        guard panelPanelFrame.contains(location) else {
            armDwell(key: "panel-exit", delayMillis: 400) {
                performPanelExit(at: dragLocation ?? location)
            }
            return
        }

        guard let hit = panelTileHit(for: location), hit.appId != draggedAppId else {
            cancelDwell()
            return
        }

        switch hit.zone {
        case .left, .right:
            let placingAfterTarget = hit.zone == .right
            armDwell(key: "panel-\(hit.appId)-\(hit.zone)", delayMillis: 100) {
                guard let appId = draggedAppId,
                      let sourceIndex = panelApps.firstIndex(where: { $0.id == appId }) else { return }
                let destination = reorderDestination(sourceIndex: sourceIndex, targetIndex: hit.index, placingAfterTarget: placingAfterTarget)
                store.reorderFolderApp(appId: appId, to: destination)
            }
        case .center:
            cancelDwell()
        }
    }

    private func handleMainGridDragMove(location: CGPoint) {
        guard draggedAppId != nil else { return }

        let hit = mainGridHit(for: location)

        // Leaving the target tile's center zone cancels the pending temporary
        // folder: the flag is removed and the scheduled open is dropped.
        if tempFolderCellId != nil, !(hit?.cellId == tempFolderCellId && hit?.zone == .center) {
            cancelTemporaryFolder()
        }

        guard let hit else {
            cancelDwell()
            return
        }

        guard hit.cellId != currentDraggedCellId else {
            cancelDwell()
            return
        }

        switch hit.zone {
        case .left:
            armDwell(key: "grid-left-\(hit.cellId)", delayMillis: 100) {
                guard let sourceIndex = store.draggedSourceIndex else { return }
                let destination = reorderDestination(sourceIndex: sourceIndex, targetIndex: hit.index, placingAfterTarget: false)
                store.reorder(to: destination)
            }
        case .right:
            armDwell(key: "grid-right-\(hit.cellId)", delayMillis: 100) {
                guard let sourceIndex = store.draggedSourceIndex else { return }
                let destination = reorderDestination(sourceIndex: sourceIndex, targetIndex: hit.index, placingAfterTarget: true)
                store.reorder(to: destination)
            }
        case .center:
            if hit.cellId == tempFolderCellId {
                // A scheduled open is already running for this temporary
                // folder; dwelling here must not re-arm a shorter dwell that
                // would open the folder early.
                return
            }
            if store.gridItems.indices.contains(hit.index), store.gridItems[hit.index].isFolder {
                // Existing folder: open after a single 1s dwell over the
                // center zone. While the dwell is pending, its key blocks
                // mouse-move re-arms from restarting the timer.
                armDwell(key: "grid-center-\(hit.cellId)", delayMillis: 1000) {
                    openFolderDuringDrag(folderId: hit.cellId)
                }
            } else {
                armDwell(key: "grid-center-\(hit.cellId)", delayMillis: 200) {
                    centerDwellAction(for: hit)
                }
            }
        }
    }

    private func centerDwellAction(for hit: CellHit) {
        guard draggedItem?.isFolder != true else { return }
        guard let draggedCellId = currentDraggedCellId, store.gridItems.indices.contains(hit.index) else { return }

        let item = store.gridItems[hit.index]

        if hit.cellId == tempFolderCellId {
            openFolderDuringDrag(folderId: hit.cellId)
        } else if item.apps.count == 1 {
            store.makeTemporaryFolder(targetCellId: hit.cellId, sourceCellId: draggedCellId)
            tempFolderCellId = hit.cellId
            scheduleFolderOpen(for: hit.cellId)
        }
    }

    private func scheduleFolderOpen(for cellId: UUID) {
        dwellTask?.cancel()
        dwellKey = nil
        dwellTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if Task.isCancelled { return }
            openFolderDuringDrag(folderId: cellId)
        }
    }

    private func openFolderDuringDrag(folderId: UUID) {
        guard store.activeFolderId == nil || store.activeFolderId != folderId || closingFolderPanel else { return }
        guard draggedItem?.isFolder != true,
              let draggedCellId = currentDraggedCellId,
              let appId = draggedAppId else { return }

        store.pushAppIntoFolder(folderId: folderId, appId: appId)
        ghostCellId = draggedCellId
        // The temporary-folder phase is consumed once the folder opens.
        if tempFolderCellId == folderId {
            store.unsetTemporaryFolder(cellId: folderId)
            tempFolderCellId = nil
        }
        dragCreatedFolderId = folderId
        openFolderAnimated(folderId)
    }

    private func performPanelExit(at location: CGPoint) {
        guard let appId = draggedAppId, dragOrigin != .none else { return }

        let targetIndex = mainGridInsertIndex(for: location)

        if dragOrigin == .panel {
            store.removeAppFromFolder(appId: appId, reinsertAt: targetIndex)
            panelAnchorAppId = appId
        } else if dragOrigin == .grid {
            guard let folderId = store.activeFolderId, let ghostId = ghostCellId else { return }
            store.pullAppBackFromFolder(folderId: folderId, appId: appId, ghostCellId: ghostId)
            if let tempId = tempFolderCellId {
                store.unsetTemporaryFolder(cellId: tempId)
                tempFolderCellId = nil
            }
            panelAnchorAppId = nil
        }

        store.clearPanelDrag()
        dragOrigin = .grid

        if let idx = store.gridItems.firstIndex(where: { $0.primaryApp?.id == appId }) {
            store.beginDrag(item: store.gridItems[idx])
        }

        closeFolderPanel()
    }

    private func handleDragEnded(at location: CGPoint) {
        // The drag may be ended by both the SwiftUI gesture and the system
        // mouse-up monitor; only the first invocation should process the drop.
        guard dragOrigin != .none else { return }

        if panelOpening {
            // Released while the panel was still animating open: the dragged
            // app stays in the folder it was pushed into.
            if let ghostId = ghostCellId {
                store.discardGhostCell(cellId: ghostId)
            }
            finishDrag()
            return
        }

        if panelIsOpen {
            if panelPanelFrame.contains(location) {
                if dragOrigin == .grid, let ghostId = ghostCellId {
                    store.discardGhostCell(cellId: ghostId)
                }
                // The drag ended inside the panel of a folder created during
                // this drag: open it straight into rename mode.
                if dragCreatedFolderId == store.activeFolderId {
                    pendingAutoRenameFolderId = store.activeFolderId
                }
            } else {
                performPanelExit(at: location)
            }
            finishDrag()
            return
        }

        if let hit = mainGridHit(for: location), hit.cellId != currentDraggedCellId {
            let item = store.gridItems[hit.index]
            if hit.zone == .center {
                // Only standalone app tiles can be merged into a folder; a
                // dragged folder tile must not corrupt another folder's list.
                if draggedItem?.isFolder != true, item.isFolder, !panelIsOpen {
                    if let appId = draggedAppId, let draggedCellId = currentDraggedCellId {
                        store.pushAppIntoFolder(folderId: hit.cellId, appId: appId)
                        store.discardGhostCell(cellId: draggedCellId)
                        // An existing folder only gains the app and stays closed;
                        // a folder created during this drag (temporary flag) opens
                        // after the drop.
                        if item.isTemporaryFolder {
                            store.unsetTemporaryFolder(cellId: hit.cellId)
                            // The new folder opens right after the drop: rename it.
                            pendingAutoRenameFolderId = hit.cellId
                            openFolderAnimated(hit.cellId)
                        }
                    }
                } else if hit.cellId == tempFolderCellId {
                    if let draggedCellId = currentDraggedCellId {
                        store.commitTemporaryFolder(targetCellId: hit.cellId, dropCellId: draggedCellId)
                    }
                } else if tempFolderCellId != nil {
                    store.unsetTemporaryFolder(cellId: tempFolderCellId!)
                }
            }
        }

        finishDrag()
    }

    private func finishDrag() {
        dwellTask?.cancel()
        dwellTask = nil
        dwellKey = nil

        if let tempId = tempFolderCellId {
            store.unsetTemporaryFolder(cellId: tempId)
        }

        // Remove the empty ghost cell a drag-in left behind. The app is either
        // back in the ghost (pulled out during the drag) or stays in the
        // folder; in the latter case the ghost would otherwise linger as an
        // empty tile in the grid.
        if let ghostId = ghostCellId {
            store.discardGhostCell(cellId: ghostId)
        }

        dragOrigin = .none
        dragLocation = nil
        draggedItem = nil
        draggedAppId = nil
        ghostCellId = nil
        panelAnchorAppId = nil
        tempFolderCellId = nil
        dragCreatedFolderId = nil

        stopSystemDragTracking()

        store.cancelReorder()
        store.clearPanelDrag()

        if closingFolderPanel {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(panelFadeDuration * 1e9))
                if Task.isCancelled { return }
                guard closingFolderPanel else { return }
                store.closeFolder()
                closingFolderPanel = false
            }
        }
    }

    /// Safety net for cancelled drags. If the gesture's `onEnded` never fires
    /// (SwiftUI cancels the drag when views are inserted above the dragging
    /// cell mid-drag), the drag state stays set: the overlay indicator freezes
    /// on screen and every later drag is rejected by the `begin*Drag` guards.
    /// On each system mouse release, wait briefly for the gesture to finish
    /// normally, then clear the drag if it is still marked active for the same
    /// generation.
    private func clearStuckDragIfNeeded() {
        let generation = dragGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            guard dragGeneration == generation else { return }
            guard dragOrigin != .none else { return }
            finishDrag()
        }
    }

    private func armDwell(key: String, delayMillis: Int, action: @escaping () -> Void) {
        guard dwellKey != key else { return }
        dwellKey = key
        dwellTask?.cancel()
        dwellTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delayMillis) * 1_000_000)
            if Task.isCancelled { return }
            action()
        }
    }

    private func cancelDwell() {
        dwellTask?.cancel()
        dwellTask = nil
        dwellKey = nil
    }

    /// Cancels a pending temporary folder: removes the flag from the target
    /// cell and drops the scheduled folder-open task. Used when the cursor
    /// leaves the target tile's center zone before the folder is committed.
    private func cancelTemporaryFolder() {
        if let tempId = tempFolderCellId {
            store.unsetTemporaryFolder(cellId: tempId)
            tempFolderCellId = nil
        }
        dwellTask?.cancel()
        dwellTask = nil
        dwellKey = nil
    }

    // MARK: - Panel

    /// Open an app from within the panel, then dismiss the panel and window.
    private func openAppFromPanel(_ app: InstalledApp) {
        AppLauncher.open(app.url)
        closeFolderPanel()
        WindowAnimator.shared.closeCurrentWindow()
    }

    private func closeFolderPanel() {
        pendingAutoRenameFolderId = nil
        let startScale = panelStartScale(for: panelSourceTileFrame ?? .zero)
        let startOffset = panelShrinkOffset(
            toScale: startScale,
            tileFrame: panelSourceTileFrame ?? .zero,
            panelFrame: panelPanelFrame
        )

        withAnimation(.easeInOut(duration: panelFadeDuration)) {
            panelScale = startScale
            panelScaleOffset = startOffset
            closingFolderPanel = true
            panelOpening = false
        }
    }

    private func openFolderAnimated(_ folderId: UUID) {
        let liveFrame = cellFrames[folderId]
        if let liveFrame { panelSourceTileFrame = liveFrame }

        guard store.activeFolderId == nil || store.activeFolderId != folderId else {
            if closingFolderPanel {
                withAnimation(.easeInOut(duration: panelFadeDuration)) {
                    panelScale = 1.0
                    panelScaleOffset = .zero
                    closingFolderPanel = false
                }
            }
            store.openFolder(folderId)
            return
        }

        panelScale = 0.2
        panelScaleOffset = .zero
        closingFolderPanel = true
        panelOpening = true
        store.openFolder(folderId)
    }

    private func panelStartScale(for cellFrame: CGRect) -> Double {
        guard panelPanelFrame.width > 0, cellFrame.width > 0 else { return 0.2 }
        return min(1.0, max(0.1, cellFrame.width / panelPanelFrame.width))
    }

    private func panelShrinkOffset(toScale scale: Double, tileFrame: CGRect, panelFrame: CGRect) -> CGSize {
        guard panelFrame.width > 0, panelFrame.height > 0, tileFrame.width > 0 else { return .zero }
        let tileCenter = CGPoint(x: tileFrame.midX, y: tileFrame.midY)
        let panelCenter = CGPoint(x: panelFrame.midX, y: panelFrame.midY)
        return CGSize(
            width: (1 - scale) * (tileCenter.x - panelCenter.x),
            height: (1 - scale) * (tileCenter.y - panelCenter.y)
        )
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)

            TextField("Поиск", text: $store.searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .focused($searchFocused)
                .onSubmit { store.openSelected() }

            if !store.searchText.isEmpty {
                Button { store.searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            settingsButton
        }
        .padding(.leading, 18)
        .padding(.trailing, 16)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 18)
                .fill(.white.opacity(0.16))
                .overlay {
                    RoundedRectangle(cornerRadius: 18)
                        .strokeBorder(.white.opacity(0.28), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
        )
        .onTapGesture {
            // Claim the bar's taps so the window stays open when focusing the field.
        }
    }

    private var settingsButton: some View {
        Button {
            presentSettings()
        } label: {
            VStack(spacing: 4) {
                ForEach(0..<3) { _ in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(.secondary)
                        .frame(width: 15, height: 2)
                }
            }
            .frame(width: 28, height: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Настройки")
    }

    private var mainPanel: some View {
        let scale = CGFloat(tileScale)
        return VStack(spacing: 0) {
            // The field keeps its fixed size; only its margins from the window
            // edges scale with the tile scale, growing together with the tiles.
            searchField
                .padding(.horizontal, 20 * scale)
                .padding(.top, 20 * scale)
                .padding(.bottom, 12 * scale)

            gridArea
        }
        .onTapGesture {
            // Tapping free space (the grid area and the padding around the
            // search field) closes the window. Tiles, the search field and
            // the folder panel claim their own taps.
            guard dragOrigin == .none else { return }
            WindowAnimator.shared.closeCurrentWindow()
        }
    }

    private func presentSettings() {
        withAnimation(.easeInOut(duration: 0.2)) {
            showSettings = true
        }
    }

    private func closeSettings() {
        withAnimation(.easeOut(duration: 0.15)) {
            showSettings = false
        }
    }

    private var settingsOverlay: some View {
        Color.black.opacity(0.35)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture {
                closeSettings()
            }
            .overlay {
                SettingsPanel(onClose: closeSettings)
            }
    }
}

#Preview {
    ContentView()
}
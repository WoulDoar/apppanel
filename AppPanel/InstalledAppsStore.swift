import SwiftUI
import Combine

@MainActor
final class InstalledAppsStore: ObservableObject {
    @Published private(set) var gridItems: [GridItem] = [] {
        didSet { updateFilteredGridItems() }
    }
    @Published private(set) var isLoading = false
    @Published private(set) var filteredGridItems: [GridItem] = []
    @Published var searchText = "" {
        didSet {
            selectedGridIndex = nil
            updateFilteredGridItems()
        }
    }
    @Published private(set) var selectedGridIndex: Int?

    /// Index of the selected app inside the currently open folder panel,
    /// driven by arrow keys and Return. Resets when the panel opens or closes.
    @Published private(set) var selectedFolderAppIndex: Int?

    var currentFolderApps: [InstalledApp] { currentFolderItems ?? [] }

    // MARK: - Drag & drop

    /// Index of the dragged tile in the main grid, or nil when no main-grid
    /// drag is active. Updated live by `reorder(to:)` so the dragged tile's
    /// placeholder cell follows it.
    @Published private(set) var draggedSourceIndex: Int?

    /// Id of the app dragged from the open folder panel, or nil when no
    /// panel drag is active. Drives the panel tile's placeholder style.
    @Published private(set) var panelDraggedAppId: UUID?

    func beginDrag(item: GridItem) {
        guard !isFilterActive else { return }
        draggedSourceIndex = gridItems.firstIndex { $0.id == item.id }
    }

    func beginPanelDrag(appId: UUID) {
        guard !isFilterActive else { return }
        panelDraggedAppId = appId
    }

    func clearPanelDrag() {
        panelDraggedAppId = nil
        flushPendingCatalogRefresh()
    }

    func cancelReorder() {
        draggedSourceIndex = nil
        flushPendingCatalogRefresh()
    }

    /// The live `InstalledApp` for `appId`, wherever it currently lives
    /// (folder panel or main grid), or nil if it is gone.
    func liveApp(for appId: UUID) -> InstalledApp? {
        if let app = currentFolderItems?.first(where: { $0.id == appId }) { return app }
        for item in gridItems {
            if let app = item.apps.first(where: { $0.id == appId }) { return app }
        }
        return nil
    }

    /// Move the dragged main-grid tile to `destinationIndex`. Applied live
    /// during the drag, with the placeholder following it.
    func reorder(to destinationIndex: Int) {
        guard let sourceIndex = draggedSourceIndex,
              gridItems.indices.contains(destinationIndex),
              sourceIndex != destinationIndex else { return }

        var grid = gridItems
        let moved = grid.remove(at: sourceIndex)
        let clamped = min(max(0, destinationIndex), grid.count)
        grid.insert(moved, at: clamped)

        gridItems = grid
        draggedSourceIndex = clamped
        saveOrder()
    }

    /// Move the dragged app inside the open folder to `destinationIndex`.
    /// Applied live during the drag, like `reorder(to:)` for the main grid.
    func reorderFolderApp(appId: UUID, to destinationIndex: Int) {
        guard let folderId = activeFolderId,
              let folderIndex = gridItems.firstIndex(where: { $0.id == folderId }),
              let appIndex = gridItems[folderIndex].apps.firstIndex(where: { $0.id == appId }),
              destinationIndex != appIndex else { return }

        var folder = gridItems[folderIndex]
        let moved = folder.apps.remove(at: appIndex)
        let clamped = min(max(0, destinationIndex), folder.apps.count)
        folder.apps.insert(moved, at: clamped)

        var grid = gridItems
        grid[folderIndex] = folder
        gridItems = grid

        saveOrder()
    }

    /// Push a dragged main-grid tile into the open folder while the drag is
    /// still active: the app joins the folder list so it can reorder live
    /// there, while its main-grid cell stays behind as an empty ghost. The
    /// ghost keeps the source cell — and the drag gesture it hosts — alive
    /// until the drag commits or leaves the panel.
    func pushAppIntoFolder(folderId: UUID, appId: UUID, at position: Int? = nil) {
        guard let folderIndex = gridItems.firstIndex(where: { $0.id == folderId }),
              let appIndex = gridItems.firstIndex(where: { $0.primaryApp?.id == appId }),
              let app = gridItems[appIndex].primaryApp,
              appIndex != folderIndex,
              !gridItems[folderIndex].apps.contains(where: { $0.id == appId }) else { return }

        var folder = gridItems[folderIndex]
        let insertIndex = position.map { max(0, min($0, folder.apps.count)) } ?? folder.apps.count
        folder.apps.insert(app, at: insertIndex)

        var grid = gridItems
        // The ghost keeps the source cell's identity so the view — and the
        // drag gesture it hosts — survives; the folder stays in its own slot
        // because no cell is removed from the grid.
        let sourceCellId = gridItems[appIndex].id
        grid[appIndex] = GridItem(id: sourceCellId, apps: [])
        grid[folderIndex] = folder

        gridItems = grid
        saveOrder()
        saveFolderNames()
    }

    /// Undo a drag-in: move the app from the folder back into the main-grid
    /// ghost cell it left, restoring the folder. An empty folder is removed
    /// from the grid, like a normal pull-out.
    func pullAppBackFromFolder(folderId: UUID, appId: UUID, ghostCellId: UUID) {
        guard let app = gridItems.first(where: { $0.id == folderId })?.apps.first(where: { $0.id == appId }),
              let folderIndex = gridItems.firstIndex(where: { $0.id == folderId }),
              gridItems[folderIndex].apps.contains(where: { $0.id == appId }) else { return }

        var grid = gridItems
        var folder = grid[folderIndex]
        folder.apps.removeAll { $0.id == appId }
        if folder.apps.isEmpty {
            grid.remove(at: folderIndex)
        } else {
            grid[folderIndex] = folder
        }

        // The ghost cell may have shifted if the folder was removed. Keep its
        // identity so the view hosting the drag gesture is updated in place.
        if let ghostIndex = grid.firstIndex(where: { $0.id == ghostCellId }) {
            grid[ghostIndex] = GridItem(id: ghostCellId, apps: [app])
        } else {
            grid.append(GridItem(apps: [app]))
        }

        gridItems = grid
        saveOrder()
        saveFolderNames()
    }

    /// Remove the empty ghost cell a drag-in left behind once the drag
    /// commits, closing the gap in the main grid.
    func discardGhostCell(cellId: UUID) {
        guard let index = gridItems.firstIndex(where: { $0.id == cellId }),
              gridItems[index].apps.isEmpty else { return }
        var grid = gridItems
        grid.remove(at: index)
        gridItems = grid
        saveOrder()
    }

    /// Add a standalone main-grid cell's app to a folder, removing the cell.
    func addAppToFolder(folderId: UUID, appId: UUID, at position: Int? = nil) {
        guard let folderIndex = gridItems.firstIndex(where: { $0.id == folderId }),
              let appIndex = gridItems.firstIndex(where: { $0.primaryApp?.id == appId }),
              let app = gridItems[appIndex].primaryApp else { return }

        var folder = gridItems[folderIndex]
        guard !folder.apps.contains(where: { $0.id == appId }) else { return }

        let insertIndex = position.map { max(0, min($0, folder.apps.count)) } ?? folder.apps.count
        folder.apps.insert(app, at: insertIndex)

        var grid = gridItems
        grid.remove(at: appIndex)
        let folderIdx = appIndex < folderIndex ? folderIndex - 1 : folderIndex
        grid[folderIdx] = folder

        gridItems = grid
        saveOrder()
        saveFolderNames()
    }

    /// Remove an app from the open folder. With `reinsertAt`, it lands in the
    /// main grid instead; without it the app disappears when the drag ends
    /// without a destination. An empty folder is removed from the grid.
    func removeAppFromFolder(appId: UUID, reinsertAt mainGridIndex: Int? = nil) {
        guard let folderId = activeFolderId,
              let folderIndex = gridItems.firstIndex(where: { $0.id == folderId }),
              let appIndex = gridItems[folderIndex].apps.firstIndex(where: { $0.id == appId }) else { return }

        var folder = gridItems[folderIndex]
        let removedApp = folder.apps[appIndex]
        folder.apps.remove(at: appIndex)

        var grid = gridItems
        if folder.apps.isEmpty {
            grid.remove(at: folderIndex)
        } else {
            grid[folderIndex] = folder
        }

        if let mainGridIndex {
            var insertIndex = mainGridIndex
            if folder.apps.isEmpty, mainGridIndex > folderIndex {
                insertIndex -= 1
            }
            let clamped = min(max(0, insertIndex), grid.count)
            grid.insert(GridItem(apps: [removedApp]), at: clamped)
        }

        gridItems = grid
        saveOrder()
        saveFolderNames()
    }

    /// Move an app from the open folder into another folder cell in the main
    /// grid: the app is removed from the source list and placed in the
    /// destination one.
    func transferAppToFolder(appId: UUID, toFolderId: UUID) {
        guard toFolderId != activeFolderId,
              let app = liveApp(for: appId) else { return }

        var grid = gridItems

        // Remove from the source folder first; indices shift if it empties.
        guard let sourceIndex = grid.firstIndex(where: { $0.id == activeFolderId }),
              let appIndex = grid[sourceIndex].apps.firstIndex(where: { $0.id == appId }) else { return }

        var source = grid[sourceIndex]
        source.apps.remove(at: appIndex)
        if source.apps.isEmpty {
            grid.remove(at: sourceIndex)
        } else {
            grid[sourceIndex] = source
        }

        guard !grid.contains(where: { $0.id == toFolderId && $0.apps.contains(where: { $0.id == appId }) }),
              let targetIndex = grid.firstIndex(where: { $0.id == toFolderId }) else { return }

        grid[targetIndex].apps.append(app)
        gridItems = grid
        saveOrder()
        saveFolderNames()
    }

    // MARK: - Folder grouping (drag)

    /// Flag a cell as a temporary folder (the app under the dragged tile's
    /// cursor becomes the folder container).
    func makeTemporaryFolder(targetCellId: UUID, sourceCellId: UUID) {
        guard let targetIndex = gridItems.firstIndex(where: { $0.id == targetCellId }),
              let sourceIndex = gridItems.firstIndex(where: { $0.id == sourceCellId }),
              targetIndex != sourceIndex else { return }

        var item = gridItems[targetIndex]
        item.isTemporaryFolder = true
        gridItems[targetIndex] = item

        saveOrder()
    }

    /// Unset the temporary folder flag (cursor left the target's center zone
    /// before committing).
    func unsetTemporaryFolder(cellId: UUID) {
        guard let index = gridItems.firstIndex(where: { $0.id == cellId }) else { return }
        let item = gridItems[index]
        guard item.isTemporaryFolder else { return }
        var updated = item
        updated.isTemporaryFolder = false
        gridItems[index] = updated
    }

    /// Commit a temporary folder: move the dragged cell into the target
    /// cell's apps list.
    func commitTemporaryFolder(targetCellId: UUID, dropCellId: UUID) {
        guard let dragIdx = gridItems.firstIndex(where: { $0.id == dropCellId }),
              let targetIdx = gridItems.firstIndex(where: { $0.id == targetCellId }),
              dragIdx != targetIdx else { return }

        let dragCell = gridItems[dragIdx]
        var target = gridItems[targetIdx]

        if let dragApp = dragCell.primaryApp, target.apps.count == 1 {
            target.apps = [target.apps[0], dragApp]
        } else if let dragApp = dragCell.primaryApp {
            target.apps.append(dragApp)
        } else {
            return
        }
        target.isTemporaryFolder = false

        var grid = gridItems
        grid.remove(at: dragIdx)
        let adjustedTarget = dragIdx < targetIdx ? targetIdx - 1 : targetIdx
        grid[adjustedTarget] = target

        gridItems = grid
        draggedSourceIndex = nil
        saveOrder()
        saveFolderNames()
    }

    /// Merge two app cells into one folder on drop (no temporary folder
    /// needed when the dwell was shorter than the creation threshold).
    func mergeCellIntoCell(sourceId: UUID, dragSourceId: UUID) {
        guard let targetIdx = gridItems.firstIndex(where: { $0.id == sourceId }),
              let dragIdx = gridItems.firstIndex(where: { $0.id == dragSourceId }),
              targetIdx != dragIdx else { return }

        let target = gridItems[targetIdx]
        let dragged = gridItems[dragIdx]

        var mergedApps = target.apps
        if let dragApp = dragged.primaryApp {
            mergedApps.append(dragApp)
        } else {
            return
        }

        var grid = gridItems
        grid.remove(at: dragIdx)
        let adjustedTarget = dragIdx < targetIdx ? targetIdx - 1 : targetIdx
        grid[adjustedTarget] = GridItem(apps: mergedApps)

        gridItems = grid
        draggedSourceIndex = nil
        saveOrder()
        saveFolderNames()
    }

    // MARK: - Sorting

    /// Automatic sort for the main list. `notSet` falls back to the default
    /// configured in the settings panel.
    @Published private(set) var mainSortOption: SortOption = .notSet {
        didSet {
            saveSortOptions()
            updateFilteredGridItems()
        }
    }
    /// Per-folder automatic sort overrides, keyed by folder id. Folders
    /// without an entry fall back to the default from settings.
    @Published private(set) var folderSortOptions: [UUID: SortOption] = [:] {
        didSet { saveSortOptions() }
    }
    /// Main-list-only option: keep folders ahead of standalone apps.
    @Published private(set) var foldersFirst = false {
        didSet {
            saveSortOptions()
            updateFilteredGridItems()
        }
    }
    /// Default sort applied to lists without their own setting.
    @Published private(set) var defaultSortOption: SortOption = .notSet {
        didSet {
            saveSortOptions()
            updateFilteredGridItems()
        }
    }

    /// Sort actually applied to the main list: its own setting when set,
    /// otherwise the settings-panel default.
    var effectiveMainSortOption: SortOption {
        mainSortOption == .notSet ? defaultSortOption : mainSortOption
    }

    /// Sort actually applied to a folder: its own setting when set,
    /// otherwise the settings-panel default.
    func effectiveSortOption(for folderId: UUID) -> SortOption {
        let option = folderSortOptions[folderId] ?? .notSet
        return option == .notSet ? defaultSortOption : option
    }

    func setMainSortOption(_ option: SortOption) {
        mainSortOption = option
    }

    func setFolderSortOption(_ option: SortOption, folderId: UUID) {
        folderSortOptions[folderId] = option
    }

    func setFoldersFirst(_ enabled: Bool) {
        foldersFirst = enabled
    }

    func setDefaultSortOption(_ option: SortOption) {
        defaultSortOption = option
    }

    private static let mainSortOptionKey = "mainListSortOption"
    private static let folderSortOptionsKey = "folderSortOptions"
    private static let foldersFirstKey = "mainListFoldersFirst"
    private static let defaultSortOptionKey = "defaultSortOption"

    /// True while `restoreSortOptions` assigns the stored values: the
    /// properties' `didSet` would otherwise save the half-restored state
    /// back to UserDefaults, wiping entries not restored yet.
    private var isRestoringSortOptions = false

    private func saveSortOptions() {
        guard !isRestoringSortOptions else { return }
        let defaults = UserDefaults.standard
        defaults.set(mainSortOption.rawValue, forKey: Self.mainSortOptionKey)
        defaults.set(defaultSortOption.rawValue, forKey: Self.defaultSortOptionKey)
        defaults.set(foldersFirst, forKey: Self.foldersFirstKey)
        defaults.set(
            folderSortOptions.reduce(into: [String: String]()) { $0[$1.key.uuidString] = $1.value.rawValue },
            forKey: Self.folderSortOptionsKey
        )
    }

    private func restoreSortOptions() {
        isRestoringSortOptions = true
        defer { isRestoringSortOptions = false }

        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: Self.mainSortOptionKey), let option = SortOption(rawValue: raw) {
            mainSortOption = option
        }
        if let raw = defaults.string(forKey: Self.defaultSortOptionKey), let option = SortOption(rawValue: raw) {
            defaultSortOption = option
        }
        foldersFirst = defaults.bool(forKey: Self.foldersFirstKey)
        if let stored = defaults.dictionary(forKey: Self.folderSortOptionsKey) as? [String: String] {
            for (key, raw) in stored {
                guard let id = UUID(uuidString: key), let option = SortOption(rawValue: raw) else { continue }
                folderSortOptions[id] = option
            }
        }
    }

    /// Sorts main-grid items by the given option. Folders compare by their
    /// display name; apps by their name. Date sorting uses the earliest
    /// member's added date.
    private func sortedGridItems(_ items: [GridItem], option: SortOption, foldersFirst: Bool) -> [GridItem] {
        guard option != .notSet else { return items }

        let result: [GridItem]
        switch option {
        case .name:
            result = items.sorted { displayName(for: $0).localizedCaseInsensitiveCompare(displayName(for: $1)) == .orderedAscending }
        case .dateAdded:
            result = items.sorted { addedDate(for: $0) < addedDate(for: $1) }
        case .notSet:
            result = items
        }

        guard foldersFirst else { return result }
        return result.sorted { !$0.isFolder && $1.isFolder }
    }

    private func displayName(for item: GridItem) -> String {
        if item.isFolder {
            return folderNames[item.id] ?? item.primaryApp?.name ?? ""
        }
        return item.primaryApp?.name ?? ""
    }

    private func addedDate(for item: GridItem) -> Date {
        item.apps.map(\.addedDate).min() ?? Date.distantPast
    }

    /// Sorts a folder's apps by the given option.
    private func sortedFolderApps(_ apps: [InstalledApp], option: SortOption) -> [InstalledApp] {
        guard option != .notSet else { return apps }
        switch option {
        case .name:
            return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .dateAdded:
            return apps.sorted { $0.addedDate < $1.addedDate }
        case .notSet:
            return apps
        }
    }

    // MARK: - Filter

    /// Whether a filter is currently active (any non-blank search text).
    var isFilterActive: Bool { !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Flat list of matching apps when a filter is active: every matching app,
    /// one cell each, no folders. Empty when no filter is set.
    var flatFilteredApps: [InstalledApp] {
        guard isFilterActive else { return [] }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen = Set<UUID>()
        let matches = gridItems.flatMap(\.apps).filter { app in
            (app.name.localizedCaseInsensitiveContains(query)
                || app.originalName.localizedCaseInsensitiveContains(query))
                && seen.insert(app.id).inserted
        }
        return sortedFolderApps(matches, option: effectiveMainSortOption)
    }

    private func updateFilteredGridItems() {
        guard !isFilterActive else {
            filteredGridItems = flatFilteredApps.map { GridItem(id: $0.id, apps: [$0]) }
            return
        }
        filteredGridItems = sortedGridItems(gridItems, option: effectiveMainSortOption, foldersFirst: foldersFirst)
    }

    // MARK: - Temp folder creation (no physical folder, just flag)

    @Published private(set) var activeFolderId: UUID?

    /// Index of the active folder cell in gridItems (for panel)
    private var activeFolderCellIndex: Int? {
        guard let folderId = activeFolderId else { return nil }
        return gridItems.firstIndex(where: { $0.id == folderId })
    }

    var gridItemsCopy: [GridItem] { gridItems }

    // MARK: - Folder panel

    func openFolder(_ folderId: UUID) {
        activeFolderId = folderId
        selectedFolderAppIndex = nil
    }

    func closeFolder() {
        activeFolderId = nil
        selectedFolderAppIndex = nil
    }

    var currentFolderItems: [InstalledApp]? {
        guard let folderId = activeFolderId else { return nil }
        for item in gridItems {
            if item.id == folderId {
                return sortedFolderApps(item.apps, option: effectiveSortOption(for: folderId))
            }
        }
        return nil
    }

    var activeFolderName: String {
        guard let id = activeFolderId else { return String(localized: "Folder") }
        return folderNames[id] ?? String(localized: "Folder")
    }

    /// Stores custom names for folders
    @Published private(set) var folderNames: [UUID: String] = [:]

    func renameFolder(folderId: UUID, newName: String) {
        guard gridItems.firstIndex(where: { $0.id == folderId }) != nil else { return }
        folderNames[folderId] = newName

        saveFolderNames()

        if activeFolderId == folderId {
            objectWillChange.send()
        }
    }

    /// Key a folder by its sorted member bundle IDs. Only used to migrate
    /// legacy persisted names; folder names are now keyed by UUID.
    private static func folderNameKey(for item: GridItem) -> String {
        item.apps.map { $0.bundleIdentifier }.sorted().joined(separator: ",")
    }

    /// Persist custom folder names keyed by the folder's stable UUID, so
    /// membership changes (an app joining or leaving the folder) never
    /// orphan a name.
    private func saveFolderNames() {
        let persisted = gridItems.reduce(into: [:]) { result, item in
            guard item.isFolder, let name = folderNames[item.id], !name.isEmpty else { return }
            result[item.id.uuidString] = name
        }
        UserDefaults.standard.set(persisted, forKey: Self.folderNamesKey)
    }

    /// Fills `folderNames` from persisted storage: names saved under folder
    /// UUIDs (the current format) plus, for folders whose layout entry
    /// predates UUID storage, names migrated from the legacy membership-
    /// keyed table.
    private func restoreFolderNames(_ items: [GridItem], legacyCandidates: Set<UUID>) {
        if let byId = UserDefaults.standard.object(forKey: Self.folderNamesKey) as? [String: String] {
            for (key, name) in byId where !name.isEmpty {
                if let id = UUID(uuidString: key) {
                    folderNames[id] = name
                }
            }
        }

        var legacyPool = UserDefaults.standard.object(forKey: Self.legacyFolderNamesKey) as? [String: String] ?? [:]
        guard !legacyPool.isEmpty else { return }

        // Exact membership match: unambiguous, safe for every folder.
        for item in items where item.isFolder {
            guard folderNames[item.id] == nil else { continue }
            let key = Self.folderNameKey(for: item)
            if let name = legacyPool.removeValue(forKey: key), !name.isEmpty {
                folderNames[item.id] = name
            }
        }

        // Legacy entries that received a fresh UUID: their members may have
        // changed since the name was saved (an app was uninstalled), so
        // match the smallest persisted member set that still contains every
        // current member. Each pool entry is consumed at most once.
        for item in items where item.isFolder && legacyCandidates.contains(item.id) {
            guard folderNames[item.id] == nil else { continue }
            let current = Set(item.apps.map(\.bundleIdentifier))
            let best = legacyPool
                .filter { !$0.value.isEmpty }
                .map { (key: $0.key, value: $0.value, members: Set($0.key.split(separator: ",").map(String.init))) }
                .filter { $0.members.isSuperset(of: current) }
                .min { ($0.members.count, $0.key) < ($1.members.count, $1.key) }
            if let best {
                folderNames[item.id] = best.value
                legacyPool.removeValue(forKey: best.key)
            }
        }
    }

    /// Close the active folder and clear selection without removing any app.
    func closeFolderAndClearSelection() {
        activeFolderId = nil
        selectedGridIndex = nil
    }

    /// Dissolve a folder: take every app out and lay them back in the main
    /// grid, keeping their order. The first app lands on the folder's
    /// original position.
    func dissolveFolder(folderId: UUID) {
        guard let folderIndex = gridItems.firstIndex(where: { $0.id == folderId }) else { return }
        let apps = gridItems[folderIndex].apps
        guard !apps.isEmpty else { return }

        var grid = gridItems
        grid.remove(at: folderIndex)

        var insertAt = folderIndex
        for app in apps {
            grid.insert(GridItem(apps: [app]), at: min(insertAt, grid.count))
            insertAt += 1
        }

        gridItems = grid
        folderNames.removeValue(forKey: folderId)
        if activeFolderId == folderId {
            activeFolderId = nil
            selectedGridIndex = nil
        }
        saveOrder()
        saveFolderNames()
    }

    // MARK: - Selection

    func select(at index: Int) {
        guard filteredGridItems.indices.contains(index) else { return }
        selectedGridIndex = index
    }

    var selectedIndex: Int? { selectedGridIndex }

    func openSelected() {
        guard let index = selectedIndex, filteredGridItems.indices.contains(index) else { return }
        let item = filteredGridItems[index]
        if item.isFolder {
            openFolder(item.id)
        } else if let app = item.primaryApp {
            AppLauncher.open(app.url)
            WindowAnimator.shared.closeCurrentWindow()
        }
    }

    // MARK: - Move selection

    enum GridDirection { case up, down, left, right }

    func moveSelection(in direction: GridDirection, columnsPerRow: Int) {
        let count = filteredGridItems.count
        guard count > 0 else { return }

        guard let current = selectedGridIndex else {
            select(at: 0)
            return
        }

        let row = min(current / columnsPerRow, (count - 1) / columnsPerRow)
        let col = current % columnsPerRow
        let totalRows = (count + columnsPerRow - 1) / columnsPerRow

        var newRow = row
        var newCol = col

        switch direction {
        case .up:
            guard row > 0 else { return }
            newRow -= 1
        case .down:
            guard row < totalRows - 1 else { return }
            newRow += 1
            newCol = min(newCol, columnsPerRow - 1)
        case .left:
            if col == 0 {
                guard row > 0 else { return }
                newRow -= 1
                newCol = columnsPerRow - 1
            } else {
                newCol -= 1
            }
        case .right:
            if col == min(columnsPerRow, count - row * columnsPerRow) - 1 {
                guard row < totalRows - 1 else { return }
                newRow += 1
                newCol = 0
            } else {
                newCol += 1
            }
        }

        let newPos = min(newRow * columnsPerRow + newCol, count - 1)
        select(at: newPos)
    }

    // MARK: - Folder panel navigation

    /// Move the selected app within the open folder panel, mirroring
    /// `moveSelection` for the grid but over `currentFolderApps`.
    func moveFolderSelection(in direction: GridDirection, columnsPerRow: Int) {
        let apps = currentFolderApps
        guard apps.count > 0 else { return }

        guard let current = selectedFolderAppIndex else {
            selectedFolderAppIndex = 0
            return
        }

        let row = min(current / columnsPerRow, (apps.count - 1) / columnsPerRow)
        let col = current % columnsPerRow
        let totalRows = (apps.count + columnsPerRow - 1) / columnsPerRow

        var newRow = row
        var newCol = col

        switch direction {
        case .up:
            guard row > 0 else { return }
            newRow -= 1
        case .down:
            guard row < totalRows - 1 else { return }
            newRow += 1
            newCol = min(newCol, columnsPerRow - 1)
        case .left:
            if col == 0 {
                guard row > 0 else { return }
                newRow -= 1
                newCol = columnsPerRow - 1
            } else {
                newCol -= 1
            }
        case .right:
            if col == min(columnsPerRow, apps.count - row * columnsPerRow) - 1 {
                guard row < totalRows - 1 else { return }
                newRow += 1
                newCol = 0
            } else {
                newCol += 1
            }
        }

        let newPos = min(newRow * columnsPerRow + newCol, apps.count - 1)
        selectedFolderAppIndex = newPos
    }

    /// Open the selected app from the panel, or close the panel when no app
    /// is selected (mirrors the grid's Return behaviour).
    func openFolderSelection() {
        guard let index = selectedFolderAppIndex,
              currentFolderApps.indices.contains(index) else {
            closeFolder()
            return
        }

        let app = currentFolderApps[index]
        AppLauncher.open(app.url)
        closeFolder()
        WindowAnimator.shared.closeCurrentWindow()
    }

    // MARK: - Persistence

    /// Persist the full grid layout: a standalone app is its bundle
    /// identifier, a folder is a dict with the folder's stable id and an
    /// array of its members' identifiers, keeping the original position of
    /// every cell.
    private func saveOrder() {
        let layout: [Any] = gridItems.map { item -> Any in
            if item.apps.count >= 2 {
                return ["id": item.id.uuidString, "members": item.apps.map(\.bundleIdentifier)]
            }
            return item.primaryApp?.bundleIdentifier ?? ""
        }
        UserDefaults.standard.set(layout, forKey: Self.layoutKey)
    }

    /// The member bundle identifiers of a persisted layout entry, whether it
    /// is a legacy plain array or the current id + members dict.
    private static func folderMembers(from entry: Any) -> [String]? {
        if let members = entry as? [String] { return members }
        if let dict = entry as? [String: Any], let members = dict["members"] as? [String] {
            return members
        }
        return nil
    }

    /// The stable id of a persisted layout entry, or nil for legacy entries
    /// that predate id storage.
    private static func folderId(from entry: Any) -> UUID? {
        guard let dict = entry as? [String: Any], let raw = dict["id"] as? String else { return nil }
        return UUID(uuidString: raw)
    }

    /// Build the stored layout from a legacy `installedAppsOrder` +
    /// `installedAppFolders` pair. Folder members are kept at the grid
    /// position of their primary cell.
    private static func legacyLayout(savedOrder: [String], savedFolders: [[String]]) -> [Any] {
        var groupOfMember: [String: [String]] = [:]
        for group in savedFolders where group.count >= 2 {
            for memberID in group {
                groupOfMember[memberID] = group
            }
        }

        var layout: [Any] = []
        var emittedSignatures: Set<String> = []

        for entry in savedOrder {
            guard let group = groupOfMember[entry] else {
                layout.append(entry)
                continue
            }

            let signature = group.sorted().joined(separator: ",")
            if emittedSignatures.contains(signature) { continue }
            emittedSignatures.insert(signature)
            layout.append(group)
        }

        for group in savedFolders where group.count >= 2 {
            let signature = group.sorted().joined(separator: ",")
            if emittedSignatures.contains(signature) { continue }
            emittedSignatures.insert(signature)
            layout.append(group)
        }

        return layout
    }

    /// The raw persisted layout, migrating legacy storage on first read.
    private static func loadLayout() -> [Any] {
        let legacyOrder = UserDefaults.standard.object(forKey: Self.orderKey) as? [String]
        let legacyFolders = UserDefaults.standard.object(forKey: Self.foldersKey) as? [[String]]

        if let stored = UserDefaults.standard.object(forKey: Self.layoutKey) as? [Any], !stored.isEmpty {
            return stored
        }

        let migrated = legacyLayout(savedOrder: legacyOrder ?? [], savedFolders: legacyFolders ?? [])
        if legacyOrder != nil || legacyFolders != nil {
            UserDefaults.standard.set(migrated, forKey: Self.layoutKey)
        }
        return migrated
    }

    private static let orderKey = "installedAppsOrder"
    private static let foldersKey = "installedAppFolders"
    private static let layoutKey = "installedAppsLayout"
    /// Folder names keyed by the folder's stable UUID (current format).
    private static let folderNamesKey = "installedAppFolderNamesById"
    /// Legacy folder names keyed by sorted member bundle IDs; only read to
    /// migrate names onto the UUID-keyed format.
    private static let legacyFolderNamesKey = "installedAppFolderNames"

    static func apply(savedIdentifiers: [String], to apps: [InstalledApp]) -> [InstalledApp] {
        var ordered: [InstalledApp] = []
        var remaining = apps

        for identifier in savedIdentifiers {
            if let match = remaining.first(where: { $0.bundleIdentifier == identifier }) {
                ordered.append(match)
                remaining.removeAll { $0.bundleIdentifier == identifier }
            }
        }

        ordered += remaining.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return ordered
    }

    /// Set while the catalog posted an update that could not be applied
    /// because a drag was in flight.
    private var pendingCatalogRefresh = false
    private var catalogObserver: NSObjectProtocol?

    init(apps: [InstalledApp] = []) {
        self.gridItems = apps.map { GridItem(apps: [$0]) }
        restoreSortOptions()

        // The catalog runs in the background and rebuilds the installed-apps
        // list on its own; refresh the grid whenever a new snapshot lands,
        // even while this window is the only consumer.
        catalogObserver = NotificationCenter.default.addObserver(
            forName: .installedAppsCatalogDidUpdate,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refreshFromCatalog()
            }
        }

        // The settings panel writes the default sort option directly to
        // UserDefaults; pick up its changes while the store is alive.
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: UserDefaults.standard,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let raw = UserDefaults.standard.string(forKey: Self.defaultSortOptionKey)
                if let raw, let option = SortOption(rawValue: raw), option != self.defaultSortOption {
                    self.defaultSortOption = option
                }
            }
        }
    }

    private var defaultsObserver: NSObjectProtocol?

    deinit {
        if let catalogObserver {
            NotificationCenter.default.removeObserver(catalogObserver)
        }
        if let defaultsObserver {
            NotificationCenter.default.removeObserver(defaultsObserver)
        }
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        let apps = await InstalledAppsCatalog.shared.snapshot()
        let legacyFolderIds = rebuildGridItems(from: apps)
        restoreFolderNames(gridItems, legacyCandidates: legacyFolderIds)
        saveFolderNames()
    }

    /// Rebuilds the grid from a catalog snapshot. The saved layout order,
    /// custom folder names and the currently open folder are preserved;
    /// apps that appeared since the last build land at the end of the grid,
    /// and apps that disappeared are dropped.
    ///
    /// Returns the ids of folders whose layout entry carried no stable id
    /// (legacy format): they receive fresh UUIDs and are candidates for the
    /// one-time name migration in `restoreFolderNames`.
    @discardableResult
    private func rebuildGridItems(from apps: [InstalledApp]) -> Set<UUID> {
        let layout = Self.loadLayout()

        let layoutIDs: [String] = layout.flatMap { entry in
            if let bundleID = entry as? String { return [bundleID] }
            if let members = Self.folderMembers(from: entry) { return members }
            return []
        }

        let ordered = Self.apply(savedIdentifiers: layoutIDs, to: apps)
        // The first occurrence wins if the catalog ever reports the same
        // bundle identifier twice; this must never trap the UI.
        var lookup: [String: InstalledApp] = [:]
        for app in ordered where lookup[app.bundleIdentifier] == nil {
            lookup[app.bundleIdentifier] = app
        }

        var items: [GridItem] = []
        var placedAppIds: Set<UUID> = []
        var legacyFolderIds: Set<UUID> = []
        var didUpgradeLayout = false

        for entry in layout {
            if let bundleID = entry as? String,
               let app = lookup[bundleID],
               !placedAppIds.contains(app.id) {
                items.append(GridItem(apps: [app]))
                placedAppIds.insert(app.id)
            } else if let members = Self.folderMembers(from: entry), members.count >= 2 {
                let folderApps = members.compactMap { lookup[$0] }
                // A folder whose members have been reduced below two cannot
                // exist anymore; a member that is merely missing right now
                // (e.g. an app mid-update) keeps the folder alive with the
                // remaining members and its stable id, so its name survives.
                guard !folderApps.contains(where: { placedAppIds.contains($0.id) }),
                      folderApps.count >= 2 else { continue }

                let folderId: UUID
                if let storedId = Self.folderId(from: entry) {
                    folderId = storedId
                } else {
                    folderId = UUID()
                    legacyFolderIds.insert(folderId)
                    didUpgradeLayout = true
                }
                items.append(GridItem(id: folderId, apps: folderApps))
                placedAppIds.formUnion(folderApps.map(\.id))
            }
        }

        // Append apps installed while the panel was closed; they keep their
        // alphabetical order and then land at the end of the grid.
        var hasNewApps = false
        for app in ordered where !placedAppIds.contains(app.id) {
            items.append(GridItem(apps: [app]))
            hasNewApps = true
        }

        gridItems = items

        // Folder ids survive the rebuild, so the open folder stays open.
        if let activeFolderId, !items.contains(where: { $0.id == activeFolderId }) {
            self.activeFolderId = nil
        }
        selectedGridIndex = nil
        selectedFolderAppIndex = nil

        if didUpgradeLayout || hasNewApps {
            saveOrder()
        }

        return legacyFolderIds
    }

    // MARK: - Catalog updates

    /// A catalog snapshot arrived: rebuild the grid unless a drag is in
    /// flight. Updates arriving mid-drag stay pending and are applied once
    /// the drag ends.
    private func refreshFromCatalog() async {
        if isDragActive {
            pendingCatalogRefresh = true
            return
        }

        let apps = await InstalledAppsCatalog.shared.snapshot()

        if isDragActive {
            pendingCatalogRefresh = true
            return
        }

        let newSignatures = Self.appSignatures(apps)
        guard newSignatures != Self.appSignatures(gridItems.flatMap(\.apps)) else { return }

        rebuildGridItems(from: apps)
    }

    /// Applies a pending catalog update once the drag ends.
    private func flushPendingCatalogRefresh() {
        guard pendingCatalogRefresh, !isDragActive else { return }
        pendingCatalogRefresh = false
        Task { await refreshFromCatalog() }
    }

    private var isDragActive: Bool {
        draggedSourceIndex != nil || panelDraggedAppId != nil
    }

    private static func appSignatures(_ apps: [InstalledApp]) -> Set<String> {
        Set(apps.map { "\($0.bundleIdentifier)|\($0.url.path)" })
    }
}
import Foundation

/// Proxy holding the dragged app's data. While the drag is active the app
/// moves between lists (folder panel <-> main grid), which would normally
/// remove the cell that hosts the drag gesture. The proxy keeps a property
/// with the live data, refreshed from the store, so the representation of the
/// tile is never interrupted by those data changes.
final class AppDragProxy {
    let appID: UUID

    /// Live data of the dragged app.
    var app: InstalledApp

    /// True once the drag has moved the app out of the folder panel and into
    /// the main grid.
    var movedToMain = false

    init(app: InstalledApp) {
        self.appID = app.id
        self.app = app
    }

    /// Keep the property pointing at the live data.
    func refresh(live: InstalledApp?) {
        if let live { app = live }
    }
}
import Foundation

extension Notification.Name {
    /// Posted on every mouse release (inside or outside the app). ContentView
    /// uses it as a safety net to clear stuck drag state when the SwiftUI
    /// drag gesture is cancelled without firing `onEnded`.
    static let appPanelSystemMouseUp = Notification.Name("appPanelSystemMouseUp")

    /// Posted whenever the main window becomes key: on first launch and on
    /// reopening from the Dock. ContentView uses it to move keyboard focus to
    /// the search field so typing a filter works immediately.
    static let appPanelWindowDidBecomeKey = Notification.Name("appPanelWindowDidBecomeKey")

    /// Posted on the main queue whenever the catalog's list of installed
    /// apps changes (apps added, removed, or renamed). Carries no payload:
    /// subscribers read the current list from `InstalledAppsCatalog.shared`.
    static let installedAppsCatalogDidUpdate = Notification.Name("installedAppsCatalogDidUpdate")
}
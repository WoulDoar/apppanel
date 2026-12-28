import Foundation

struct GridItem: Identifiable {
    let id: UUID
    var apps: [InstalledApp]
    var isTemporaryFolder: Bool = false

    var isFolder: Bool { apps.count > 1 || isTemporaryFolder }
    var primaryApp: InstalledApp? { apps.first }

    /// Pass the original id when replacing a cell's contents in place (e.g.
    /// the drag ghost): `ForEach` identifies cells by id, and a new id would
    /// destroy the view — including any active drag gesture it hosts.
    init(id: UUID = UUID(), apps: [InstalledApp], isTemporaryFolder: Bool = false) {
        self.id = id
        self.apps = apps
        self.isTemporaryFolder = isTemporaryFolder
    }
}
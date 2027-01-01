import SwiftUI
import AppKit

// Mock data helpers for SwiftUI previews across the app's views.

enum PreviewHelpers {
    static func app(_ name: String) -> InstalledApp {
        InstalledApp(name: name, originalName: name, icon: NSWorkspace.shared.icon(forFile: "/Applications"), url: URL(fileURLWithPath: "/Applications/\(name).app"), bundleIdentifier: "com.apple.\(name.lowercased())", addedDate: Date())
    }

    static func apps(_ names: [String]) -> [InstalledApp] {
        names.map(app)
    }

    static func folder(apps: [InstalledApp]) -> GridItem {
        GridItem(apps: apps)
    }
}
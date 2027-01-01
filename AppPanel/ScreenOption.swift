import Foundation

/// Where the main window should open, as configured in the settings panel.
enum ScreenOption: String, CaseIterable, Identifiable {
    case current
    case main
    case active

    var id: String { rawValue }

    var title: String {
        switch self {
        case .current: return String(localized: "Current")
        case .main: return String(localized: "Main")
        case .active: return String(localized: "Active")
        }
    }

    var hint: String {
        switch self {
        case .current: return String(localized: "Open on the screen where you launched the app — for example, clicked its icon in the Dock.")
        case .main: return String(localized: "Always open on the main monitor — the one with the menu bar.")
        case .active: return String(localized: "Open on the monitor with the active window — where you are working now, regardless of where you launched from.")
        }
    }
}
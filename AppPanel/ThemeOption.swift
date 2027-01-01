import SwiftUI

/// The app color theme, selected in the settings panel ("Вид" tab).
enum ThemeOption: String, CaseIterable, Identifiable {
    case auto
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return String(localized: "Auto")
        case .light: return String(localized: "Light")
        case .dark: return String(localized: "Dark")
        }
    }

    var hint: String {
        switch self {
        case .auto: return String(localized: "Follow the system theme — switch automatically with macOS.")
        case .light: return String(localized: "Always use the light appearance.")
        case .dark: return String(localized: "Always use the dark appearance.")
        }
    }

    /// Color scheme applied to the SwiftUI hierarchy; `nil` follows the system.
    var colorScheme: ColorScheme? {
        switch self {
        case .auto: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
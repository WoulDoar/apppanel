import SwiftUI

/// The app color theme, selected in the settings panel ("Вид" tab).
enum ThemeOption: String, CaseIterable, Identifiable {
    case auto
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Авто"
        case .light: return "Светлая"
        case .dark: return "Темная"
        }
    }

    var hint: String {
        switch self {
        case .auto: return "Следовать системной теме — автоматически переключаться вместе с macOS."
        case .light: return "Всегда использовать светлое оформление."
        case .dark: return "Всегда использовать тёмное оформление."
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
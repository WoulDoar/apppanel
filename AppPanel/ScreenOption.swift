import Foundation

/// Where the main window should open, as configured in the settings panel.
enum ScreenOption: String, CaseIterable, Identifiable {
    case current
    case main
    case active

    var id: String { rawValue }

    var title: String {
        switch self {
        case .current: return "Текущий"
        case .main: return "Основной"
        case .active: return "Активный"
        }
    }

    var hint: String {
        switch self {
        case .current: return "Открывать на экране, где вы запустили приложение — например, щёлкнули по его иконке в Dock."
        case .main: return "Всегда открывать на основном мониторе — том, что с панелью меню."
        case .active: return "Открывать на мониторе с активным окном — там, где вы сейчас работаете, независимо от места запуска."
        }
    }
}
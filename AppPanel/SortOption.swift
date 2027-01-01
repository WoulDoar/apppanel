import Foundation

/// Automatic sort mode for a list (the main grid or a folder).
/// `notSet` means the list keeps its manual order, unless a default is
/// configured in the settings panel.
enum SortOption: String, CaseIterable, Identifiable {
    case notSet
    case name
    case dateAdded

    var id: String { rawValue }

    var title: String {
        switch self {
        case .notSet: return "Не задано"
        case .name: return "По имени"
        case .dateAdded: return "По дате добавления"
        }
    }

    var hint: String {
        switch self {
        case .notSet: return "Ручной порядок: элементы остаются там, куда вы их поместили."
        case .name: return "Сортировать элементы по имени."
        case .dateAdded: return "Сортировать элементы по дате добавления на компьютер."
        }
    }
}
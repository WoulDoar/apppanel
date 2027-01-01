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
        case .notSet: return String(localized: "Not set")
        case .name: return String(localized: "By name")
        case .dateAdded: return String(localized: "By date added")
        }
    }

    var hint: String {
        switch self {
        case .notSet: return String(localized: "Manual order: items stay where you put them.")
        case .name: return String(localized: "Sort items by name.")
        case .dateAdded: return String(localized: "Sort items by the date they were added to the computer.")
        }
    }
}
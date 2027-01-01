import SwiftUI

/// Settings card, rendered as an in-app overlay (modal) when the settings
/// button is pressed. Settings are grouped into vertical tabs.
struct SettingsPanel: View {
    /// Vertical tabs grouping the settings.
    enum Tab: String, CaseIterable, Identifiable {
        case view
        case launch

        var id: String { rawValue }

        var title: String {
            switch self {
            case .view: return String(localized: "View")
            case .launch: return String(localized: "Launch")
            }
        }
    }

    @State private var selectedTab: Tab = .view

    /// Tile scale multiplier: 1 = base size (small), 4 = maximum (huge).
    @AppStorage("gridTileScale") private var tileScale: Double = 1
    /// Screen the main window opens on (see `ScreenOption`).
    @AppStorage("mainWindowScreen") private var screenOption: String = ScreenOption.current.rawValue
    /// App color theme (see `ThemeOption`).
    @AppStorage("appTheme") private var themeOption: String = ThemeOption.auto.rawValue
    /// Default automatic sort for lists without their own setting.
    @AppStorage("defaultSortOption") private var defaultSortOption: String = SortOption.notSet.rawValue

    private let tileScaleAnchorSnapThreshold = 0.15
    private let panelWidth: CGFloat = 420
    /// Fixed panel height sized to the "Вид" tab so switching tabs
    /// never resizes the window.
    private let panelHeight: CGFloat = 470

    var onClose: () -> Void = {}

    private func magnetizedScale(_ value: Double) -> Double {
        for anchor in [1.0, 2.0, 3.0, 4.0] where abs(value - anchor) < tileScaleAnchorSnapThreshold {
            return anchor
        }
        return value
    }

    private var headerTitle: String {
        switch selectedTab {
        case .launch: return String(localized: "Launch")
        case .view: return String(localized: "View")
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            // Vertical tab bar
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Tab.allCases) { tab in
                    Button {
                        selectedTab = tab
                    } label: {
                        // The label text stays content-sized: a Text stretched
                        // with maxWidth:.infinity makes macOS treat the whole
                        // row as a text view and show the I-beam cursor.
                        HStack(spacing: 0) {
                            Text(tab.title)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(selectedTab == tab ? .primary : Color.secondary.opacity(0.8))
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(selectedTab == tab ? Color.white.opacity(0.12) : Color.clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 14)
            .padding(.leading, 10)
            .padding(.trailing, 6)
            .frame(width: 100, alignment: .leading)

            // Content of the selected tab
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 6) {
                    Text(headerTitle)
                        .font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Button {
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(6)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }

                tabContent
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: panelWidth, height: panelHeight, alignment: .topLeading)
        // Separator drawn as an overlay so it follows the panel's content
        // height instead of stretching the panel to the proposed height.
        .overlay(alignment: .topLeading) {
            Rectangle()
                .fill(Color.white.opacity(0.14))
                .frame(width: 1)
                .padding(.leading, 99)
                .padding(.vertical, 12)
        }
        .background(
            RoundedRectangle(cornerRadius: 18)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 18)
                        .strokeBorder(.white.opacity(0.22), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        )
    }

    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .launch:
            launchSection
        case .view:
            viewSection
        }
    }

    private var viewSection: some View {
        VStack(alignment: .leading, spacing: 28) {
            themeSection
            tileScaleSection
            sortSection
        }
        .padding(.top, 6)
    }

    private var themeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Theme")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 14) {
                Spacer()
                ForEach(ThemeOption.allCases) { option in
                    Button {
                        themeOption = option.rawValue
                    } label: {
                        VStack(spacing: 7) {
                            ThemeIcon(option: option)
                                .overlay(
                                    RoundedRectangle(cornerRadius: ThemeIcon.cornerRadius, style: .continuous)
                                        .strokeBorder(
                                            themeOption == option.rawValue ? Color.white.opacity(0.7) : Color.clear,
                                            lineWidth: 2
                                        )
                                        .padding(-4)
                                )
                            Text(option.title)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(themeOption == option.rawValue ? .primary : Color.secondary.opacity(0.8))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(option.hint)
                }
                Spacer()
            }
        }
    }

    private var launchSection: some View {
        VStack(alignment: .leading, spacing: 28) {
            screenSection
        }
        .padding(.top, 6)
    }

    private var screenSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Screen")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)

            ForEach(ScreenOption.allCases) { option in
                Button {
                    screenOption = option.rawValue
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: screenOption == option.rawValue ? "largecircle.fill.circle" : "circle")
                            .font(.system(size: 14))
                            .foregroundStyle(screenOption == option.rawValue ? .primary : Color.secondary.opacity(0.8))
                        Text(option.title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(screenOption == option.rawValue ? .primary : Color.secondary.opacity(0.8))
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(option.hint)
            }
        }
    }

    private var sortSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Default sort")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)

            ForEach(SortOption.allCases) { option in
                Button {
                    defaultSortOption = option.rawValue
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: defaultSortOption == option.rawValue ? "largecircle.fill.circle" : "circle")
                            .font(.system(size: 14))
                            .foregroundStyle(defaultSortOption == option.rawValue ? .primary : Color.secondary.opacity(0.8))
                        Text(option.title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(defaultSortOption == option.rawValue ? .primary : Color.secondary.opacity(0.8))
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(option.hint)
            }
        }
    }

    private var tileScaleSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Tile size")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)

            Slider(value: $tileScale, in: 1...4) { editing in
                if !editing {
                    tileScale = magnetizedScale(tileScale)
                }
            }
            .tint(.white.opacity(0.6))
            .help("Changes the size of app tiles in the grid.")

            HStack(spacing: 0) {
                ForEach([1.0, 2.0, 3.0, 4.0], id: \.self) { anchor in
                    Button {
                        tileScale = anchor
                    } label: {
                        ThemeIcon(option: .light, size: 12 * anchor)
                            .opacity(abs(tileScale - anchor) < 0.05 ? 1 : 0.45)
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("×\(Int(anchor))")
                }
            }
            .padding(.top, 2)
        }
    }
}

#Preview {
    SettingsPanel()
        .padding(24)
        .background(Color.gray)
}
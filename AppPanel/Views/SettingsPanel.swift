import SwiftUI
import AppKit
import ImageIO

/// Settings window styled after macOS System Settings: sidebar with search,
/// account row and icon navigation; content pane with grouped card rows.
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

        var icon: String {
            switch self {
            case .view: return "square.grid.2x2"
            case .launch: return "power"
            }
        }

        var iconGradient: LinearGradient {
            switch self {
            case .view:
                LinearGradient(
                    colors: [Color(red: 0.25, green: 0.62, blue: 1), Color(red: 0, green: 0.45, blue: 0.95)],
                    startPoint: .top, endPoint: .bottom
                )
            case .launch:
                LinearGradient(
                    colors: [Color(red: 0.3, green: 0.85, blue: 0.5), Color(red: 0, green: 0.62, blue: 0.35)],
                    startPoint: .top, endPoint: .bottom
                )
            }
        }
    }

    @State private var selectedTab: Tab = .view
    @State private var searchText = ""

    /// Tile scale multiplier: 1 = base size (small), 4 = maximum (huge).
    @AppStorage("gridTileScale") private var tileScale: Double = 1
    /// Screen the main window opens on (see `ScreenOption`).
    @AppStorage("mainWindowScreen") private var screenOption: String = ScreenOption.current.rawValue
    /// App color theme (see `ThemeOption`).
    @AppStorage("appTheme") private var themeOption: String = ThemeOption.auto.rawValue
    /// Default automatic sort for lists without their own setting.
    @AppStorage("defaultSortOption") private var defaultSortOption: String = SortOption.notSet.rawValue

    private let tileScaleAnchorSnapThreshold = 0.15
    private let panelWidth: CGFloat = 660
    private let panelHeight: CGFloat = 500
    private let sidebarWidth: CGFloat = 210

    var onClose: () -> Void = {}

    private func magnetizedScale(_ value: Double) -> Double {
        for anchor in [1.0, 2.0, 3.0, 4.0] where abs(value - anchor) < tileScaleAnchorSnapThreshold {
            return anchor
        }
        return value
    }

    private var visibleTabs: [Tab] {
        Tab.allCases.filter { searchText.isEmpty || $0.title.localizedCaseInsensitiveContains(searchText) }
    }

    private struct SearchableOption {
        let tab: Tab
        let section: String
        let title: String
        let hint: String
        let isSelected: Bool
        let action: () -> Void
    }

    private var allOptions: [SearchableOption] {
        var items: [SearchableOption] = []
        let themeTitle = String(localized: "Theme")
        for option in ThemeOption.allCases {
            items.append(
                SearchableOption(
                    tab: .view, section: themeTitle, title: option.title, hint: option.hint,
                    isSelected: themeOption == option.rawValue
                ) {
                    themeOption = option.rawValue
                }
            )
        }
        let tileTitle = String(localized: "Tile size")
        items.append(
            SearchableOption(
                tab: .view, section: tileTitle, title: tileTitle,
                hint: String(localized: "Changes the size of app tiles in the grid."),
                isSelected: false
            ) {}
        )
        let sortTitle = String(localized: "Default sort")
        for option in SortOption.allCases {
            items.append(
                SearchableOption(
                    tab: .view, section: sortTitle, title: option.title, hint: option.hint,
                    isSelected: defaultSortOption == option.rawValue
                ) {
                    defaultSortOption = option.rawValue
                }
            )
        }
        let screenTitle = String(localized: "Screen")
        for option in ScreenOption.allCases {
            items.append(
                SearchableOption(
                    tab: .launch, section: screenTitle, title: option.title, hint: option.hint,
                    isSelected: screenOption == option.rawValue
                ) {
                    screenOption = option.rawValue
                }
            )
        }
        return items
    }

    private var searchGroups: [(section: String, items: [SearchableOption])] {
        let query = searchText.lowercased()
        var order: [String] = []
        var map: [String: [SearchableOption]] = [:]
        for item in allOptions
        where item.title.lowercased().contains(query) || item.section.lowercased().contains(query) {
            if map[item.section] == nil { order.append(item.section) }
            map[item.section, default: []].append(item)
        }
        return order.map { ($0, map[$0]!) }
    }

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                sidebar
                content
            }
            .frame(
                width: min(panelWidth, geo.size.width - 24),
                height: min(panelHeight, geo.size.height - 24),
                alignment: .topLeading
            )
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(.regularMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(.white.opacity(0.22), lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField(String(localized: "Search"), text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.07))
            )
            .padding(.horizontal, 12)
            .padding(.top, 12)

            HStack(spacing: 9) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .frame(width: 34, height: 34)
                    .clipShape(Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text("AppPanel")
                        .font(.system(size: 12, weight: .semibold))
                    Text(String(localized: "Settings"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.top, 14)
            .padding(.bottom, 12)

            VStack(spacing: 2) {
                ForEach(visibleTabs) { tab in
                    navRow(tab)
                }
                if visibleTabs.isEmpty {
                    Text(String(localized: "No results"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, 8)

            Spacer(minLength: 0)
        }
        .frame(width: sidebarWidth, alignment: .leading)
        .background(Color.primary.opacity(0.04))
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Color.primary.opacity(0.1))
                .frame(width: 1)
        }
    }

    private func navRow(_ tab: Tab) -> some View {
        let selected = selectedTab == tab
        return Button {
            selectedTab = tab
        } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(tab.iconGradient)
                    .frame(width: 24, height: 24)
                    .overlay {
                        Image(systemName: tab.icon)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white)
                    }
                Text(tab.title)
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? .white : .primary)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 5)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(selected ? Color.accentColor : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Content

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left")
                    Image(systemName: "chevron.right")
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary.opacity(0.6))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.primary.opacity(0.06)))

                Text(searchText.isEmpty ? selectedTab.title : String(localized: "Search"))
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
                .accessibilityLabel(String(localized: "Close"))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if searchText.isEmpty {
                        tabContent
                    } else {
                        searchResultsSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .launch:
            launchTab
        case .view:
            viewTab
        }
    }

    private var viewTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            themeSection
            tileScaleSection
            sortSection
        }
    }

    private var themeSection: some View {
        section(String(localized: "Theme")) {
            ForEach(Array(ThemeOption.allCases.enumerated()), id: \.element.id) { index, option in
                if index > 0 { cardDivider }
                optionRow(
                    selected: themeOption == option.rawValue,
                    title: option.title,
                    hint: option.hint,
                    icon: AnyView(ThemeIcon(option: option, size: 22))
                ) {
                    themeOption = option.rawValue
                }
            }
        }
    }

    private var tileScaleSection: some View {
        section(String(localized: "Tile size")) {
            Slider(value: $tileScale, in: 1...4) { editing in
                if !editing {
                    tileScale = magnetizedScale(tileScale)
                }
            }
            .tint(Color.accentColor)
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .help(String(localized: "Changes the size of app tiles in the grid."))

            cardDivider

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
            .padding(.vertical, 8)
        }
    }

    private var sortSection: some View {
        section(String(localized: "Default sort")) {
            ForEach(Array(SortOption.allCases.enumerated()), id: \.element.id) { index, option in
                if index > 0 { cardDivider }
                optionRow(
                    selected: defaultSortOption == option.rawValue,
                    title: option.title,
                    hint: option.hint
                ) {
                    defaultSortOption = option.rawValue
                }
            }
        }
    }

    private var launchTab: some View {
        VStack(spacing: 18) {
            section(String(localized: "Screen")) {
                ForEach(Array(ScreenOption.allCases.enumerated()), id: \.element.id) { index, option in
                    if index > 0 { cardDivider }
                    VStack(alignment: .leading, spacing: 4) {
                        optionRow(
                            selected: screenOption == option.rawValue,
                            title: option.title,
                            hint: option.hint
                        ) {
                            screenOption = option.rawValue
                        }
                        
                        Text(option.hint)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.bottom, 8)
                    }
                }
            }
            
            screenPreview
        }
    }
    
    @ViewBuilder
    private var screenPreview: some View {
        if let gifName = screenGifName,
           let url = Bundle.main.url(forResource: gifName, withExtension: "gif") {
            AnimatedGifView(url: url)
                .id(gifName)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }
    
    private var screenGifName: String? {
        switch screenOption {
        case ScreenOption.current.rawValue: return "hint_current"
        case ScreenOption.main.rawValue: return "hint_main"
        case ScreenOption.active.rawValue: return "hint_active"
        default: return nil
        }
    }

    // MARK: - Search

    private var searchResultsSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            if searchGroups.isEmpty {
                Text(String(localized: "No results"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            } else {
                ForEach(searchGroups, id: \.section) { group in
                    section(group.section) {
                        ForEach(Array(group.items.enumerated()), id: \.offset) { index, item in
                            if index > 0 { cardDivider }
                            searchRow(item)
                        }
                    }
                }
            }
        }
    }

    private func searchRow(_ item: SearchableOption) -> some View {
        Button {
            selectedTab = item.tab
            item.action()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .semibold))
                    .opacity(item.isSelected ? 1 : 0)
                    .frame(width: 12)

                Text(item.title)
                    .font(.system(size: 12, weight: .medium))

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(item.hint)
    }

    // MARK: - Building blocks

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            VStack(spacing: 0) {
                content()
            }
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            )
        }
    }

    private var cardDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(height: 1)
            .padding(.leading, 12)
    }

    private func optionRow(
        selected: Bool,
        title: String,
        hint: String,
        icon: AnyView? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .semibold))
                    .opacity(selected ? 1 : 0)
                    .frame(width: 12)

                if let icon {
                    icon
                }

                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(selected ? .primary : .secondary)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(hint)
    }
}

struct AnimatedGifView: View {
    let url: URL
    @State private var currentFrame: NSImage?
    @State private var frames: [NSImage] = []
    @State private var frameDurations: [Double] = []
    @State private var timer: Timer?
    @State private var currentIndex = 0
    
    var body: some View {
        Group {
            if let image = currentFrame {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity)
            } else {
                ProgressView()
                    .frame(height: 200)
            }
        }
        .onAppear {
            loadFrames()
        }
        .onDisappear {
            timer?.invalidate()
        }
    }
    
    private func loadFrames() {
        guard let imageSource = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return
        }
        
        let imageCount = CGImageSourceGetCount(imageSource)
        guard imageCount > 1 else {
            if let image = NSImage(contentsOf: url) {
                currentFrame = image
            }
            return
        }
        
        var loadedFrames: [NSImage] = []
        var durations: [Double] = []
        
        for i in 0..<imageCount {
            guard let cgImage = CGImageSourceCreateImageAtIndex(imageSource, i, nil) else {
                continue
            }
            let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
            loadedFrames.append(nsImage)
            
            // Extract frame duration from GIF properties
            var duration = 0.1 // default 100ms
            if let properties = CGImageSourceCopyPropertiesAtIndex(imageSource, i, nil) as? [CFString: Any],
               let gifInfo = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any] {
                if let unclampedDelay = gifInfo[kCGImagePropertyGIFUnclampedDelayTime] as? Double {
                    duration = unclampedDelay
                } else if let delay = gifInfo[kCGImagePropertyGIFDelayTime] as? Double {
                    duration = delay
                }
            }
            durations.append(duration)
        }
        
        frames = loadedFrames
        frameDurations = durations
        currentFrame = loadedFrames.first
        
        scheduleNextFrame()
    }
    
    private func scheduleNextFrame() {
        guard !frames.isEmpty else { return }
        
        let delay = frameDurations[currentIndex]
        timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { _ in
            currentIndex = (currentIndex + 1) % frames.count
            currentFrame = frames[currentIndex]
            scheduleNextFrame()
        }
    }
}

#Preview {
    SettingsPanel()
        .padding(24)
        .background(Color.gray)
}
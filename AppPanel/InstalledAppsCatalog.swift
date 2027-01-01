import SwiftUI
import CoreServices

/// Keeps an up-to-date snapshot of the apps installed on this computer in
/// the background, independent of any window or view state.
///
/// The list is built eagerly when the service starts and rebuilt whenever
/// the set of installed apps changes: Spotlight metadata updates for
/// application bundles, plus filesystem events on the Applications folders.
/// Rebuilds are debounced; when the result differs from the previous
/// snapshot, a notification is posted so an open window can refresh.
actor InstalledAppsCatalog {
    static let shared = InstalledAppsCatalog()

    private(set) var apps: [InstalledApp] = []

    private var initialBuild: Task<Void, Never>?
    private var debounceTask: Task<Void, Never>?
    private var query: NSMetadataQuery?
    private var queryObserver: NSObjectProtocol?
    private var fileSources: [FileSource] = []

    private struct FileSource {
        let source: DispatchSourceFileSystemObject
        let descriptor: Int32
    }

    /// Application roots the panel is allowed to show apps from. Direct
    /// enumeration and the Spotlight location filter share this list.
    private static let allowedRoots: [String] = [
        "/Applications",
        NSHomeDirectory() + "/Applications",
        "/System/Applications",
        "/System/Library/CoreServices/Applications",
    ]

    private static let debounceDelay: TimeInterval = 1.5

    private static let watchedDirectories = [
        "/Applications",
        NSHomeDirectory() + "/Applications",
    ]

    // MARK: - Lifecycle

    /// Starts building the list and watching for changes. Later calls while
    /// the service is already running are ignored.
    func start() {
        guard initialBuild == nil, fileSources.isEmpty else { return }

        initialBuild = Task { await build() }
        startChangeWatching()
    }

    /// Stops watching and discards all listeners.
    func stop() {
        debounceTask?.cancel()
        debounceTask = nil

        if let queryObserver {
            NotificationCenter.default.removeObserver(queryObserver)
            self.queryObserver = nil
        }
        query?.stop()
        query = nil

        for entry in fileSources {
            entry.source.cancel()
            close(entry.descriptor)
        }
        fileSources.removeAll()
    }

    /// The current list of installed apps, waiting for the initial build to
    /// finish when one is still in flight. Calling this also makes sure the
    /// service has been started, so a consumer that reads the snapshot
    /// before anything else touches the catalog still gets a populated list.
    func snapshot() async -> [InstalledApp] {
        start()
        if let initialBuild {
            await initialBuild.value
        }
        return apps
    }

    // MARK: - Building

    private func build() async {
        apps = await scan()
    }

    /// Schedules a debounced rebuild. Bursty filesystem events (moving an
    /// app into /Applications touches several paths at once) collapse into
    /// a single scan.
    private func scheduleRebuild() {
        debounceTask?.cancel()
        debounceTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(Self.debounceDelay * 1_000_000_000))
            if Task.isCancelled { return }
            await rebuildAndPublish()
        }
    }

    private func rebuildAndPublish() async {
        let previous = apps
        apps = await scan()
        guard apps != previous else { return }

        let catalog = self
        DispatchQueue.main.async {
            NotificationCenter.default.post(
                name: .installedAppsCatalogDidUpdate,
                object: catalog
            )
        }
    }

    // MARK: - Change watching

    private func startChangeWatching() {
        // Spotlight notices app bundles appearing or disappearing anywhere
        // on the indexed volumes; the update notifications act as triggers
        // for a full rescan.
        Task { @MainActor in
            let query = NSMetadataQuery()
            query.predicate = NSPredicate(format: "kMDItemContentType == 'com.apple.application-bundle'")
            query.searchScopes = [NSMetadataQueryLocalComputerScope]
            query.enableUpdates()
            if query.start() {
                await self.adopt(query)
            }
        }

        // Directory events catch installs and removals immediately, even
        // before Spotlight finishes indexing them.
        for path in Self.watchedDirectories {
            watchDirectory(path)
        }
    }

    private func adopt(_ query: NSMetadataQuery) {
        let catalog = self
        queryObserver = NotificationCenter.default.addObserver(
            forName: .NSMetadataQueryDidUpdate,
            object: query,
            queue: nil
        ) { _ in
            Task { await catalog.scheduleRebuild() }
        }
        self.query = query
    }

    private func watchDirectory(_ path: String) {
        let descriptor = open(path, O_RDONLY)
        guard descriptor >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            // Directory-level events: NOTE_WRITE fires when the directory's
            // contents change (an app appears or disappears), NOTE_RENAME
            // covers moves, the rest cover attribute and lifecycle changes.
            eventMask: [.write, .delete, .rename, .attrib, .link, .revoke],
            queue: DispatchQueue.global(qos: .utility)
        )
        source.setEventHandler {
            Task { self.scheduleRebuild() }
        }
        source.resume()
        fileSources.append(FileSource(source: source, descriptor: descriptor))
    }

    // MARK: - Scan

    private func scan() async -> [InstalledApp] {
        let selfBundleIdentifier = Bundle.main.bundleIdentifier
        var seen = Set<String>()
        // Some bundles exist in more than one location (e.g. a system app
        // copied into /Applications); the same bundle identifier must not
        // appear twice, or consumers keying by it would see duplicates.
        var seenBundleIdentifiers = Set<String>()
        var result: [InstalledApp] = []

        // Spotlight's index lags behind the filesystem in both directions:
        // freshly installed bundles appear late and removed ones linger.
        // The allowed roots are therefore enumerated directly first, which
        // reflects the current disk state, and Spotlight only supplements
        // roots that could not be read directly.
        var urls: [URL] = []
        var directlyEnumeratedRoots: [String] = []

        for root in Self.allowedRoots {
            guard let entries = directAppURLs(in: root) else { continue }
            urls.append(contentsOf: entries)
            directlyEnumeratedRoots.append(root)
        }

        for spotlightURL in await spotlightAppURLs() {
            let path = spotlightURL.standardizedFileURL.path
            let coveredByDirectScan = directlyEnumeratedRoots.contains { path.hasPrefix($0 + "/") }
            if coveredByDirectScan { continue }
            urls.append(spotlightURL)
        }

        for url in urls {
            let path = url.standardizedFileURL.path
            if seen.contains(path) { continue }
            seen.insert(path)

            guard isAllowedLocation(url) else { continue }
            guard let bundle = Bundle(url: url), let bundleIdentifier = bundle.bundleIdentifier else { continue }
            if bundleIdentifier == selfBundleIdentifier { continue }
            if isHelperApp(at: url) { continue }
            // Keep the first occurrence: allowedRoots is ordered so a copy in
            // /Applications wins over the same bundle under /System.
            if seenBundleIdentifiers.contains(bundleIdentifier) { continue }
            seenBundleIdentifiers.insert(bundleIdentifier)

            let info = bundle.infoDictionary
            let localizedInfo = bundle.localizedInfoDictionary
            var name = (localizedInfo?["CFBundleDisplayName"] as? String)
                ?? (info?["CFBundleDisplayName"] as? String)
                ?? (localizedInfo?["CFBundleName"] as? String)
                ?? (info?["CFBundleName"] as? String)

            let baseName = (info?["CFBundleDisplayName"] as? String)
                ?? (info?["CFBundleName"] as? String)
            if name == nil || name == baseName {
                if let spotlightName = localizedAppName(at: url), spotlightName != baseName {
                    name = spotlightName
                }
            }

            let addedDate = (try? url.resourceValues(forKeys: [.addedToDirectoryDateKey, .creationDateKey]))
                .flatMap { $0.addedToDirectoryDate ?? $0.creationDate } ?? Date.distantPast

            result.append(InstalledApp(
                name: name ?? url.deletingPathExtension().lastPathComponent,
                originalName: baseName ?? url.deletingPathExtension().lastPathComponent,
                icon: NSWorkspace.shared.icon(forFile: url.path),
                url: url,
                bundleIdentifier: bundleIdentifier,
                addedDate: addedDate
            ))
        }

        return result
    }

    private func spotlightAppURLs() async -> [URL] {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                let query = NSMetadataQuery()
                query.predicate = NSPredicate(format: "kMDItemContentType == 'com.apple.application-bundle'")

                // The handler removes its own observer, but the token only
                // exists once addObserver returns. A small box lets the
                // sendable closure capture an immutable reference to it.
                final class ObserverBox: @unchecked Sendable {
                    var token: NSObjectProtocol?
                }
                let box = ObserverBox()

                box.token = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: query, queue: nil) { _ in
                    query.disableUpdates()
                    let items = (query.results as? [NSMetadataItem]) ?? []
                    let urls = items.compactMap { item -> URL? in
                        guard let path = item.value(forAttribute: "kMDItemPath") as? String else { return nil }
                        return URL(fileURLWithPath: path)
                    }
                    if let token = box.token { NotificationCenter.default.removeObserver(token) }
                    continuation.resume(returning: urls)
                    // The query was started on the main queue; stop it there
                    // too so it does not linger as a running observer.
                    DispatchQueue.main.async { query.stop() }
                }

                if !query.start() {
                    if let token = box.token { NotificationCenter.default.removeObserver(token) }
                    continuation.resume(returning: [])
                }
            }
        }
    }

    /// Enumerates one allowed root directly: `.app` bundles at the root
    /// level plus everything one level deeper (e.g.
    /// /System/Applications/Utilities), matching the depth rule
    /// `isAllowedLocation` enforces. Returns nil when the root cannot be
    /// read, so the caller can fall back to Spotlight results for it.
    private func directAppURLs(in root: String) -> [URL]? {
        let fileManager = FileManager.default
        guard let entries = try? fileManager.contentsOfDirectory(
            at: URL(fileURLWithPath: root),
            includingPropertiesForKeys: nil
        ) else { return nil }

        var urls: [URL] = entries.filter { $0.pathExtension == "app" }

        for entry in entries {
            // One level deeper, e.g. /System/Applications/Utilities.
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: entry.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else { continue }
            if let subEntries = try? fileManager.contentsOfDirectory(
                at: entry,
                includingPropertiesForKeys: nil
            ) {
                urls.append(contentsOf: subEntries.filter { $0.pathExtension == "app" })
            }
        }

        return urls
    }

    private func isHelperApp(at url: URL) -> Bool {
        url.path.contains(".app/")
    }

    private func isAllowedLocation(_ url: URL) -> Bool {
        let path = url.path

        for root in Self.allowedRoots where path.hasPrefix(root + "/") {
            let relative = String(path.dropFirst(root.count + 1))
            let components = relative.split(separator: "/", omittingEmptySubsequences: false)
            return components.count <= 2
        }
        return false
    }

    private func localizedAppName(at url: URL) -> String? {
        guard let item = MDItemCreateWithURL(nil, url as CFURL) else { return nil }
        let attrs = MDItemCopyAttributes(item, ["kMDItemDisplayName"] as CFArray) as? [String: Any]
        guard let name = attrs?["kMDItemDisplayName"] as? String else { return nil }
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}
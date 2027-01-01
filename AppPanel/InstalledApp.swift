import AppKit

struct InstalledApp: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let originalName: String
    let icon: NSImage
    let url: URL
    let bundleIdentifier: String
    /// Date the app bundle was added to the system, used by the
    /// "by date added" sort mode.
    let addedDate: Date

    /// Apps compare by identity, not icon: the icon is derived from the
    /// bundle at the same URL, so equal bundle identifier, name and path
    /// mean the entry is the same app.
    static func == (lhs: InstalledApp, rhs: InstalledApp) -> Bool {
        lhs.bundleIdentifier == rhs.bundleIdentifier
            && lhs.name == rhs.name
            && lhs.url == rhs.url
    }

    /// Shared cache so repeated calls hand out the identical NSImage
    /// instance. Without it, every view update (e.g. a hover state change)
    /// builds a fresh drawing-handler image, and `Image(nsImage:)` briefly
    /// renders the new object blank — the icon flickers before the tile's
    /// hover animation runs.
    private static let representationCache = NSCache<NSString, NSImage>()

    /// Icon from the bundle sized for display at `targetSize`: the smallest
    /// representation whose natural size covers the target, wrapped so tiles
    /// keep working with .resizable(). This renders a suitably large image
    /// from the bundle instead of stretching a small representation up to
    /// fit. Falls back to the largest representation, then to the icon.
    func iconRepresentation(for targetSize: CGFloat) -> NSImage {
        let cacheKey = "\(url.path)@\(targetSize)" as NSString
        if let cached = Self.representationCache.object(forKey: cacheKey) {
            return cached
        }

        let candidates = icon.representations.sorted { $0.size.width < $1.size.width }
        let chosen = candidates.first { $0.size.width >= targetSize } ?? candidates.last

        guard let representation = chosen else { return icon }

        let size = NSSize(width: representation.size.width, height: representation.size.height)
        let image = NSImage(size: size, flipped: false) { _ in
            representation.draw(in: NSRect(origin: .zero, size: size))
            return true
        }
        Self.representationCache.setObject(image, forKey: cacheKey)
        return image
    }
}
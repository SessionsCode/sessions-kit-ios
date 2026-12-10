import Foundation

/// What a business's home page looks like at a glance — its name and mark,
/// its cover photo (with the ThumbHash that paints at once) and the words
/// under it — so the page can draw a faithful skeleton before it loads:
/// the cover's band at its real height with the photo's blur in it, the
/// mark and name where they'll land, the lines and buttons at their size.
///
/// A list row that opens the business passes what it knows (Discover's
/// card has the mark and cover); every page that loads saves the whole of
/// it to ``BusinessPagePreviewStore``, so a later open of the same business
/// — from a link, Siri or a cold launch with nothing to pass — paints its
/// real header straight away.
public struct BusinessPagePreview: Codable, Hashable, Sendable {
    public struct Cover: Codable, Hashable, Sendable {
        /// Root-relative (uploaded) or absolute; resolve against the asset base.
        public var url: String
        public var thumbhash: String?

        public init(url: String, thumbhash: String?) {
            self.url = url
            self.thumbhash = thumbhash
        }
    }

    /// A call to action under the header, as it draws.
    public struct Cta: Codable, Hashable, Sendable {
        public var label: String
        public var primary: Bool

        public init(label: String, primary: Bool) {
            self.label = label
            self.primary = primary
        }
    }

    public var name: String
    /// Root-relative or absolute, as the API serves it.
    public var iconURL: URL?
    public var iconThumbHash: String?
    /// The cover's photo; nil for the brand's gradient cover.
    public var cover: Cover?
    /// The operator's headline, shown under the name. Nil when unknown.
    public var tagline: String?
    /// The secondary line (an operator's subheadline, else the place).
    public var subheadline: String?
    /// The header's calls to action, in order. Empty when unknown or none.
    public var ctas: [Cta]
    /// Whether the words are known (a saved page), or only the name, mark
    /// and cover (a list row): unknown lines draw as skeleton bars.
    public var knowsText: Bool

    public init(
        name: String,
        iconURL: URL?,
        iconThumbHash: String? = nil,
        cover: Cover? = nil,
        tagline: String? = nil,
        subheadline: String? = nil,
        ctas: [Cta] = [],
        knowsText: Bool = false
    ) {
        self.name = name
        self.iconURL = iconURL
        self.iconThumbHash = iconThumbHash
        self.cover = cover
        self.tagline = tagline
        self.subheadline = subheadline
        self.ctas = ctas
        self.knowsText = knowsText
    }
}

extension DiscoveryBusiness {
    /// What Discover's card knows of the business's page: its name, mark
    /// and the cover photo of its opening hero.
    var pagePreview: BusinessPagePreview {
        let hero = channels?.public?.homePageBlocks?
            .first { $0.kind.lowercased() == "hero" && $0.visible != false }?
            .hero
        let image = hero?.background?.kind?.lowercased() == "image" ? hero?.background?.image : nil
        return BusinessPagePreview(
            name: name,
            iconURL: brand?.icon?.url.flatMap(URL.init(string:)),
            iconThumbHash: brand?.icon?.thumbhash,
            cover: image?.url.map { .init(url: $0, thumbhash: image?.thumbhash) }
        )
    }
}

/// The last ``BusinessPagePreview`` seen for each business, kept on disk
/// (Caches) by handle, so it outlives the page's 24-hour response cache
/// and a relaunch. Reads are small and synchronous, for a first frame.
@MainActor
public enum BusinessPagePreviewStore {
    private static var memory: [String: BusinessPagePreview] = [:]
    /// Handles already looked for on disk and not found, so a page drawing
    /// its skeleton doesn't read the disk on every render.
    private static var missing: Set<String> = []

    private static let directory: URL? = FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appending(path: "BusinessPagePreviews", directoryHint: .isDirectory)

    private static func file(_ handle: String) -> URL? {
        let safe = handle.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        guard !safe.isEmpty else { return nil }
        return directory?.appending(path: "\(safe).json")
    }

    public static func load(handle: String) -> BusinessPagePreview? {
        let key = handle.lowercased()
        if let kept = memory[key] { return kept }
        guard !missing.contains(key) else { return nil }
        guard let file = file(handle),
              let data = try? Data(contentsOf: file),
              let preview = try? JSONDecoder().decode(BusinessPagePreview.self, from: data)
        else {
            missing.insert(key)
            return nil
        }
        memory[key] = preview
        return preview
    }

    public static func save(_ preview: BusinessPagePreview, handle: String) {
        let key = handle.lowercased()
        guard memory[key] != preview else { return }
        memory[key] = preview
        missing.remove(key)
        guard let directory, let file = file(handle),
              let data = try? JSONEncoder().encode(preview)
        else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}

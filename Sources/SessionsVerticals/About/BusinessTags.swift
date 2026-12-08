import Foundation

/// A business's highlight or amenity: the web's emoji and translated label
/// (its `Highlight` / `Amenity`).
public struct BusinessTag: Identifiable, Sendable, Hashable {
    /// The wire value (`locally-owned`, `parking.free`…).
    public let id: String
    public let emoji: String
    public let label: String

    public init(id: String, emoji: String, label: String) {
        self.id = id
        self.emoji = emoji
        self.label = label
    }
}

/// `Business.highlights` and `Business.amenities` as tags, in the business's
/// order. Known values only: one a newer server sends has no label yet.
public enum BusinessTags {
    public static func highlights(_ values: [String]) -> [BusinessTag] {
        tags(values, kind: "highlight", emoji: AboutTagEmoji.highlight)
    }

    public static func amenities(_ values: [String]) -> [BusinessTag] {
        tags(values, kind: "amenity", emoji: AboutTagEmoji.amenity)
    }

    private static func tags(_ values: [String], kind: String, emoji: [String: String]) -> [BusinessTag] {
        values.compactMap { value in
            guard let symbol = emoji[value] else { return nil }
            return BusinessTag(id: value, emoji: symbol, label: L10n.string(forKey: "\(kind).\(value)", table: .about))
        }
    }
}

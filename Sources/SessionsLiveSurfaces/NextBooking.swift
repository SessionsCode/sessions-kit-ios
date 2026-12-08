import Foundation
import Security

/// The buyer's next booking as the Lock Screen and Home Screen widgets draw
/// it, and as the check-in Live Activity starts from: everything is in hand
/// when the booking lands, so neither surface fetches anything.
public struct NextBooking: Codable, Hashable, Sendable {
    /// The session's id, so a later write for the same session replaces it
    /// and a cancel can end its Live Activity.
    public var sessionId: String
    /// "Sunrise Flow".
    public var title: String
    /// "Harbour Yoga Downtown".
    public var businessName: String
    /// "Studio A", the room or venue; nil when the session names none.
    public var placeName: String?
    /// The street address, for the check-in step's Directions.
    public var address: String?
    public var startAt: Date
    public var endAt: Date?
    /// "5", or "3, 4 and 9": the party's spots on the room's map, in order.
    public var spots: [String]
    /// How many places the booking holds (the buyer and their guests).
    public var places: Int
    /// "75CR-YCXB", read out at the desk.
    public var confirmationCode: String?
    /// The business's accent (`#RRGGBB`) and the ink that reads on it: the
    /// surfaces wear the business's colour, not the app's.
    public var accentHex: String?
    public var accentOnHex: String?
    /// When it was booked: the Live Activity's bar fills from here to the start.
    public var bookedAt: Date?

    public init(
        sessionId: String,
        title: String,
        businessName: String,
        placeName: String? = nil,
        address: String? = nil,
        startAt: Date,
        endAt: Date? = nil,
        spots: [String] = [],
        places: Int = 1,
        confirmationCode: String? = nil,
        accentHex: String? = nil,
        accentOnHex: String? = nil,
        bookedAt: Date? = nil
    ) {
        self.sessionId = sessionId
        self.title = title
        self.businessName = businessName
        self.placeName = placeName
        self.address = address
        self.startAt = startAt
        self.endAt = endAt
        self.spots = spots
        self.places = places
        self.confirmationCode = confirmationCode
        self.accentHex = accentHex
        self.accentOnHex = accentOnHex
        self.bookedAt = bookedAt
    }

    /// When the booking stops being "next": the end, or an hour after a start
    /// with no end.
    public var over: Date { endAt ?? startAt.addingTimeInterval(60 * 60) }

    /// "Spot 5", "Spots 3, 4 and 9"; nil with no map.
    public var spotsLabel: String? {
        guard !spots.isEmpty else { return nil }
        let list = spots.formatted(.list(type: .and))
        return spots.count == 1
            ? String(format: LiveSurfacesL10n.string("liveSurfaces.spot %@"), list)
            : String(format: LiveSurfacesL10n.string("liveSurfaces.spots %@"), list)
    }
}

/// Where the app leaves its next booking for its widgets: the Sessions apps'
/// shared keychain group (already on every app and extension's entitlements,
/// so no App Group has to be registered for each white-label build), under an
/// account named for the app, so Go's widget never reads Blueprint's booking.
/// Readable after the first unlock, so a Lock Screen widget draws while the
/// phone is locked.
public enum NextBookingStore {
    /// The Sessions apps' shared keychain group — `SessionsKeychainConfig`.
    static let accessGroup = "G8U72MPU96.website.sessions.shared"
    static let service = "website.sessions.next-booking"

    /// The app the booking belongs to: the app's own bundle id, or the host
    /// app's from inside its `.Widgets` extension.
    public static var appIdentifier: String {
        let id = Bundle.main.bundleIdentifier ?? "website.sessions"
        return id.hasSuffix(".Widgets") ? String(id.dropLast(".Widgets".count)) : id
    }

    private static func query(_ app: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: app,
            kSecAttrAccessGroup as String: accessGroup,
        ]
    }

    /// The upcoming bookings, soonest first, with any that are over dropped.
    public static func read(now: Date = .now, app: String = appIdentifier) -> [NextBooking] {
        var query = query(app)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let bookings = try? JSONDecoder().decode([NextBooking].self, from: data)
        else { return [] }
        return bookings.filter { $0.over > now }.sorted { $0.startAt < $1.startAt }
    }

    /// Replaces the stored bookings. An empty list removes the item.
    @discardableResult
    public static func write(_ bookings: [NextBooking], app: String = appIdentifier) -> Bool {
        let base = query(app)
        let kept = Array(bookings.filter { $0.over > .now }.sorted { $0.startAt < $1.startAt }.prefix(8))
        guard !kept.isEmpty else {
            let status = SecItemDelete(base as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        guard let data = try? JSONEncoder().encode(kept) else { return false }
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let update = SecItemUpdate(base as CFDictionary, attributes as CFDictionary)
        if update == errSecSuccess { return true }
        guard update == errSecItemNotFound else { return false }
        var add = base
        for (key, value) in attributes { add[key] = value }
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    /// Adds (or replaces, by session) one booking — the moment it lands.
    @discardableResult
    public static func upsert(_ booking: NextBooking) -> Bool {
        var bookings = read().filter { $0.sessionId != booking.sessionId }
        bookings.append(booking)
        return write(bookings)
    }

    /// Takes a cancelled booking off the widgets.
    @discardableResult
    public static func remove(sessionId: String) -> Bool {
        write(read().filter { $0.sessionId != sessionId })
    }
}

enum LiveSurfacesL10n {
    static func string(_ key: String.LocalizationValue) -> String {
        String(localized: key, table: "LiveSurfaces", bundle: .module)
    }
}

import SwiftUI

extension Color {
    /// `#RRGGBB` or `RRGGBB`; nil for anything else.
    init?(liveSurfacesHex hex: String?) {
        guard var raw = hex?.trimmingCharacters(in: .whitespaces) else { return nil }
        if raw.hasPrefix("#") { raw.removeFirst() }
        guard raw.count == 6, let value = UInt32(raw, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}

/// "HY" for "Harbour Yoga Downtown": the business's monogram, where its logo would go.
func liveSurfacesInitials(_ name: String) -> String {
    let words = name.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
    let letters = words.prefix(2).compactMap(\.first).map { String($0).uppercased() }
    return letters.isEmpty ? "S" : letters.joined()
}

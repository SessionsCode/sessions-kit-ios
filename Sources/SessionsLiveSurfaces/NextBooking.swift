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
    /// `harbour-yoga`: with the session's id, what opens its page again
    /// from the Lock Screen (``NextBookingLink``).
    public var businessHandle: String?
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
    /// The spots are seats in a seated show ("Seat C12"), not a class's
    /// spots on the floor ("Spot 6").
    public var seats: Bool?
    /// A ticketed show or event: its places read as tickets ("3 tickets"),
    /// not people.
    public var ticketed: Bool?
    /// "75CR-YCXB", read out at the desk.
    public var confirmationCode: String?
    /// The business's accent (`#RRGGBB`) and the ink that reads on it: the
    /// surfaces wear the business's colour, not the app's.
    public var accentHex: String?
    public var accentOnHex: String?
    /// When it was booked: the Live Activity's bar fills from here to the start.
    public var bookedAt: Date?
    /// The business's brand gradient, which fills the Live Activity's card.
    public var gradient: LiveSurfaceGradient?
    /// The business's icon, downsampled to a small PNG (``LiveSurfaceIcon``):
    /// a widget can't load a remote image, so the app fetches it once.
    public var iconData: Data?

    public init(
        sessionId: String,
        title: String,
        businessName: String,
        businessHandle: String? = nil,
        placeName: String? = nil,
        address: String? = nil,
        startAt: Date,
        endAt: Date? = nil,
        spots: [String] = [],
        places: Int = 1,
        seats: Bool? = nil,
        ticketed: Bool? = nil,
        confirmationCode: String? = nil,
        accentHex: String? = nil,
        accentOnHex: String? = nil,
        bookedAt: Date? = nil,
        gradient: LiveSurfaceGradient? = nil,
        iconData: Data? = nil
    ) {
        self.sessionId = sessionId
        self.title = title
        self.businessName = businessName
        self.businessHandle = businessHandle
        self.placeName = placeName
        self.address = address
        self.startAt = startAt
        self.endAt = endAt
        self.spots = spots
        self.places = places
        self.seats = seats
        self.ticketed = ticketed
        self.confirmationCode = confirmationCode
        self.accentHex = accentHex
        self.accentOnHex = accentOnHex
        self.bookedAt = bookedAt
        self.gradient = gradient
        self.iconData = iconData
    }

    /// What a later write for the same session doesn't know yet — the
    /// spots, code, colours and icon a schedule row or the code's own
    /// arrival leaves out — kept from the booking already stored.
    func filled(from earlier: NextBooking) -> NextBooking {
        var booking = self
        if booking.spots.isEmpty { booking.spots = earlier.spots }
        if booking.confirmationCode == nil { booking.confirmationCode = earlier.confirmationCode }
        if booking.address == nil { booking.address = earlier.address }
        if booking.accentHex == nil { booking.accentHex = earlier.accentHex; booking.accentOnHex = earlier.accentOnHex }
        if booking.gradient == nil { booking.gradient = earlier.gradient }
        if booking.iconData == nil { booking.iconData = earlier.iconData }
        if booking.bookedAt == nil { booking.bookedAt = earlier.bookedAt }
        if booking.businessName.isEmpty { booking.businessName = earlier.businessName }
        if booking.businessHandle == nil { booking.businessHandle = earlier.businessHandle }
        if booking.placeName == nil { booking.placeName = earlier.placeName }
        if booking.seats == nil { booking.seats = earlier.seats }
        if booking.ticketed == nil { booking.ticketed = earlier.ticketed }
        booking.places = max(booking.places, earlier.places)
        return booking
    }

    /// When the booking stops being "next": the end, or an hour after a start
    /// with no end.
    public var over: Date { endAt ?? startAt.addingTimeInterval(60 * 60) }

    /// The session's page in the app, or that page with its check-in code
    /// up; nil without the business's handle to find it by.
    public func link(showsCheckIn: Bool) -> URL? {
        guard let businessHandle else { return nil }
        return NextBookingLink(sessionId: sessionId, businessHandle: businessHandle, title: title, showsCheckIn: showsCheckIn).url
    }

    /// "Spot 5", "Spots 3, 4 and 9", "Seats C12 and C13"; nil with no map.
    public var spotsLabel: String? {
        guard !spots.isEmpty else { return nil }
        let list = spots.formatted(.list(type: .and).locale(LiveSurfacesL10n.locale))
        let key: String.LocalizationValue = switch (seats == true, spots.count == 1) {
        case (true, true): "liveSurfaces.seat %@"
        case (true, false): "liveSurfaces.seats %@"
        case (false, true): "liveSurfaces.spot %@"
        case (false, false): "liveSurfaces.spots %@"
        }
        return String(format: LiveSurfacesL10n.string(key), list)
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
        let stored = read()
        var booking = booking
        if let earlier = stored.first(where: { $0.sessionId == booking.sessionId }) {
            booking = booking.filled(from: earlier)
        }
        var bookings = stored.filter { $0.sessionId != booking.sessionId }
        bookings.append(booking)
        return write(bookings)
    }

    /// The stored booking for one session — how the Live Activity finds the
    /// icon it can't carry in its own (4 KB) attributes.
    public static func booking(sessionId: String, now: Date = .now) -> NextBooking? {
        read(now: now).first { $0.sessionId == sessionId }
    }

    /// Takes a cancelled booking off the widgets.
    @discardableResult
    public static func remove(sessionId: String) -> Bool {
        write(read().filter { $0.sessionId != sessionId })
    }
}

enum LiveSurfacesL10n {
    /// The language the strings resolve in, with the person's region and
    /// clock: times and lists read in the same language as the words around
    /// them. The widget extension declares no languages of its own, so
    /// `Locale.current` there is English even on a French phone.
    static var locale: Locale {
        guard let language = Bundle.module.preferredLocalizations.first else { return .current }
        var components = Locale.Components(locale: .current)
        components.languageComponents = Locale.Language.Components(identifier: language)
        return Locale(components: components)
    }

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

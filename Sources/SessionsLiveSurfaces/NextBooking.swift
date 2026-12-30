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

/// The app's own business, for a white-label app (Blueprint), which is one
/// business throughout: what its widgets wear when nothing is booked, and
/// what a booking read off the schedule — with no colours or icon of its
/// own — wears too. Sessions Go, which spans businesses, keeps none.
public struct LiveSurfaceBrand: Codable, Hashable, Sendable {
    /// "TREMBLE Ottawa".
    public var name: String
    public var handle: String?
    public var accentHex: String?
    public var accentOnHex: String?
    public var gradient: LiveSurfaceGradient?
    /// The business's icon as ``LiveSurfaceIcon`` shrinks it.
    public var iconData: Data?

    public init(name: String, handle: String? = nil, accentHex: String? = nil, accentOnHex: String? = nil, gradient: LiveSurfaceGradient? = nil, iconData: Data? = nil) {
        self.name = name
        self.handle = handle
        self.accentHex = accentHex
        self.accentOnHex = accentOnHex
        self.gradient = gradient
        self.iconData = iconData
    }
}

extension LiveSurfaceBrand {
    /// Sessions's own, as Sessions Go's icon wears it: Go's widget with
    /// nothing booked.
    static let sessions = LiveSurfaceBrand(
        name: "Sessions",
        accentHex: "#5747EC",
        accentOnHex: "#FFFFFF",
        gradient: LiveSurfaceGradient(stops: [.init(hex: "#9B8CFF", offset: 0), .init(hex: "#5747EC", offset: 0.55), .init(hex: "#2A1C9E", offset: 1)], angle: 135, inkHex: "#FFFFFF")
    )
}

extension NextBooking {
    /// A booking with no colours or icon of its own (read off the schedule)
    /// in its business's, from another booking of the same business.
    func styled(like others: [NextBooking]) -> NextBooking {
        guard accentHex == nil, gradient == nil,
              let source = others.first(where: { isSameBusiness(as: $0) && ($0.accentHex != nil || $0.gradient != nil) })
        else { return self }
        var booking = self
        booking.accentHex = source.accentHex
        booking.accentOnHex = source.accentOnHex
        booking.gradient = source.gradient
        if booking.iconData == nil { booking.iconData = source.iconData }
        return booking
    }

    /// The same business: by handle where both have one, else by name.
    func isSameBusiness(as other: NextBooking) -> Bool {
        if let handle = businessHandle, let otherHandle = other.businessHandle { return handle == otherHandle }
        return businessName == other.businessName
    }

    /// The booking in the app's business's colours and icon where it
    /// carries none of its own: a schedule row knows neither.
    func branded(by brand: LiveSurfaceBrand?) -> NextBooking {
        guard let brand else { return self }
        var booking = self
        if booking.accentHex == nil, booking.gradient == nil {
            booking.accentHex = brand.accentHex
            booking.accentOnHex = brand.accentOnHex
            booking.gradient = brand.gradient
        }
        if booking.iconData == nil { booking.iconData = brand.iconData }
        if booking.businessHandle == nil { booking.businessHandle = brand.handle }
        if booking.businessName.isEmpty { booking.businessName = brand.name }
        return booking
    }
}

/// Where the app leaves its next booking for its widgets: the Sessions apps'
/// shared keychain group (already on every app and extension's entitlements,
/// so no App Group has to be registered for each white-label build), under an
/// account named for the app, so Go's widget never reads Blueprint's booking.
/// Readable after the first unlock, so a Lock Screen widget draws while the
/// phone is locked.
public enum NextBookingStore {
    /// The Sessions apps' shared keychain group — `SessionsKeychainConfig`,
    /// which this module can't import: `.dev` in a Debug build, as the
    /// entitlements' `$(SESSIONS_DEBUG_GROUP_SUFFIX)` is.
    #if DEBUG
    static let accessGroup = "G8U72MPU96.website.sessions.shared.dev"
    #else
    static let accessGroup = "G8U72MPU96.website.sessions.shared"
    #endif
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

    /// The upcoming bookings, soonest first, with any that are over dropped,
    /// each in the app's business's brand where it carries none of its own.
    public static func read(now: Date = .now, app: String = appIdentifier) -> [NextBooking] {
        guard let data = data(account: app),
              let bookings = try? JSONDecoder().decode([NextBooking].self, from: data)
        else { return [] }
        let brand = brand(app: app)
        return bookings.filter { $0.over > now }.sorted { $0.startAt < $1.startAt }.map { $0.branded(by: brand) }
    }

    /// Replaces the stored bookings. An empty list removes the item.
    @discardableResult
    public static func write(_ bookings: [NextBooking], app: String = appIdentifier) -> Bool {
        let kept = Array(bookings.filter { $0.over > .now }.sorted { $0.startAt < $1.startAt }.prefix(8))
        guard !kept.isEmpty else { return store(nil, account: app) }
        guard let data = try? JSONEncoder().encode(kept) else { return false }
        return store(data, account: app)
    }

    /// The app's own business (``LiveSurfaceBrand``), kept beside its
    /// bookings; nil in Sessions Go.
    public static func brand(app: String = appIdentifier) -> LiveSurfaceBrand? {
        data(account: app + ".brand").flatMap { try? JSONDecoder().decode(LiveSurfaceBrand.self, from: $0) }
    }

    /// Keeps the app's business; nil removes it. False when nothing changed.
    @discardableResult
    public static func writeBrand(_ brand: LiveSurfaceBrand?, app: String = appIdentifier) -> Bool {
        guard brand != self.brand(app: app) else { return false }
        return store(brand.flatMap { try? JSONEncoder().encode($0) }, account: app + ".brand")
    }

    private static func data(account: String) -> Data? {
        var query = query(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }

    /// Writes one item, or removes it for nil.
    private static func store(_ data: Data?, account: String) -> Bool {
        let base = query(account)
        guard let data else {
            let status = SecItemDelete(base as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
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
    /// The design system's `Locale.strings(of:)`, repeated because the
    /// extension doesn't link it. The region rides along: "fr" alone writes
    /// France's dates on a Canadian phone.
    static var locale: Locale { locale(language: Bundle.module.preferredLocalizations.first, region: .current) }

    /// `language` ("fr") with `region`'s other settings (its region, its
    /// 12- or 24-hour clock); `region` itself when there is no language.
    /// A test holds it to `Locale.strings(language:region:)`.
    static func locale(language: String?, region: Locale) -> Locale {
        guard let language else { return region }
        var components = Locale.Components(locale: region)
        var languageComponents = Locale.Language.Components(identifier: language)
        languageComponents.region = region.region
        components.languageComponents = languageComponents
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

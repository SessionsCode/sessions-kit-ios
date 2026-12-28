import Foundation
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

// MARK: - Showtimes block

public struct ShowtimeSummary: Identifiable, Sendable, Hashable {
    public let id: ID
    public let startAt: Date
    public let endAt: Date?
    public let spotsRemaining: Int?
    /// The server's `SessionAvailability` read (`fewLeft`, `lastSpot`, …);
    /// nil from a selection that predates it.
    public let availability: String?
    public let soldOut: Bool
    /// False for a free or RSVP showtime: its action says "Book", not
    /// "Get tickets".
    public let sellsTickets: Bool
    /// `sessions.accessibility` options this performance carries.
    public let accessibility: [String]

    init(data: ProductionData.Showtime) {
        id = data.id
        startAt = data.startAt.date
        endAt = data.endAt?.date
        spotsRemaining = data.spotsRemaining
        availability = data.availability
        soldOut = data.soldOut
        sellsTickets = data.sellsTickets ?? true
        accessibility = PerformanceFacts(data.metadata).accessibility
    }

    /// The web row's trailing label (`showtimeAvailabilityNote`): "Sold
    /// out"; while the server says a few are left, "N seats left" once few
    /// enough are left to count (``RemainingCount``) and "Few left" before
    /// that; nothing while there is plenty.
    public var availabilityLabel: String? {
        switch Self.note(soldOut: soldOut, spotsRemaining: spotsRemaining, availability: availability) {
        case .soldOut: L10n.string("showtimes.soldOut")
        case let .seatsLeft(count):
            count == 1
                ? L10n.string("showtimes.seatLeft.one")
                : String(format: L10n.string("showtimes.seatsLeft %lld"), count)
        case .fewLeft: L10n.string("schedule.status.fewLeft")
        case nil: nil
        }
    }

    public enum AvailabilityNote: Equatable, Sendable {
        case soldOut
        case seatsLeft(Int)
        case fewLeft
    }

    /// The rule behind ``availabilityLabel``, apart from its copy. A
    /// showtime with no `availability` (an older selection) falls back to
    /// the count alone.
    public static func note(soldOut: Bool, spotsRemaining: Int?, availability: String?) -> AvailabilityNote? {
        if soldOut || availability == "soldOut" { return .soldOut }
        let countable = spotsRemaining.map { RemainingCount.isShown($0) } ?? false
        let scarce = availability.map { $0 == "fewLeft" || $0 == "lastSpot" } ?? countable
        guard scarce else { return nil }
        if countable, let spotsRemaining { return .seatsLeft(spotsRemaining) }
        return .fewLeft
    }
}

/// What a performing-arts heading calls its dated occurrences: a stage's are
/// performances, a screen's showtimes. Mirrors the web's
/// `resolvePerformanceListTerm` — `performance` only when at least
/// one production is live and none is a screening; nothing to go on keeps the
/// long-standing "Showtimes".
public enum PerformanceListTerm: Sendable, Equatable {
    case showtime
    case performance

    public static func resolve(_ activityTypes: [String?]) -> PerformanceListTerm {
        var live = false
        for case let type? in activityTypes {
            if type == "film" || type.hasPrefix("film.") { return .showtime }
            if type.hasPrefix("performance.") || type == "other.performance" { live = true }
        }
        return live ? .performance : .showtime
    }

    /// The heading over a list of them: the block's default title and a
    /// production's run.
    var heading: String {
        switch self {
        case .showtime: L10n.string("showtimes.title")
        case .performance: L10n.string("showtimes.performances")
        }
    }
}

public struct Production: Identifiable, Sendable, Hashable {
    public let id: ID
    public let name: String
    /// The activity type (`performance.theater`, `film.screening`, …).
    public let type: String?
    public let synopsis: String?
    /// The show's key art, else its production photo: the card's thumbnail.
    public private(set) var posterURL: URL?
    public let posterThumbHash: String?
    public let posterAspectRatio: Double?
    /// The production photo (`HomeBlockProduction.coverImage`); the same
    /// image as `posterURL` exactly when the show has no key art.
    public private(set) var coverURL: URL?
    public let coverThumbHash: String?
    public let runStartDate: String?
    public let runEndDate: String?
    public let venueName: String?
    /// Runtime, rating and a distinguishing presentation format.
    public let chips: [String]
    /// Who performs: the production's lineup or cast.
    public let lineup: Lineup?
    /// The `sessions.trailer` link, as a tile.
    public let trailer: VideoLink?
    public let showtimes: [ShowtimeSummary]
    /// The lowest and highest public ticket prices, in the business's
    /// currency's subunits; nil when there are none.
    public let minPriceCents: Int?
    public let maxPriceCents: Int?
    /// When every ticket type is sold in sets, how many the cheapest set
    /// holds — `minPriceCents` is then each person's price. Nil otherwise.
    public let minPriceSetSize: Int?
    /// Showtimes across the whole upcoming run, not only those in
    /// `showtimes`. Exactly one makes this a one-off event.
    public let upcomingShowtimeCount: Int
    /// The business's zone, which every showtime time is read in. The device's
    /// until the host says (``inBusiness(timeZone:currencyCode:)``).
    public private(set) var timeZone: TimeZone = .current
    /// The business's currency; nil hides the price line.
    public private(set) var currencyCode: String?
    /// The business putting it on: its mark rides over the page's band.
    /// Nil until the host says (``inBusiness(timeZone:currencyCode:business:)``).
    public private(set) var business: BookingRowCard.Business?

    init(data: ProductionData) {
        id = data.id
        name = data.name
        type = data.type
        synopsis = data.synopsis?.nilIfBlank
        posterURL = data.poster.flatMap { URL(string: $0.url) }
        posterThumbHash = data.poster?.thumbhash
        posterAspectRatio = data.poster?.aspectRatio
        coverURL = data.coverImage.flatMap { URL(string: $0.url) }
        coverThumbHash = data.coverImage?.thumbhash
        runStartDate = data.runStartDate
        runEndDate = data.runEndDate
        venueName = data.venueName
        let facts = PerformanceFacts(data.metadata)
        var chips: [String] = []
        if let runtime = facts.runtimeMinutes {
            chips.append(PerformanceFacts.runtime(runtime))
        }
        if let rating = facts.contentRating {
            chips.append(String(format: L10n.string("showtimes.rated %@"), rating))
        }
        if let format = facts.presentationFormat, format != "live" {
            chips.append(Self.formatLabel(format))
        }
        self.chips = chips
        lineup = data.lineup.flatMap { $0.sets.isEmpty ? nil : $0 }
        trailer = VideoLink.trailer(in: data.metadata.map { (name: $0.name, values: $0.values) })
        showtimes = data.showtimes.map(ShowtimeSummary.init(data:))
        minPriceCents = data.minPriceCents
        maxPriceCents = data.maxPriceCents
        minPriceSetSize = data.minPriceSetSize
        upcomingShowtimeCount = data.upcomingShowtimeCount ?? data.showtimes.count
    }

    /// This production read in its business's zone and currency.
    public func inBusiness(timeZone: TimeZone?, currencyCode: String?, business: BookingRowCard.Business? = nil) -> Production {
        var copy = self
        if let timeZone { copy.timeZone = timeZone }
        copy.currencyCode = currencyCode ?? self.currencyCode
        copy.business = business ?? self.business
        return copy
    }

    /// Uploaded posters come back host-relative (`/assets/images/…`); resolve
    /// them against the site's origin (the web's `absoluteAssetUrl`), or the
    /// image never loads.
    public func resolvingAssets(against origin: URL) -> Production {
        var copy = self
        if let poster = posterURL, poster.scheme == nil {
            copy.posterURL = URL(string: poster.relativeString, relativeTo: origin)?.absoluteURL
        }
        if let cover = coverURL, cover.scheme == nil {
            copy.coverURL = URL(string: cover.relativeString, relativeTo: origin)?.absoluteURL
        }
        if let business, let icon = business.iconURL, icon.scheme == nil {
            copy.business = BookingRowCard.Business(
                name: business.name,
                iconURL: URL(string: icon.relativeString, relativeTo: origin)?.absoluteURL,
                iconThumbHash: business.iconThumbHash
            )
        }
        return copy
    }

    /// The page's photo band: the show's key art whole in front of its
    /// production photo, blurred, or the photo alone when `posterURL` is
    /// only that photo — the web's `productionCoverArt`. A poster with no
    /// cover beside it is kept whole, as key art.
    public var bandArt: CoverBandArt? {
        let posterIsPhoto = posterURL != nil && posterURL == coverURL
        return CoverBandArt.resolve(
            keyArt: posterIsPhoto ? nil : posterURL.map { BookingRowCard.Cover(url: $0, thumbHash: posterThumbHash) },
            keyArtAspect: posterAspectRatio.map { CGFloat($0) },
            photo: coverURL.map { BookingRowCard.Cover(url: $0, thumbHash: coverThumbHash) }
        )
    }

    /// A single night: exactly one showtime in the whole upcoming run, and it
    /// is the one listed. It is drawn as an event — its date and time range
    /// and a direct ticket action — rather than a run with a picker.
    public var isOneOff: Bool {
        upcomingShowtimeCount == 1 && showtimes.count == 1
    }

    /// Where opening this production goes. One night's one screen is its
    /// session page (its tickets, in an app without one); a run's is the
    /// screen that picks a date.
    var openRoute: VerticalsRoute {
        if isOneOff, let showtime = nextShowtime {
            return .session(id: showtime.id, title: name)
        }
        return .production(self)
    }

    /// The showtime soonest to start.
    public var nextShowtime: ShowtimeSummary? {
        showtimes.min { $0.startAt < $1.startAt }
    }

    /// The showtime a featured event sells directly: a one-off's only night,
    /// or a `featuredSession` block's pinned one (`pinned`) whatever else the
    /// run holds. Nil when the run is the point ("See dates").
    public func directShowtime(pinned: Bool) -> ShowtimeSummary? {
        guard pinned || upcomingShowtimeCount <= 1 else { return nil }
        return nextShowtime
    }

    /// The first paragraph of a pitch (up to the first blank line), trimmed;
    /// nil when there is nothing to show.
    public static func firstParagraph(_ text: String?) -> String? {
        guard let text else { return nil }
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let first = lines.split(separator: /\n[ \t]*\n/, maxSplits: 1, omittingEmptySubsequences: true).first
        return first.map(String.init)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank
    }

    /// The date line of a one-off event, or of its next showtime.
    public var nextDateLine: String? {
        nextShowtime.map { EventDateLine.format(start: $0.startAt, end: $0.endAt, timeZone: timeZone) }
    }

    /// "From $38.87", or "$41.00" when every ticket costs the same, or
    /// "$37.00 each in a group of 5" when every ticket is sold in sets; nil
    /// without a price or a currency.
    public var priceLine: String? {
        guard let currencyCode, let min = minPriceCents else { return nil }
        let price = Money.format(min, currencyCode: currencyCode)
        if let size = minPriceSetSize, size > 1 {
            return String(format: L10n.string("showtimes.eachInGroup %@ %lld"), price, size)
        }
        if let max = maxPriceCents, max != min {
            return String(format: L10n.string("showtimes.from %@"), price)
        }
        return price
    }

    static func formatLabel(_ format: String) -> String {
        switch format {
        case "digital": L10n.string("showtimes.format.digital")
        case "film-35mm": "35mm"
        case "film-70mm": "70mm"
        case "3d": "3D"
        case "imax": "IMAX"
        default: format
        }
    }

    /// "March 4 – 22" / "From March 4" / "Through March 22".
    public var runDatesLine: String? {
        let start = runStartDate.flatMap(Self.runDate)
        let end = runEndDate.flatMap(Self.runDate)
        let style = SessionsDateFormat.style().month(.wide).day()
        switch (start, end) {
        case let (start?, end?):
            return String(format: L10n.string("showtimes.run %@ %@"), start.formatted(style), end.formatted(style))
        case let (start?, nil):
            return String(format: L10n.string("showtimes.runFrom %@"), start.formatted(style))
        case let (nil, end?):
            return String(format: L10n.string("showtimes.runUntil %@"), end.formatted(style))
        case (nil, nil):
            return nil
        }
    }

    /// A run date is a calendar day (`YYYY-MM-DD`), read in the viewer's zone
    /// so it never shifts a day.
    static func runDate(_ raw: String) -> Date? {
        let parts = raw.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}

extension Production: Decodable {
    /// Decodes a `HomeBlockProduction` selection — as a featured event block's
    /// `event` — with every field the showtimes block's
    /// `NativeShowtimesProduction` fragment selects.
    public init(from decoder: Decoder) throws {
        self.init(data: try ProductionData(from: decoder))
    }
}

/// When a one-off event happens, as one line: "Fri, Nov 6 · 10 PM – 7 AM".
/// The same rule as the web's featured event date line and Android's
/// `EventDateLine`.
public enum EventDateLine {
    /// The line for a session of a one-off: a production (`performance.…`)
    /// with this one night. Nil for a class, a night of a run, or a venue
    /// whose clock isn't known, which keep the long form.
    public static func forOneOff(
        activityType: String?,
        showtimeCount: Int?,
        start: Date,
        end: Date?,
        timeZoneIdentifier: String?
    ) -> String? {
        guard let activityType, activityType.hasPrefix("performance."),
              let showtimeCount, showtimeCount <= 1,
              let zone = timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) else { return nil }
        return format(start: start, end: end, timeZone: zone)
    }

    /// Times are read in `timeZone` (the business's), each end on its own: a
    /// 12-hour locale drops the minutes on the hour ("10 PM", "10:30 PM"),
    /// French reads "22 h" / "22 h 30", any other 24-hour locale "22:00".
    /// No end gives the start alone; an end a day or more later names both
    /// dates: "Fri, Nov 6, 10 PM – Sun, Nov 8, 2 AM".
    public static func format(start: Date, end: Date?, timeZone: TimeZone, locale: Locale = SessionsDateFormat.locale) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = locale
        // "Fri, Nov 6", "ven. 6 nov.", "vie, 6 nov".
        let dayStyle = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: timeZone)
            .weekday(.abbreviated)
            .month(.abbreviated)
            .day()
        let clock = Clock(locale: locale, calendar: calendar)
        let day = start.formatted(dayStyle)
        guard let end, end > start else { return "\(day) · \(clock.time(start))" }
        if end.timeIntervalSince(start) >= 24 * 60 * 60 {
            return "\(day), \(clock.time(start)) – \(end.formatted(dayStyle)), \(clock.time(end))"
        }
        return "\(day) · \(clock.time(start)) – \(clock.time(end))"
    }

    /// One time of day, by the locale's clock.
    private struct Clock {
        let locale: Locale
        let calendar: Calendar
        let twelveHour: Bool

        init(locale: Locale, calendar: Calendar) {
            self.locale = locale
            self.calendar = calendar
            // The locale's preferred hour symbol, quoted literals ("HH 'h'")
            // aside: "h"/"K" is a 12-hour clock.
            let template = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? "h a"
            let symbols = template.split(separator: "'", omittingEmptySubsequences: false)
                .enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element).joined()
            twelveHour = symbols.contains("h") || symbols.contains("K")
        }

        func time(_ date: Date) -> String {
            let onTheHour = calendar.component(.minute, from: date) == 0
            let pattern = if twelveHour {
                onTheHour ? "h a" : "h:mm a"
            } else if locale.language.languageCode == .french {
                onTheHour ? "H 'h'" : "H 'h' mm"
            } else {
                "H:mm"
            }
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = pattern
            return formatter.string(from: date)
        }
    }
}

public struct ShowtimesBlock: Identifiable, Sendable {
    public let id: ID
    public let title: String?
    public let nowPlaying: [Production]
    public let comingSoon: [Production]

    public var isEmpty: Bool { nowPlaying.isEmpty && comingSoon.isEmpty }

    /// The block's only production, when it lists exactly one: drawn as a
    /// featured event rather than a heading over a one-poster list.
    public var soleProduction: Production? {
        let all = nowPlaying + comingSoon
        return all.count == 1 ? all.first : nil
    }

    /// What the block lists, read off its productions: untitled, a theatre's
    /// block says "Performances", a cinema's "Showtimes".
    public var listTerm: PerformanceListTerm {
        .resolve((nowPlaying + comingSoon).map(\.type))
    }
}

@MainActor
@Observable
public final class ShowtimesSectionModel {
    public private(set) var status: LoadStatus<[ShowtimesBlock]> = .idle

    private let host: VerticalsHost
    private let handle: String

    public init(host: VerticalsHost, handle: String) {
        self.host = host
        self.handle = handle
        // Opens on the listings as they were last time; `load` refreshes them.
        if let cached = host.client.cached(BusinessShowtimesQuery(variables: .init(handle: handle))) {
            status = .loaded(Self.blocks(from: cached, origin: host.webOrigin))
        }
    }

    public var blocks: [ShowtimesBlock] {
        if case .loaded(let blocks) = status { return blocks }
        return []
    }

    public func load() async {
        if case .idle = status { status = .loading }
        do {
            let data = try await host.client.run(BusinessShowtimesQuery(variables: .init(handle: handle)))
            status = .loaded(Self.blocks(from: data, origin: host.webOrigin))
        } catch where error.isCancellation {
        } catch {
            // A failed refresh keeps the listings already on screen.
            if case .loaded = status { return }
            status = error.isCancellation ? .idle : .failed(error.userFacingMessage)
        }
    }

    static func blocks(from data: BusinessShowtimesQuery.Data, origin: URL) -> [ShowtimesBlock] {
        let localization = data.business?.localization
        let timeZone = localization.flatMap { TimeZone(identifier: $0.timezone) }
        let business = data.business?.name.map { name in
            BookingRowCard.Business(
                name: name,
                iconURL: data.business?.brand?.icon?.url.flatMap(URL.init(string:)),
                iconThumbHash: data.business?.brand?.icon?.thumbhash
            )
        }
        let production = { (data: ProductionData) in
            Production(data: data)
                .inBusiness(timeZone: timeZone, currencyCode: localization?.currency, business: business)
                .resolvingAssets(against: origin)
        }
        return (data.business?.channels.public?.homePageBlocks ?? []).compactMap { block -> ShowtimesBlock? in
            guard block.visible, let showtimes = block.showtimes else { return nil }
            let result = ShowtimesBlock(
                id: block.id,
                title: showtimes.title?.nilIfBlank,
                nowPlaying: showtimes.nowPlaying.map(production),
                comingSoon: showtimes.showComingSoon ? showtimes.comingSoon.map(production) : []
            )
            return result.isEmpty ? nil : result
        }
    }
}

import SwiftUI
import MapKit
import SessionsDesignSystem

/// One formatted hours line — "Mon–Fri" / "6:00 AM – 9:00 PM".
public struct WeeklyHoursLine: Hashable, Sendable {
    public let days: String
    public let hours: String
}

/// Port of the web `formatWeeklyHoursDays`: Monday-first, consecutive days with
/// identical hours collapse into one line, ranges within a day join with
/// commas. Closed days between the first and last open day are named with
/// `closedLabel` when one is given (the home location block) and omitted when
/// not (the home page's locations block); leading/trailing closed days never render.
public enum WeeklyHoursFormat {
    /// One `WeeklyHoursDay`: `day` is the wire value (`monday`…`sunday`),
    /// each range `"HH:mm"` 24-hour.
    public typealias Day = (day: String, ranges: [(open: String, close: String)])

    static let order = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]

    public static func lines(_ days: [Day], closedLabel: String?, locale: Locale = .current) -> [WeeklyHoursLine] {
        let perDay: [String?] = order.map { day in
            let ranges = days.filter { $0.day == day }.flatMap(\.ranges)
            guard !ranges.isEmpty else { return nil }
            return ranges.map { "\(time($0.open, locale)) – \(time($0.close, locale))" }.joined(separator: ", ")
        }
        guard let first = perDay.firstIndex(where: { $0 != nil }),
              let last = perDay.lastIndex(where: { $0 != nil }) else { return [] }
        var lines: [WeeklyHoursLine] = []
        var start = first
        func flush(_ from: Int, _ to: Int) {
            guard let hours = perDay[from] ?? closedLabel else { return }
            let label = from == to ? dayName(from, locale) : "\(dayName(from, locale))–\(dayName(to, locale))"
            lines.append(WeeklyHoursLine(days: label, hours: hours))
        }
        if first < last {
            for index in (first + 1)...last where perDay[index] != perDay[start] {
                flush(start, index - 1)
                start = index
            }
        }
        flush(start, last)
        return lines
    }

    /// Short weekday name for a Monday-first index.
    private static func dayName(_ index: Int, _ locale: Locale) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        // `shortWeekdaySymbols` is Sunday-first.
        return calendar.shortWeekdaySymbols[(index + 1) % 7]
    }

    /// `"HH:mm"` → the locale's short time ("6:00 AM" / "06 h 00").
    private static func time(_ value: String, _ locale: Locale) -> String {
        let parts = value.split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2 else { return value }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        guard let date = calendar.date(from: DateComponents(year: 2024, month: 1, day: 1, hour: parts[0] % 24, minute: parts[1])) else {
            return value
        }
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }
}

/// The public-page location card — the web's `PublicLocationCard` with its
/// `PublicLocationDetails`: a map when the location has coordinates, the name
/// and address, a supporting description, compact day/hours rows, and "Open in
/// Maps". Shared by the home page's location and locations blocks so the
/// two present a location the same way.
public struct PublicLocationCard: View {
    let name: String?
    let address: String?
    let coordinate: CLLocationCoordinate2D?
    let description: String?
    let hours: [WeeklyHoursLine]
    let showMap: Bool
    /// The location's colour dot before its name, where the business has
    /// several (the locations block), so it matches the hero and the schedule.
    let marker: PlaceMarker?
    /// The business's customer phone number: a call row under the hours.
    let phone: String?
    let onOpenURL: (@MainActor (URL) -> Void)?

    @Environment(\.brandTheme) private var brand
    @Environment(\.openURL) private var openURL

    public init(
        name: String?,
        address: String?,
        latitude: Double?,
        longitude: Double?,
        description: String?,
        hours: [WeeklyHoursLine],
        showMap: Bool = true,
        marker: PlaceMarker? = nil,
        phone: String? = nil,
        onOpenURL: (@MainActor (URL) -> Void)? = nil
    ) {
        self.phone = phone?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank
        self.name = name
        self.address = address?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank
        if let latitude, let longitude {
            coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        } else {
            coordinate = nil
        }
        self.description = description?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank
        self.hours = hours
        self.showMap = showMap
        self.marker = marker
        self.onOpenURL = onOpenURL
    }

    public var body: some View {
        SessionsCard(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                if showMap, let coordinate {
                    if let url = mapsURL {
                        // The map is a link into Maps too, doing what the
                        // "Open in Maps" button below does. The Map itself
                        // never takes touches (no pan or zoom on a preview
                        // this small); a clear layer over it takes the tap.
                        Button { open(url) } label: {
                            map(coordinate).overlay { Color.clear.contentShape(Rectangle()) }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L10n.string("location.openInMaps", table: .about))
                    } else {
                        map(coordinate)
                            .accessibilityHidden(true)
                    }
                }
                VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                    if name != nil || address != nil {
                        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                            if let name {
                                HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
                                    if let marker {
                                        // Centred on the name's x-height.
                                        PlaceDot(marker)
                                            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4.5 }
                                    }
                                    Text(name)
                                        .font(SessionsTypography.rowTitleStrong)
                                }
                            }
                            if let address {
                                Text(address)
                                    .font(SessionsTypography.rowSubtitle)
                                    .foregroundStyle(Color.sessionsSubduedText)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                    if let description {
                        Text(description)
                            .font(SessionsTypography.rowSubtitle)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                    // Info icons wear the brand's accent text colour, as the
                    // web's location card does.
                    if !hours.isEmpty {
                        HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
                            Image(systemName: "clock")
                                .foregroundStyle(brand.accentTextColor)
                                .accessibilityHidden(true)
                            hoursRows
                        }
                    }
                    if let phone, let url = URL(string: "tel:\(phone.filter { $0.isNumber || $0 == "+" })") {
                        Button {
                            if let onOpenURL { onOpenURL(url) } else { openURL(url) }
                        } label: {
                            HStack(spacing: SessionsSpacing.sm) {
                                Image(systemName: "phone")
                                    .foregroundStyle(brand.accentTextColor)
                                    .accessibilityHidden(true)
                                // Grouped for reading ("+1 613-555-0142");
                                // the tel: link keeps the raw digits.
                                Text(PhoneNumberDisplay.format(phone))
                                    .font(SessionsTypography.rowSubtitle)
                                    .foregroundStyle(Color.primary)
                            }
                            .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                    }
                    if let url = mapsURL {
                        Button {
                            open(url)
                        } label: {
                            Label(L10n.string("location.openInMaps", table: .about), systemImage: "map")
                        }
                        .buttonStyle(.sessions(.secondary, fullWidth: false))
                    }
                }
                .padding(SessionsSpacing.lg)
            }
        }
    }

    private func map(_ coordinate: CLLocationCoordinate2D) -> some View {
        Map(initialPosition: .region(MKCoordinateRegion(
            center: coordinate,
            latitudinalMeters: 1_200,
            longitudinalMeters: 1_200
        ))) {
            Marker(name ?? "", coordinate: coordinate)
                .tint(brand.accentTextColor)
        }
        .mapControlVisibility(.hidden)
        .allowsHitTesting(false)
        .frame(height: 180)
        .frame(maxWidth: .infinity)
        // The card clips its own content, but a Map draws in its own layer:
        // round its top corners so they never overhang the card's.
        .clipShape(UnevenRoundedRectangle(
            topLeadingRadius: brand.radii.card,
            topTrailingRadius: brand.radii.card
        ))
    }

    private func open(_ url: URL) {
        if let onOpenURL { onOpenURL(url) } else { openURL(url) }
    }

    /// Day and hours in one ink — medium-weight days, tabular figures so the
    /// times line up — capped so the hours sit near their days on a wide card.
    private var hoursRows: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
            ForEach(Array(hours.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .firstTextBaseline) {
                    Text(line.days)
                        .font(SessionsTypography.rowSubtitle.weight(.medium))
                    Spacer(minLength: SessionsSpacing.md)
                    Text(line.hours)
                        .font(SessionsTypography.rowSubtitle.monospacedDigit())
                        .multilineTextAlignment(.trailing)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: Self.hoursMaxWidth, alignment: .leading)
    }

    private static let hoursMaxWidth: CGFloat = 352

    /// Apple Maps, searched by address (with the coordinate when known) so the
    /// pin lands on the business rather than a geocoded guess.
    private var mapsURL: URL? {
        guard let query = address ?? name, address != nil || coordinate != nil else { return nil }
        var components = URLComponents(string: "https://maps.apple.com/")
        var items = [URLQueryItem(name: "q", value: query)]
        if let coordinate {
            items.append(URLQueryItem(name: "ll", value: "\(coordinate.latitude),\(coordinate.longitude)"))
        }
        components?.queryItems = items
        return components?.url
    }
}

/// A phone number as people read it. A North American number in E.164
/// ("+16135550142") groups as "+1 613-555-0142", as Android's
/// `PhoneNumberUtils.formatNumber` shows it; anything else is shown as stored.
public enum PhoneNumberDisplay {
    public static func format(_ number: String) -> String {
        let trimmed = number.trimmingCharacters(in: .whitespaces)
        let digits = trimmed.filter(\.isNumber)
        guard trimmed.hasPrefix("+1"), digits.count == 11,
              trimmed.dropFirst().allSatisfy({ $0.isNumber }) else { return number }
        let national = Array(digits.dropFirst())
        return "+1 \(String(national[0..<3]))-\(String(national[3..<6]))-\(String(national[6...]))"
    }
}

#if os(iOS)
import ActivityKit
import SwiftUI
import WidgetKit

// The widget extension's two surfaces, shared by Go and Blueprint: each app's
// extension is a `WidgetBundle` naming these two. Both wear the business's
// own accent — its monogram tile, the spot pill, the countdown — so a
// Harbour Yoga class reads as Harbour Yoga's on the Lock Screen, not the app's.

// MARK: - Pieces

/// The business's colours, with the app's own tint where it set none.
struct LiveSurfaceColors {
    let accent: Color
    let onAccent: Color
    /// The brand's gradient — the card's fill and the monogram's — or nil
    /// for a neutral theme, which keeps the system's own surface.
    let fill: LinearGradient?
    /// The text colour that reads across all of `fill`.
    let ink: Color
    /// The gradient's first colour: the card's edge as iOS fades it in.
    let edge: Color?

    init(accentHex: String?, accentOnHex: String?, gradient: LiveSurfaceGradient? = nil) {
        accent = Color(liveSurfacesHex: accentHex) ?? .accentColor
        onAccent = Color(liveSurfacesHex: accentOnHex) ?? .white
        fill = gradient.map(liveSurfacesLinearGradient)
        ink = gradient.flatMap { Color(liveSurfacesHex: $0.inkHex) } ?? .primary
        edge = gradient?.stops.first.flatMap { Color(liveSurfacesHex: $0.hex) }
        inkIsLight = gradient.map { liveSurfacesIsLight($0.inkHex) } ?? false
    }

    init(_ attributes: BookingActivityAttributes) {
        self.init(accentHex: attributes.accentHex, accentOnHex: attributes.accentOnHex, gradient: attributes.gradient)
    }

    var isFilled: Bool { fill != nil }
    /// The colour scheme whose text matches the ink: dark for white ink on
    /// a deep gradient, light for near-black ink on a pale one.
    var inkScheme: ColorScheme { inkIsLight ? .dark : .light }
    let inkIsLight: Bool
    /// Secondary text on the card.
    var subdued: Color { isFilled ? ink.opacity(0.78) : .secondary }
    /// What the countdown and the bar wear: the ink on a filled card, where
    /// the accent may be the gradient itself.
    var emphasis: Color { isFilled ? ink : accent }
    var monogramFill: AnyShapeStyle { fill.map { AnyShapeStyle($0) } ?? AnyShapeStyle(accent.gradient) }
    var monogramInk: Color { isFilled ? ink : onAccent }
}

/// Whether a "#RRGGBB" colour is light: its relative luminance is over half.
func liveSurfacesIsLight(_ hex: String) -> Bool {
    let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
    guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return true }
    let channels = [(value >> 16) & 0xFF, (value >> 8) & 0xFF, value & 0xFF].map { Double($0) / 255 }
    return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2] > 0.5
}

/// A brand gradient as CSS draws `linear-gradient(<angle>deg, …)` over a
/// square: 0deg points up, turning clockwise, the corners on the end stops.
func liveSurfacesLinearGradient(_ gradient: LiveSurfaceGradient) -> LinearGradient {
    var stops = gradient.stops.compactMap { stop in
        Color(liveSurfacesHex: stop.hex).map { Gradient.Stop(color: $0, location: stop.offset) }
    }
    if stops.count == 1 { stops.append(Gradient.Stop(color: stops[0].color, location: 1)) }
    let radians = gradient.angle * .pi / 180
    let dx = sin(radians)
    let dy = -cos(radians)
    let half = (abs(dx) + abs(dy)) / 2
    return LinearGradient(
        stops: stops,
        startPoint: UnitPoint(x: 0.5 - dx * half, y: 0.5 - dy * half),
        endPoint: UnitPoint(x: 0.5 + dx * half, y: 0.5 + dy * half)
    )
}

/// The business's icon, fetched by the app when the booking landed, or its
/// monogram on the brand's gradient where it has none (or it hasn't
/// arrived) — a widget can't load a remote image itself.
struct BusinessTile: View {
    let name: String
    let colors: LiveSurfaceColors
    var icon: Data?
    var size: CGFloat = 40
    /// On a card already filled with the gradient: a frosted tile in the
    /// ink, so the monogram doesn't melt into the same colours behind it.
    var onFill = false

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
    }

    var body: some View {
        Group {
            if let icon, let image = UIImage(data: icon) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(shape)
                    // Keeps a white icon's edge on a white card.
                    .overlay(shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
            } else {
                Text(liveSurfacesInitials(name))
                    .font(.system(size: size * 0.4, weight: .bold, design: .rounded))
                    .foregroundStyle(colors.monogramInk)
                    .minimumScaleFactor(0.5)
                    .frame(width: size, height: size)
                    .background(onFill ? AnyShapeStyle(colors.ink.opacity(0.18)) : colors.monogramFill, in: shape)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The QR button: the check-in code, opened in the app over the session's
/// page. A link, so it works from the locked Lock Screen.
struct CheckInButton: View {
    let url: URL
    let colors: LiveSurfaceColors
    var size: CGFloat = 36

    var body: some View {
        Link(destination: url) {
            Image(systemName: "qrcode")
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(colors.isFilled ? colors.ink : colors.onAccent)
                .frame(width: size, height: size)
                .background(colors.isFilled ? AnyShapeStyle(colors.ink.opacity(0.2)) : AnyShapeStyle(colors.accent), in: Circle())
        }
        .accessibilityLabel(LiveSurfacesL10n.string("liveSurfaces.checkInCode"))
    }
}

/// "Spots 5 and 6" as a filled pill in the business's accent: what the buyer
/// looks for at the door.
struct SpotPill: View {
    let label: String
    let colors: LiveSurfaceColors
    var systemImage = "mappin"
    var compact = false
    /// On the brand's gradient: a frosted pill in the ink, not the accent
    /// (which may be the gradient itself).
    var onFill = false

    var body: some View {
        Label(label, systemImage: systemImage)
            .labelStyle(SpotPillLabelStyle())
            .font((compact ? Font.caption : .subheadline).weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(onFill ? colors.ink : colors.onAccent)
            .padding(.horizontal, compact ? 8 : 10)
            .padding(.vertical, compact ? 3 : 5)
            .background(onFill ? AnyShapeStyle(colors.ink.opacity(0.2)) : AnyShapeStyle(colors.accent), in: Capsule())
    }
}

private struct SpotPillLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

/// "Today, 12:00 PM", "Tomorrow, 9:30 AM", "Fri, 6:00 PM".
func liveSurfacesWhen(_ date: Date, now: Date = .now) -> String {
    let calendar = Calendar.current
    let locale = LiveSurfacesL10n.locale
    let time = LiveSurfacesClock.time(date)
    if calendar.isDate(date, inSameDayAs: now) {
        return String(format: LiveSurfacesL10n.string("liveSurfaces.today %@"), time)
    }
    if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
        return String(format: LiveSurfacesL10n.string("liveSurfaces.tomorrow %@"), time)
    }
    return "\(date.formatted(.dateTime.weekday(.abbreviated).locale(locale))), \(time)"
}

/// "12:00 – 12:50 PM" ("12 h 00 – 12 h 50" in French), or the start alone.
func liveSurfacesRange(_ start: Date, _ end: Date?) -> String {
    LiveSurfacesClock.range(start: start, end: end)
}

/// "12:00 PM", "12 h 00" in the strings' language.
func liveSurfacesTime(_ date: Date) -> String {
    LiveSurfacesClock.time(date)
}

/// A session's clock as the app writes it — `SessionsDateFormat` in the
/// design system, which is too heavy for the widget extension to link, so
/// the rule is repeated here and a test holds the two to one output: French
/// writes "16 h 30" with an unpadded hour ("6 h 30", "6 h 30 – 7 h 20"), any
/// other language its own short time. Read in the strings' language with the
/// phone's region and clock, as `SessionsDateFormat.locale` is: a French app on
/// an English-region phone never says "4:30 PM" on the Lock Screen while the
/// app says "16 h 30", and an English app on a 24-hour phone says "16:30" in
/// both.
enum LiveSurfacesClock {
    /// The strings' language, with the phone's region and clock.
    static var locale: Locale { LiveSurfacesL10n.locale }

    static func time(_ date: Date, timeZone: TimeZone = .autoupdatingCurrent, locale: Locale = locale) -> String {
        if locale.language.languageCode == .french {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            let minute = parts.minute ?? 0
            return "\(parts.hour ?? 0)\u{00A0}h\u{00A0}\(minute < 10 ? "0" : "")\(minute)"
        }
        return date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone))
    }

    static func range(start: Date, end: Date?, timeZone: TimeZone = .autoupdatingCurrent, locale: Locale = locale) -> String {
        guard let end, end > start, end.timeIntervalSince(start) < 24 * 60 * 60 else {
            return time(start, timeZone: timeZone, locale: locale)
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        // Across midnight, each end's own time, never the dates an interval
        // style adds when the day changes.
        if locale.language.languageCode != .french, calendar.isDate(start, inSameDayAs: end) {
            return (start..<end).formatted(Date.IntervalFormatStyle(locale: locale, timeZone: timeZone).hour().minute())
        }
        return "\(time(start, timeZone: timeZone, locale: locale)) – \(time(end, timeZone: timeZone, locale: locale))"
    }
}

// MARK: - Next booking widget

public struct NextBookingEntry: TimelineEntry {
    public let date: Date
    public let booking: NextBooking?
    /// The upcoming bookings after it, soonest first: the large widget lists
    /// the first few.
    public let following: [NextBooking]
    /// A white-label app's business: what the widget wears with nothing
    /// booked. Nil in Sessions Go.
    public let brand: LiveSurfaceBrand?
    /// Sessions Go's widget: Sessions's own with nothing booked, and signed
    /// "Sessions" along the bottom under a business's booking.
    public let sessions: Bool

    public init(date: Date, booking: NextBooking?, following: [NextBooking] = [], brand: LiveSurfaceBrand? = nil, sessions: Bool = false) {
        self.date = date
        self.booking = booking
        self.following = following
        self.brand = brand
        self.sessions = sessions
    }
}

public struct NextBookingProvider: TimelineProvider {
    /// Sessions Go's: see ``NextBookingEntry/sessions``.
    let sessions: Bool

    public init(sessions: Bool = false) {
        self.sessions = sessions
    }

    public func placeholder(in context: Context) -> NextBookingEntry {
        NextBookingEntry(date: .now, booking: .sample, following: NextBooking.sampleFollowing, sessions: sessions)
    }

    public func getSnapshot(in context: Context, completion: @escaping (NextBookingEntry) -> Void) {
        let bookings = NextBookingStore.read()
        let brand = NextBookingStore.brand()
        if bookings.isEmpty, context.isPreview {
            // The gallery shows a booking in the app's own business's brand
            // where it has one, not the sample's red.
            let style = { (booking: NextBooking) in brand.map { booking.restyled(by: $0) } ?? booking }
            completion(NextBookingEntry(date: .now, booking: style(.sample), following: NextBooking.sampleFollowing.map(style), brand: brand, sessions: sessions))
        } else {
            completion(NextBookingEntry(date: .now, booking: bookings.first, following: Array(bookings.dropFirst()), brand: brand, sessions: sessions))
        }
    }

    public func getTimeline(in context: Context, completion: @escaping (Timeline<NextBookingEntry>) -> Void) {
        let now = Date.now
        let bookings = NextBookingStore.read(now: now)
        let brand = NextBookingStore.brand()
        // An entry now, then one as each booking ends, so the widget moves on
        // to the next without the app having to run.
        var entries = [NextBookingEntry(date: now, booking: bookings.first, following: Array(bookings.dropFirst()), brand: brand, sessions: sessions)]
        for (index, booking) in bookings.enumerated() {
            // The countdown takes over from the day and time once the class
            // is within the Live Activity's window, and turns to "Now" at
            // the start.
            let following = Array(bookings.dropFirst(index + 1))
            for date in [booking.startAt.addingTimeInterval(-BookingLiveActivity.window), booking.startAt] where date > (entries.last?.date ?? now) {
                entries.append(NextBookingEntry(date: date, booking: booking, following: following, brand: brand, sessions: sessions))
            }
            entries.append(NextBookingEntry(date: booking.over, booking: following.first, following: Array(following.dropFirst()), brand: brand, sessions: sessions))
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

/// The next booking on the Home Screen and the Lock Screen: what, when, where
/// and the party's spot.
public struct NextBookingWidget: Widget {
    private let sessions: Bool

    /// `sessions`: Sessions Go's widget, which spans businesses — Sessions's
    /// own with nothing booked, and signed "Sessions" under a booking. A
    /// white-label app's wears its own business throughout.
    public init(sessions: Bool) {
        self.sessions = sessions
    }

    /// A white-label app's.
    public init() {
        self.init(sessions: false)
    }

    public var body: some WidgetConfiguration {
        StaticConfiguration(kind: "website.sessions.next-booking", provider: NextBookingProvider(sessions: sessions)) { entry in
            NextBookingView(entry: entry)
        }
        .configurationDisplayName(LiveSurfacesL10n.string("liveSurfaces.widget.name"))
        .description(LiveSurfacesL10n.string("liveSurfaces.widget.description"))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

struct NextBookingView: View {
    let entry: NextBookingEntry
    /// The family to draw, for a render outside WidgetKit, which can't set it.
    var familyOverride: WidgetFamily? = nil
    @Environment(\.widgetFamily) private var environmentFamily
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorScheme) private var colorScheme

    /// For a render outside WidgetKit: the meters' fill.
    var meterFraction: Double? = nil

    private var family: WidgetFamily { familyOverride ?? environmentFamily }
    /// Inside the Live Activity's window: counting down rather than giving
    /// the day and time.
    private func isNear(_ booking: NextBooking) -> Bool {
        booking.startAt.timeIntervalSince(entry.date) <= BookingLiveActivity.window
    }
    private var holding: BookingHolding? { entry.booking.flatMap(BookingHolding.init) }

    /// The booking's business's colours; with nothing booked, the app's own
    /// business's in a white-label app, and Sessions's in Go.
    private var colors: LiveSurfaceColors {
        if let booking = entry.booking {
            LiveSurfaceColors(accentHex: booking.accentHex, accentOnHex: booking.accentOnHex, gradient: booking.gradient)
        } else {
            LiveSurfaceColors(accentHex: emptyBrand?.accentHex, accentOnHex: emptyBrand?.accentOnHex, gradient: emptyBrand?.gradient)
        }
    }

    /// What the widget wears with nothing booked.
    private var emptyBrand: LiveSurfaceBrand? {
        entry.brand ?? (entry.sessions ? .sessions : nil)
    }

    /// In Go, the bookings this size shows come from more than one business:
    /// each then gets its own business's card, on the system's surface. The
    /// medium shows the next two side by side, the large the next as a card
    /// and the ones after it as a list.
    private var mixed: Bool {
        guard entry.sessions, let booking = entry.booking else { return false }
        let shown: ArraySlice<NextBooking> = switch family {
        case .systemMedium: entry.following.prefix(1)
        case .systemLarge: entry.following.prefix(Self.mixedRows)
        default: []
        }
        return shown.contains { !$0.isSameBusiness(as: booking) }
    }

    var body: some View {
        card
            .containerBackground(for: .widget) { wash }
            // A tap opens the booking's session in the app.
            .widgetURL(entry.booking?.link(showsCheckIn: false))
    }

    /// The widget's contents, without the WidgetKit background: also each
    /// business's card inside a mixed widget.
    var card: some View {
        VStack(alignment: .leading, spacing: family == .systemSmall ? 6 : 8) {
            content
            if entry.sessions, entry.booking != nil, !family.isAccessory {
                SessionsSignature(ink: mixed || !colors.isFilled ? .secondary : colors.ink.opacity(0.6))
            }
        }
        // The ink the brand's gradient was checked against, in light mode
        // and dark alike; a mixed widget's surface is the system's own.
        .environment(\.colorScheme, colors.isFilled && !mixed ? colors.inkScheme : colorScheme)
    }

    /// The card's own fill: the brand's gradient with its sheen, or the
    /// system's surface for a neutral theme. On the Lock Screen, which draws
    /// its own, nothing.
    @ViewBuilder var wash: some View {
        if family.isAccessory {
            Color.clear
        } else if mixed {
            Color(.secondarySystemBackground)
        } else if colors.isFilled {
            BookingCardFill(colors: colors)
        } else {
            Color(.systemBackground)
        }
    }

    @ViewBuilder private var content: some View {
        if let booking = entry.booking {
            switch family {
            case .accessoryInline:
                // "Sunrise Flow · 12:00 PM"
                // "Full Body TREMBLE · 12:00", with the day when it isn't today.
                Label("\(booking.title) · \(Calendar.current.isDate(booking.startAt, inSameDayAs: entry.date) ? liveSurfacesTime(booking.startAt) : liveSurfacesWhen(booking.startAt, now: entry.date))", systemImage: booking.ticketed == true ? "ticket.fill" : "figure.run")
            case .accessoryCircular:
                circular(booking)
            case .accessoryRectangular:
                rectangular(booking)
            case .systemMedium:
                if mixed, let second = entry.following.first {
                    HStack(spacing: 8) {
                        businessCard(booking, .systemSmall)
                        businessCard(second, .systemSmall)
                    }
                } else {
                    medium(booking)
                }
            case .systemLarge:
                if mixed {
                    mixedLarge(booking)
                } else {
                    large(booking)
                }
            default:
                small(booking)
            }
        } else {
            empty
        }
    }

    /// What the party holds, as a stub says it — "PLACE" over "6" — and
    /// nothing else: the inline widget and the rectangle carry the time, so
    /// the circle doesn't repeat it. The business's initials for a class
    /// with no spots.
    private func circular(_ booking: NextBooking) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            if let holding {
                VStack(spacing: -1) {
                    Text(LiveSurfacesL10n.string(holding.caption))
                        .font(.system(size: 9, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .opacity(0.75)
                    // The first seat of several: the rectangle lists them.
                    Text(booking.spots.first ?? holding.value)
                        .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                .padding(.horizontal, 8)
            } else {
                Text(liveSurfacesInitials(booking.businessName))
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.5)
                    .padding(8)
            }
        }
        .widgetAccentable()
    }

    /// The class, where to go, then the time left on its meter — or,
    /// further off, the day and time. What the party holds is the circle's,
    /// so the two side by side don't repeat it; the rectangle says it only
    /// when there's nowhere to name.
    private func rectangular(_ booking: NextBooking) -> some View {
        let white = LiveSurfaceColors(accentHex: "#FFFFFF", accentOnHex: "#000000")
        let attributes = BookingActivityAttributes(booking)
        return VStack(alignment: .leading, spacing: 3) {
            Text(booking.title)
                .font(.headline)
                .lineLimit(1)
                .widgetAccentable()
            if let detail = WhereLines(booking)?.first ?? holding?.line {
                Text(detail)
                    .font(.subheadline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            if isNear(booking) {
                HStack(spacing: 8) {
                    CountdownBar(attributes: attributes, colors: white, staticFraction: meterFraction)
                        .widgetAccentable()
                    StartsIn(attributes: attributes, isStale: false, colors: white)
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 52, alignment: .trailing)
                }
                .padding(.top, 2)
            } else {
                Text(liveSurfacesWhen(booking.startAt, now: entry.date))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The tile and what the party holds along the top; the class and when
    /// (or the time left on its meter) along the bottom, in the card's ink.
    private func small(_ booking: NextBooking) -> some View {
        let ink: Color = colors.isFilled ? colors.ink : .primary
        let short = holding.map { $0.value.count <= 4 } ?? false
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                BusinessTile(name: booking.businessName, colors: colors, icon: booking.iconData, size: 36, onFill: colors.isFilled)
                Spacer(minLength: 4)
                if let holding, short {
                    VStack(alignment: .trailing, spacing: -2) {
                        Text(LiveSurfacesL10n.string(holding.caption))
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(colors.subdued)
                        Text(holding.value)
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .foregroundStyle(ink)
                    }
                }
            }
            Spacer(minLength: 6)
            Text(booking.title)
                .font(.headline)
                .foregroundStyle(ink)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            if let holding, !short {
                Text(holding.line)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            if isNear(booking) {
                CountdownOnMeter(attributes: BookingActivityAttributes(booking), colors: colors, meterFraction: meterFraction, compact: true)
                    .padding(.top, 4)
            } else {
                Text(liveSurfacesWhen(booking.startAt, now: entry.date))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(colors.emphasis)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The Lock Screen card itself, a little tighter.
    private func medium(_ booking: NextBooking) -> some View {
        BookingCardContent(
            attributes: BookingActivityAttributes(booking),
            state: BookingActivityAttributes.ContentState(spotsLabel: booking.spotsLabel, places: booking.places, spotCount: booking.spots.count),
            icon: booking.iconData,
            meterFraction: meterFraction,
            widget: isNear(booking) ? .countingDown : .dayAndTime(entry.date)
        )
    }

    /// The next booking as the medium widget draws it, then the ones after
    /// it, a line each.
    private func large(_ booking: NextBooking) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            medium(booking)
                .frame(height: 150)
            if !entry.following.isEmpty {
                Rectangle()
                    .fill(colors.isFilled ? colors.ink.opacity(0.22) : Color.secondary.opacity(0.3))
                    .frame(height: 0.5)
                // The day column as wide as its longest day, so the classes line up.
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 10) {
                    ForEach(entry.following.prefix(Self.largeRows), id: \.sessionId) { next in
                        FollowingRow(booking: next, now: entry.date, colors: colors)
                    }
                }
                if entry.following.count > Self.largeRows {
                    Text(LiveSurfacesL10n.string("liveSurfaces.widget.more \(entry.following.count - Self.largeRows)"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(colors.subdued)
                }
            }
            Spacer(minLength: 0)
        }
    }

    /// The bookings after the next that the large widget lists.
    static let largeRows = 3
    /// The same, in a mixed widget's tighter list.
    static let mixedRows = 4

    /// One booking on its own business's card, inside a mixed widget: the
    /// small or medium widget's contents, tapping through to its session.
    @ViewBuilder private func businessCard(_ booking: NextBooking, _ inner: WidgetFamily) -> some View {
        let view = NextBookingView(entry: NextBookingEntry(date: entry.date, booking: booking), familyOverride: inner, meterFraction: meterFraction)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let card = ZStack {
            view.wash
            // Type-erased: the card is this same view, one level down.
            AnyView(view.card)
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
        if let link = booking.link(showsCheckIn: false) {
            Link(destination: link) { card }
        } else {
            card
        }
    }

    /// Go's large widget across businesses: the next on its business's card,
    /// then the ones after it a line each, each with its business's tile.
    private func mixedLarge(_ booking: NextBooking) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            businessCard(booking, .systemMedium)
                .frame(height: 140)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(entry.following.prefix(Self.mixedRows), id: \.sessionId) { next in
                    MixedRow(booking: next.styled(like: [booking] + entry.following), now: entry.date)
                }
            }
            .padding(.horizontal, 4)
            if entry.following.count > Self.mixedRows {
                Text(LiveSurfacesL10n.string("liveSurfaces.widget.more \(entry.following.count - Self.mixedRows)"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private var empty: some View {
        switch family {
        case .accessoryInline:
            Label(LiveSurfacesL10n.string("liveSurfaces.widget.empty"), systemImage: "calendar")
        case .accessoryCircular:
            if let brand = entry.brand {
                // The app's business's initials, as a class with no spots shows.
                ZStack {
                    AccessoryWidgetBackground()
                    Text(liveSurfacesInitials(brand.name))
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.5)
                        .padding(8)
                }
                .widgetAccentable()
            } else {
                Image(systemName: "calendar")
                    .font(.title2)
            }
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Text(LiveSurfacesL10n.string("liveSurfaces.widget.empty")).font(.headline)
                Text(entry.brand?.name ?? LiveSurfacesL10n.string("liveSurfaces.widget.emptyDetail"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        default:
            if let brand = emptyBrand {
                brandedEmpty(brand)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Image(systemName: "calendar.badge.plus")
                        .font(.title2)
                        .foregroundStyle(.tint)
                    Spacer(minLength: 0)
                    Text(LiveSurfacesL10n.string("liveSurfaces.widget.empty"))
                        .font(.headline)
                    Text(LiveSurfacesL10n.string("liveSurfaces.widget.emptyDetail"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    /// Nothing booked, in a white-label app: the business's icon on its own
    /// gradient, as a booking would wear them — its name beside the icon
    /// where there's room.
    private func brandedEmpty(_ brand: LiveSurfaceBrand) -> some View {
        let ink: Color = colors.isFilled ? colors.ink : .primary
        let roomy = family != .systemSmall
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                if entry.brand == nil {
                    SessionsMark(size: roomy ? 44 : 36)
                } else {
                    BusinessTile(name: brand.name, colors: colors, icon: brand.iconData, size: roomy ? 44 : 36, onFill: colors.isFilled)
                }
                if roomy {
                    Text(brand.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(colors.subdued)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            Text(LiveSurfacesL10n.string("liveSurfaces.widget.empty"))
                .font(family == .systemLarge ? .title2.weight(.bold) : .headline)
                .foregroundStyle(ink)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Text(LiveSurfacesL10n.string("liveSurfaces.widget.emptyDetail"))
                .font(family == .systemLarge ? .subheadline : .caption)
                .foregroundStyle(colors.subdued)
                .lineLimit(3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// One booking after the next, in Go's large widget across businesses: its
/// business's tile, the class, then the day and time and where.
struct MixedRow: View {
    let booking: NextBooking
    let now: Date

    var body: some View {
        let colors = LiveSurfaceColors(accentHex: booking.accentHex, accentOnHex: booking.accentOnHex, gradient: booking.gradient)
        HStack(spacing: 10) {
            BusinessTile(name: booking.businessName, colors: colors, icon: booking.iconData, size: 26)
            VStack(alignment: .leading, spacing: 0) {
                Text(booking.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text([liveSurfacesWhen(booking.startAt, now: now), booking.placeName ?? booking.spotsLabel].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The Sessions mark and word, quiet along the bottom of Go's widget: the
/// card is the business's, the widget is Sessions's.
struct SessionsSignature: View {
    let ink: Color

    var body: some View {
        HStack(spacing: 4) {
            SessionsMark(size: 14, field: false)
            Text(verbatim: "Sessions")
                .font(.caption2.weight(.semibold))
        }
        .foregroundStyle(ink)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Sessions"))
    }
}

/// The Sessions S: on Sessions Go's icon field, or bare in the foreground
/// style. Drawn from ``SessionsMarkArt``, the widget's own copy. Cue's Live
/// Activity draws it bare, in the plan's colours.
public struct SessionsMark: View {
    var size: CGFloat
    var field = true

    public init(size: CGFloat, field: Bool = true) {
        self.size = size
        self.field = field
    }

    public var body: some View {
        if field {
            ZStack {
                LinearGradient(colors: SessionsMarkArt.fieldStops, startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(
                    colors: [SessionsMarkArt.glowColor.opacity(SessionsMarkArt.glowOpacity), SessionsMarkArt.glowColor.opacity(0)],
                    center: SessionsMarkArt.glowCenter,
                    startRadius: 0,
                    endRadius: size * SessionsMarkArt.glowRadius
                )
                lanes.foregroundStyle(.white)
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
            .accessibilityHidden(true)
        } else {
            // The S fills more of a bare mark's square: there's no field round it.
            lanes
                .scaleEffect(1.15)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }

    private var lanes: some View {
        ZStack {
            ForEach(SessionsMarkArt.lanes.indices, id: \.self) { index in
                MarkLane(points: SessionsMarkArt.lanes[index])
                    .opacity(SessionsMarkArt.laneOpacity[index])
            }
        }
        .frame(width: size, height: size)
    }
}

/// One of the S's lanes, from its unit-square polygon.
private struct MarkLane: Shape {
    let points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addLines(points.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) })
            path.closeSubpath()
        }
    }
}

/// One booking after the next, on the large widget: its day and time in the
/// brand's emphasis, then the class and where.
struct FollowingRow: View {
    let booking: NextBooking
    let now: Date
    let colors: LiveSurfaceColors

    var body: some View {
        GridRow {
            Text(liveSurfacesWhen(booking.startAt, now: now))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(colors.emphasis)
                .lineLimit(1)
            VStack(alignment: .leading, spacing: 1) {
                Text(booking.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(colors.isFilled ? colors.ink : .primary)
                    .lineLimit(1)
                if let place = booking.placeName ?? booking.spotsLabel {
                    Text(place)
                        .font(.caption)
                        .foregroundStyle(colors.subdued)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension NextBooking {
    static let sample = NextBooking(
        sessionId: "sample",
        title: "Sunrise Flow",
        businessName: "Harbour Yoga Downtown",
        placeName: "Harbour Street",
        startAt: .now.addingTimeInterval(2 * 60 * 60),
        endAt: .now.addingTimeInterval(2 * 60 * 60 + 50 * 60),
        spots: ["5"],
        places: 1,
        accentHex: "#E4402F",
        accentOnHex: "#FFFFFF"
    )

    /// What follows the sample on the large widget's gallery preview.
    static var sampleFollowing: [NextBooking] {
        [
            NextBooking(sessionId: "sample-2", title: "Power Vinyasa", businessName: sample.businessName, placeName: "Harbour Street", startAt: .now.addingTimeInterval(26 * 60 * 60), endAt: .now.addingTimeInterval(27 * 60 * 60), accentHex: sample.accentHex, accentOnHex: sample.accentOnHex),
            NextBooking(sessionId: "sample-3", title: "Yin & Restore", businessName: sample.businessName, placeName: "Harbour Street", startAt: .now.addingTimeInterval(74 * 60 * 60), endAt: .now.addingTimeInterval(75 * 60 * 60), accentHex: sample.accentHex, accentOnHex: sample.accentOnHex),
        ]
    }

    /// This booking in another business's colours and icon.
    func restyled(by brand: LiveSurfaceBrand) -> NextBooking {
        var booking = self
        booking.businessName = brand.name
        booking.businessHandle = brand.handle
        booking.accentHex = brand.accentHex
        booking.accentOnHex = brand.accentOnHex
        booking.gradient = brand.gradient
        booking.iconData = brand.iconData
        return booking
    }
}

// MARK: - Check-in Live Activity

/// The booking on the Lock Screen and in the Dynamic Island until it starts.
public struct BookingLiveActivityWidget: Widget {
    public init() {}

    public var body: some WidgetConfiguration {
        ActivityConfiguration(for: BookingActivityAttributes.self) { context in
            let colors = LiveSurfaceColors(context.attributes)
            BookingLockScreenView(attributes: context.attributes, state: context.state, isStale: context.isStale)
                .activitySystemActionForegroundColor(colors.isFilled ? colors.ink : .primary)
        } dynamicIsland: { context in
            let parts = BookingIslandParts(attributes: context.attributes, state: context.state, isStale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { parts.leading }
                DynamicIslandExpandedRegion(.center) { parts.center }
                DynamicIslandExpandedRegion(.trailing) { parts.trailing }
                DynamicIslandExpandedRegion(.bottom) { parts.bottom }
            } compactLeading: {
                parts.compactLeading
            } compactTrailing: {
                parts.compactTrailing
            } minimal: {
                parts.minimal
            }
            .keylineTint(parts.island.accent)
            // A tap opens the session's page in the app.
            .widgetURL(context.attributes.link(showsCheckIn: false))
        }
    }
}

/// The Dynamic Island's regions, laid out like the Lock Screen card: the
/// class beside its tile, what the party holds on the right, and the time
/// left sitting on its meter beside the QR along the bottom. The island is
/// always black: its words wear the accent, and only the tile the brand's
/// gradient.
@MainActor
struct BookingIslandParts {
    let attributes: BookingActivityAttributes
    let state: BookingActivityAttributes.ContentState
    var isStale = false
    /// For a render outside the island: the icon and the meter's fill.
    var icon: Data? = nil
    var meterFraction: Double? = nil

    var colors: LiveSurfaceColors { LiveSurfaceColors(attributes) }
    var island: LiveSurfaceColors { LiveSurfaceColors(accentHex: attributes.accentHex, accentOnHex: attributes.accentOnHex) }
    private var iconData: Data? { icon ?? NextBookingStore.booking(sessionId: attributes.sessionId)?.iconData }
    private var phase: BookingPhase { BookingPhase(attributes, isStale: isStale) }
    private var holding: BookingHolding? { BookingHolding(attributes, state) }

    func tile(_ size: CGFloat) -> some View {
        BusinessTile(name: attributes.businessName, colors: colors, icon: iconData, size: size)
    }

    var leading: some View {
        tile(44)
            .padding(.leading, 8)
            .padding(.top, 4)
    }

    var center: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(attributes.title)
                .font(.headline)
                .lineLimit(1)
            Text(liveSurfacesRange(attributes.startAt, attributes.endAt))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let place = WhereLines(attributes) {
                Text(place.first)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }

    @ViewBuilder var trailing: some View {
        if let holding {
            HoldingStub(holding: holding, ink: island.accent, captionInk: .secondary, size: 26)
                .frame(maxWidth: 84)
                .padding(.trailing, 8)
                .padding(.top, 4)
        }
    }

    var bottom: some View {
        HStack(alignment: .bottom, spacing: 12) {
            CountdownOnMeter(attributes: attributes, isStale: isStale, colors: island, meterFraction: meterFraction)
            if phase != .over, let url = attributes.link(showsCheckIn: true) {
                CheckInButton(url: url, colors: island, size: 32)
            }
        }
        // Clear of the island's rounded ends, which curve in from the sides.
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 6)
    }

    var compactLeading: some View { tile(22) }

    /// The spot when it's short enough to read at a glance ("6", "C12");
    /// otherwise the time left.
    @ViewBuilder var compactTrailing: some View {
        if let holding, holding.value.count <= 4, phase != .over {
            Text(holding.value)
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(island.accent)
                .lineLimit(1)
                .frame(maxWidth: 56)
        } else {
            StartsIn(attributes: attributes, isStale: isStale, colors: island)
                .font(.caption.weight(.semibold).monospacedDigit())
                .frame(maxWidth: 56)
        }
    }

    var minimal: some View { tile(22) }
}

/// Where the class is, as the activity was last drawn: counting down to the
/// start, under way, or over. iOS redraws it when it goes stale at the end,
/// so a class that is over never reads "Now".
enum BookingPhase {
    case upcoming, started, over

    init(_ attributes: BookingActivityAttributes, isStale: Bool, now: Date = .now) {
        if isStale || attributes.over.isAtOrBefore(now) {
            self = .over
        } else if attributes.startAt > now {
            self = .upcoming
        } else {
            self = .started
        }
    }
}

/// "1:42:10", counting down to the start, then "Now" while it runs and
/// "Ended" once it's over — on one line, shrinking rather than cut off.
private struct StartsIn: View {
    let attributes: BookingActivityAttributes
    let isStale: Bool
    let colors: LiveSurfaceColors

    var body: some View {
        Group {
            switch BookingPhase(attributes, isStale: isStale) {
            case .upcoming:
                Text(timerInterval: Date.now.through(attributes.startAt), countsDown: true)
                    .foregroundStyle(colors.emphasis)
            case .started:
                Text(LiveSurfacesL10n.string("liveSurfaces.now"))
                    .foregroundStyle(colors.emphasis)
            case .over:
                Text(LiveSurfacesL10n.string("liveSurfaces.ended"))
                    .foregroundStyle(colors.subdued)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

/// The meter: a rounded bar filling from the booking to the start, in the
/// card's own ink on the brand's gradient (the accent on a plain card), over
/// a track of the same colour faintly — never the system's grey, which reads
/// as mud on a coloured card.
struct CountdownBar: View {
    let attributes: BookingActivityAttributes
    let colors: LiveSurfaceColors
    /// Draws the fill at this fraction instead of the live timer: for a
    /// render made outside the Lock Screen, where the timer can't run.
    var staticFraction: Double? = nil

    static let height: CGFloat = 6

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(colors.emphasis.opacity(colors.isFilled ? 0.25 : 0.18))
            if let staticFraction {
                GeometryReader { proxy in
                    Capsule().fill(colors.emphasis)
                        .frame(width: max(Self.height, proxy.size.width * staticFraction))
                }
            } else {
                ProgressView(timerInterval: attributes.bookedAt.through(attributes.startAt.later(attributes.bookedAt.addingTimeInterval(1))), countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.linear)
                .tint(colors.emphasis)
                .labelsHidden()
                // The system bar is a hairline with square ends: thickened
                // to the track and rounded with it.
                .scaleEffect(x: 1, y: Self.height / 4, anchor: .center)
            }
        }
        .frame(height: Self.height)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

/// The Lock Screen card: the class and where it is on the left, over the
/// time left sitting on its meter; on the right, a ticket stub with what the
/// party holds — the spot, seats, tickets or party, large — and the
/// check-in code.
struct BookingLockScreenView: View {
    let attributes: BookingActivityAttributes
    let state: BookingActivityAttributes.ContentState
    var isStale = false
    /// The icon the app fetched, kept with the stored booking: attributes
    /// can't carry an image (they're capped at 4 KB).
    var icon: Data? = nil
    /// For a render outside the Lock Screen: the meter's fill.
    var meterFraction: Double? = nil

    private var colors: LiveSurfaceColors { LiveSurfaceColors(attributes) }

    var body: some View {
        BookingCardContent(attributes: attributes, state: state, isStale: isStale, icon: icon, meterFraction: meterFraction)
            .padding(16)
            .background { BookingCardFill(colors: colors) }
            .activityBackgroundTint(colors.isFilled ? colors.edge : Color(.systemBackground).opacity(0.72))
            // A tap anywhere else opens the session's page in the app.
            .widgetURL(attributes.link(showsCheckIn: false))
    }
}

/// The brand's gradient, with a soft light from the top so a flat
/// single-colour brand still has some depth; nothing for a neutral theme.
struct BookingCardFill: View {
    let colors: LiveSurfaceColors

    var body: some View {
        if let fill = colors.fill {
            ZStack {
                fill
                LinearGradient(colors: [.white.opacity(0.16), .clear], startPoint: .top, endPoint: .center)
            }
        }
    }
}

/// The card's contents: on the Lock Screen, and as the medium widget.
struct BookingCardContent: View {
    /// How the medium widget differs from the Live Activity.
    enum WidgetMode {
        /// Within the Live Activity's window: as the card, less the street.
        case countingDown
        /// Further off: the day and time in place of the countdown.
        case dayAndTime(Date)
    }

    let attributes: BookingActivityAttributes
    let state: BookingActivityAttributes.ContentState
    var isStale = false
    var icon: Data? = nil
    var meterFraction: Double? = nil
    var widget: WidgetMode? = nil

    private var phase: BookingPhase { BookingPhase(attributes, isStale: isStale) }
    private var colors: LiveSurfaceColors { LiveSurfaceColors(attributes) }
    private var iconData: Data? { icon ?? NextBookingStore.booking(sessionId: attributes.sessionId)?.iconData }
    private var checkInURL: URL? { phase == .over ? nil : attributes.link(showsCheckIn: true) }
    private var primaryText: Color { colors.isFilled ? colors.ink : .primary }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 10) {
                    tile
                    VStack(alignment: .leading, spacing: 1) {
                        title
                        when
                    }
                }
                if let place = WhereLines(attributes) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(place.first)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(primaryText)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        if widget == nil, let second = place.second {
                            Text(second)
                                .font(.caption)
                                .foregroundStyle(colors.subdued)
                                .lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 0)
                if case .dayAndTime(let now) = widget {
                    Text(liveSurfacesWhen(attributes.startAt, now: now))
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(colors.emphasis)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } else {
                    countdown
                }
            }
            // The place and the check-in code keep to the card's end.
            .frame(maxWidth: .infinity, alignment: .leading)
            stub
        }
    }

    /// What the party holds, large, over the check-in code; the code alone
    /// for one person in a class with no spots, which has nothing to hold.
    @ViewBuilder private var stub: some View {
        if let holding = BookingHolding(attributes, state) {
            VStack(spacing: 6) {
                HoldingStub(holding: holding, ink: primaryText, captionInk: colors.subdued, size: 34)
                Spacer(minLength: 0)
                if let checkInURL {
                    CheckInButton(url: checkInURL, colors: colors, size: 32)
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 6)
            .frame(width: 92)
            .frame(maxHeight: .infinity)
            .background(colors.isFilled ? AnyShapeStyle(colors.ink.opacity(0.14)) : AnyShapeStyle(colors.accent.opacity(0.12)), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        } else if let checkInURL {
            VStack {
                Spacer(minLength: 0)
                CheckInButton(url: checkInURL, colors: colors)
            }
            .frame(maxHeight: .infinity)
        }
    }

    // MARK: Pieces

    private var tile: some View {
        BusinessTile(name: attributes.businessName, colors: colors, icon: iconData, size: 44, onFill: colors.isFilled)
    }

    private var title: some View {
        Text(attributes.title)
            .font(.headline)
            .foregroundStyle(primaryText)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var when: some View {
        Text(liveSurfacesRange(attributes.startAt, attributes.endAt))
            .font(.subheadline)
            .foregroundStyle(colors.subdued)
    }

    private var countdown: some View {
        CountdownOnMeter(attributes: attributes, isStale: isStale, colors: colors, meterFraction: meterFraction)
    }

}

/// "STARTS IN ··· 24:59" sitting right on the meter, so the time left and
/// the bar showing it read as one piece; "Now" over a full bar once it
/// starts, "Ended" alone once it's over.
struct CountdownOnMeter: View {
    let attributes: BookingActivityAttributes
    var isStale = false
    let colors: LiveSurfaceColors
    var meterFraction: Double? = nil
    /// The small widget's: the time left in a body size.
    var compact = false

    private var phase: BookingPhase { BookingPhase(attributes, isStale: isStale) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                // The small widget has no room for the caption: the time
                // alone, leading, reads as time left over its bar.
                if phase == .upcoming, !compact {
                    Text(LiveSurfacesL10n.string("liveSurfaces.startsIn"))
                        .font(.caption2.weight(.semibold))
                        .textCase(.uppercase)
                        .foregroundStyle(colors.subdued)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                if !compact { Spacer(minLength: 4) }
                StartsIn(attributes: attributes, isStale: isStale, colors: colors)
                    .font((compact ? Font.subheadline : .title3).weight(.semibold).monospacedDigit())
                    .multilineTextAlignment(compact ? .leading : .trailing)
                    .frame(maxWidth: compact ? .infinity : 110, alignment: compact ? .leading : .trailing)
            }
            if phase != .over {
                CountdownBar(attributes: attributes, colors: colors, staticFraction: meterFraction)
            }
        }
    }
}

/// What the party holds, as a stub says it — "SPOT" over "6", "SEATS" over
/// "C12, C13 and C14", "TICKETS" over "4", "PEOPLE" over "2" — and as one
/// line ("Spot 6", "4 tickets"). Nil for one person in a class with no
/// spots, which has nothing to say.
struct BookingHolding {
    let caption: String.LocalizationValue
    let value: String
    let line: String
    let systemImage: String

    init?(spotsLabel: String?, spotCount: Int?, seats: Bool?, ticketed: Bool?, places: Int) {
        // "Seats C12, C13 and C14" → "C12, C13 and C14": the label less its noun.
        if let spotsLabel, let numbers = spotsLabel.split(separator: " ", maxSplits: 1).last.map(String.init) {
            let several = spotCount.map { $0 > 1 } ?? numbers.contains(",")
            caption = switch (seats == true, several) {
            case (true, true): "liveSurfaces.seatsCaps"
            case (true, false): "liveSurfaces.seatCaps"
            case (false, true): "liveSurfaces.spotsCaps"
            case (false, false): "liveSurfaces.spotCaps"
            }
            value = numbers
            line = spotsLabel
            systemImage = seats == true ? "chair.fill" : "mappin"
        } else if ticketed == true {
            caption = "liveSurfaces.ticketsCaps"
            value = "\(places)"
            line = String(format: LiveSurfacesL10n.string("liveSurfaces.tickets %lld"), places)
            systemImage = "ticket.fill"
        } else if places > 1 {
            caption = "liveSurfaces.peopleCaps"
            value = "\(places)"
            line = String(format: LiveSurfacesL10n.string("liveSurfaces.people %lld"), places)
            systemImage = "person.2.fill"
        } else {
            return nil
        }
    }

    init?(_ attributes: BookingActivityAttributes, _ state: BookingActivityAttributes.ContentState) {
        self.init(spotsLabel: state.spotsLabel, spotCount: state.spotCount, seats: attributes.seats, ticketed: attributes.ticketed, places: state.places)
    }

    init?(_ booking: NextBooking) {
        self.init(spotsLabel: booking.spotsLabel, spotCount: booking.spots.count, seats: booking.seats, ticketed: booking.ticketed, places: booking.places)
    }
}

/// A stub's caption over its big line: the Lock Screen card's, the medium
/// widget's and the expanded island's.
struct HoldingStub: View {
    let holding: BookingHolding
    let ink: Color
    let captionInk: Color
    /// The big line's size when it's short ("6"); a list of seats runs smaller.
    var size: CGFloat = 34

    var body: some View {
        VStack(spacing: 0) {
            Text(LiveSurfacesL10n.string(holding.caption))
                .font(.caption2.weight(.bold))
                .foregroundStyle(captionInk)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(holding.value)
                .font(.system(size: holding.value.count > 3 ? size * 0.6 : size, weight: .bold, design: .rounded))
                .foregroundStyle(ink)
                .lineLimit(2)
                .minimumScaleFactor(0.5)
                .multilineTextAlignment(.center)
        }
    }
}

/// Where to go, as two lines: the room or venue, then its street; or the
/// street alone. The street keeps only its street and city — "390 Bank St,
/// Ottawa", not "…, ON K2P 1X9", which nobody needs on the way there.
struct WhereLines {
    let first: String
    let second: String?

    init?(_ attributes: BookingActivityAttributes) {
        self.init(placeName: attributes.placeName, address: attributes.address)
    }

    init?(_ booking: NextBooking) {
        self.init(placeName: booking.placeName, address: booking.address)
    }

    init?(placeName: String?, address: String?) {
        let place = placeName?.trimmingCharacters(in: .whitespaces).nilIfEmpty
        let address = address?.trimmingCharacters(in: .whitespaces).nilIfEmpty
        switch (place, address) {
        case let (place?, address?):
            first = place
            second = Self.short(address)
        case let (place?, nil):
            first = place
            second = nil
        case let (nil, address?):
            first = Self.short(address)
            second = nil
        case (nil, nil):
            return nil
        }
    }

    /// The street and the city: the first two parts of the address.
    static func short(_ address: String) -> String {
        let parts = address.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return parts.prefix(2).joined(separator: ", ")
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
#endif

private extension WidgetFamily {
    /// The Lock Screen's own families, which iOS tints and backs itself.
    var isAccessory: Bool {
        switch self {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline: true
        default: false
        }
    }
}

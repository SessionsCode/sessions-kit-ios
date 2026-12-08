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
    let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(locale))
    if calendar.isDate(date, inSameDayAs: now) {
        return String(format: LiveSurfacesL10n.string("liveSurfaces.today %@"), time)
    }
    if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
        return String(format: LiveSurfacesL10n.string("liveSurfaces.tomorrow %@"), time)
    }
    return "\(date.formatted(.dateTime.weekday(.abbreviated).locale(locale))), \(time)"
}

/// "12:00 – 12:50 PM" ("12 h 00 à 12 h 50" in French), or the start alone.
func liveSurfacesRange(_ start: Date, _ end: Date?) -> String {
    let locale = LiveSurfacesL10n.locale
    guard let end, end > start else {
        return start.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(locale))
    }
    return (start..<end).formatted(Date.IntervalFormatStyle().hour().minute().locale(locale))
}

/// "12:00 PM" in the strings' language.
func liveSurfacesTime(_ date: Date) -> String {
    date.formatted(.dateTime.hour().minute().locale(LiveSurfacesL10n.locale))
}

// MARK: - Next booking widget

public struct NextBookingEntry: TimelineEntry {
    public let date: Date
    public let booking: NextBooking?
    /// How many more upcoming bookings follow it.
    public let more: Int
}

public struct NextBookingProvider: TimelineProvider {
    public init() {}

    public func placeholder(in context: Context) -> NextBookingEntry {
        NextBookingEntry(date: .now, booking: .sample, more: 1)
    }

    public func getSnapshot(in context: Context, completion: @escaping (NextBookingEntry) -> Void) {
        let bookings = NextBookingStore.read()
        if bookings.isEmpty, context.isPreview {
            completion(NextBookingEntry(date: .now, booking: .sample, more: 1))
        } else {
            completion(NextBookingEntry(date: .now, booking: bookings.first, more: max(0, bookings.count - 1)))
        }
    }

    public func getTimeline(in context: Context, completion: @escaping (Timeline<NextBookingEntry>) -> Void) {
        let now = Date.now
        let bookings = NextBookingStore.read(now: now)
        // An entry now, then one as each booking ends, so the widget moves on
        // to the next without the app having to run.
        var entries = [NextBookingEntry(date: now, booking: bookings.first, more: max(0, bookings.count - 1))]
        for (index, booking) in bookings.enumerated() {
            // The countdown takes over from the day and time once the class
            // is within the Live Activity's window, and turns to "Now" at
            // the start.
            let showing = NextBookingEntry(date: now, booking: booking, more: max(0, bookings.count - index - 1))
            for date in [booking.startAt.addingTimeInterval(-BookingLiveActivity.window), booking.startAt] where date > (entries.last?.date ?? now) {
                entries.append(NextBookingEntry(date: date, booking: showing.booking, more: showing.more))
            }
            let rest = Array(bookings.dropFirst(index + 1))
            entries.append(NextBookingEntry(date: booking.over, booking: rest.first, more: max(0, rest.count - 1)))
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

/// The next booking on the Home Screen and the Lock Screen: what, when, where
/// and the party's spot.
public struct NextBookingWidget: Widget {
    public init() {}

    public var body: some WidgetConfiguration {
        StaticConfiguration(kind: "website.sessions.next-booking", provider: NextBookingProvider()) { entry in
            NextBookingView(entry: entry)
        }
        .configurationDisplayName(LiveSurfacesL10n.string("liveSurfaces.widget.name"))
        .description(LiveSurfacesL10n.string("liveSurfaces.widget.description"))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline, .accessoryCircular])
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

    private var colors: LiveSurfaceColors {
        LiveSurfaceColors(accentHex: entry.booking?.accentHex, accentOnHex: entry.booking?.accentOnHex, gradient: entry.booking?.gradient)
    }

    var body: some View {
        content
            .containerBackground(for: .widget) { wash }
            // The ink the brand's gradient was checked against, in light
            // mode and dark alike.
            .environment(\.colorScheme, colors.isFilled ? colors.inkScheme : colorScheme)
            // A tap opens the booking's session in the app.
            .widgetURL(entry.booking?.link(showsCheckIn: false))
    }

    /// The card's own fill: the brand's gradient with its sheen, or the
    /// system's surface for a neutral theme. On the Lock Screen, which draws
    /// its own, nothing.
    @ViewBuilder var wash: some View {
        if family.isAccessory {
            Color.clear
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
                medium(booking)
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

    @ViewBuilder private var empty: some View {
        switch family {
        case .accessoryInline:
            Label(LiveSurfacesL10n.string("liveSurfaces.widget.empty"), systemImage: "calendar")
        case .accessoryCircular:
            Image(systemName: "calendar")
                .font(.title2)
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Text(LiveSurfacesL10n.string("liveSurfaces.widget.empty")).font(.headline)
                Text(LiveSurfacesL10n.string("liveSurfaces.widget.emptyDetail")).font(.caption).foregroundStyle(.secondary)
            }
        default:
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

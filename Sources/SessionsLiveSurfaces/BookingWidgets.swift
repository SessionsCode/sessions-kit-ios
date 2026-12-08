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

    init(accentHex: String?, accentOnHex: String?) {
        accent = Color(liveSurfacesHex: accentHex) ?? .accentColor
        onAccent = Color(liveSurfacesHex: accentOnHex) ?? .white
    }
}

/// The business's monogram on its accent, where its logo would go — a remote
/// image can't load inside a widget or Live Activity.
struct BusinessTile: View {
    let name: String
    let colors: LiveSurfaceColors
    var size: CGFloat = 40

    var body: some View {
        Text(liveSurfacesInitials(name))
            .font(.system(size: size * 0.4, weight: .bold, design: .rounded))
            .foregroundStyle(colors.onAccent)
            .minimumScaleFactor(0.5)
            .frame(width: size, height: size)
            .background(colors.accent.gradient, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// "Spots 5 and 6" as a filled pill in the business's accent: what the buyer
/// looks for at the door.
struct SpotPill: View {
    let label: String
    let colors: LiveSurfaceColors
    var compact = false

    var body: some View {
        Label(label, systemImage: "mappin")
            .labelStyle(SpotPillLabelStyle())
            .font((compact ? Font.caption : .subheadline).weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(colors.onAccent)
            .padding(.horizontal, compact ? 8 : 10)
            .padding(.vertical, compact ? 3 : 5)
            .background(colors.accent, in: Capsule())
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
    let time = date.formatted(date: .omitted, time: .shortened)
    if calendar.isDate(date, inSameDayAs: now) {
        return String(format: LiveSurfacesL10n.string("liveSurfaces.today %@"), time)
    }
    if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
        return String(format: LiveSurfacesL10n.string("liveSurfaces.tomorrow %@"), time)
    }
    return "\(date.formatted(.dateTime.weekday(.abbreviated))), \(time)"
}

/// "12:00 – 12:50 PM", or the start alone.
func liveSurfacesRange(_ start: Date, _ end: Date?) -> String {
    guard let end, end > start else { return start.formatted(date: .omitted, time: .shortened) }
    return (start..<end).formatted(.interval.hour().minute())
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
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var colors: LiveSurfaceColors {
        LiveSurfaceColors(accentHex: entry.booking?.accentHex, accentOnHex: entry.booking?.accentOnHex)
    }

    var body: some View {
        content
            .containerBackground(for: .widget) {
                // The business's colour washing in from the top corner.
                ZStack {
                    Color(.systemBackground)
                    LinearGradient(
                        colors: [colors.accent.opacity(0.22), colors.accent.opacity(0.04)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            }
    }

    @ViewBuilder private var content: some View {
        if let booking = entry.booking {
            switch family {
            case .accessoryInline:
                // "Sunrise Flow · 12:00 PM"
                Label("\(booking.title) · \(booking.startAt, format: .dateTime.hour().minute())", systemImage: "figure.run")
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

    /// Time left to the start, filling as it nears, the spot in the middle.
    private func circular(_ booking: NextBooking) -> some View {
        ProgressView(
            timerInterval: (booking.bookedAt ?? booking.startAt.addingTimeInterval(-6 * 60 * 60))...booking.startAt,
            countsDown: false
        ) {
            EmptyView()
        } currentValueLabel: {
            VStack(spacing: -2) {
                Image(systemName: "mappin")
                    .font(.system(size: 9, weight: .bold))
                Text(booking.spots.first ?? booking.startAt.formatted(.dateTime.hour()))
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .minimumScaleFactor(0.5)
            }
        }
        .progressViewStyle(.circular)
        .widgetAccentable()
    }

    private func rectangular(_ booking: NextBooking) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(booking.title)
                .font(.headline)
                .widgetAccentable()
                .lineLimit(1)
            Text(liveSurfacesWhen(booking.startAt, now: entry.date))
                .font(.subheadline)
                .lineLimit(1)
            if let spots = booking.spotsLabel ?? booking.placeName {
                Label(spots, systemImage: booking.spotsLabel != nil ? "mappin" : "building.2")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func small(_ booking: NextBooking) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                BusinessTile(name: booking.businessName, colors: colors, size: 30)
                Spacer(minLength: 4)
                Text(liveSurfacesWhen(booking.startAt, now: entry.date).components(separatedBy: ",").first ?? "")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(colors.accent)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Text(booking.title)
                .font(.headline)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            Text(booking.startAt, format: .dateTime.hour().minute())
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 6)
            if let spots = booking.spotsLabel {
                SpotPill(label: spots, colors: colors, compact: true)
            } else if let place = booking.placeName {
                Text(place)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func medium(_ booking: NextBooking) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    BusinessTile(name: booking.businessName, colors: colors, size: 26)
                    Text(booking.businessName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                Text(booking.title)
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                Text(liveSurfacesWhen(booking.startAt, now: entry.date))
                    .font(.subheadline)
                    .foregroundStyle(colors.accent)
                    .fontWeight(.semibold)
                Text([liveSurfacesRange(booking.startAt, booking.endAt), booking.placeName].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if entry.more > 0 {
                    Text(String(format: LiveSurfacesL10n.string("liveSurfaces.widget.more %lld"), entry.more))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // A ticket stub: the spot, large, on the business's colour.
            VStack(spacing: 2) {
                Text(LiveSurfacesL10n.string(booking.spots.count > 1 ? "liveSurfaces.spotsCaps" : "liveSurfaces.spotCaps"))
                    .font(.caption2.weight(.bold))
                    .opacity(0.8)
                Text(booking.spots.isEmpty ? "—" : booking.spots.joined(separator: " · "))
                    .font(.system(size: booking.spots.count > 1 ? 26 : 40, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                if booking.places > 1 {
                    Text(String(format: LiveSurfacesL10n.string("liveSurfaces.people %lld"), booking.places))
                        .font(.caption2.weight(.semibold))
                        .opacity(0.8)
                }
            }
            .foregroundStyle(colors.onAccent)
            .frame(width: 96)
            .frame(maxHeight: .infinity)
            .background(colors.accent.gradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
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
            BookingLockScreenView(attributes: context.attributes, state: context.state)
                .activitySystemActionForegroundColor(.primary)
        } dynamicIsland: { context in
            let colors = LiveSurfaceColors(accentHex: context.attributes.accentHex, accentOnHex: context.attributes.accentOnHex)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    BusinessTile(name: context.attributes.businessName, colors: colors, size: 44)
                        .padding(.leading, 4)
                        .padding(.top, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(context.attributes.title)
                            .font(.headline)
                            .lineLimit(1)
                        Text("\(liveSurfacesRange(context.attributes.startAt, context.attributes.endAt)) · \(context.attributes.placeName ?? context.attributes.businessName)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    StartsIn(start: context.attributes.startAt)
                        .font(.title2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(colors.accent)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 84, alignment: .trailing)
                        .padding(.trailing, 4)
                        .padding(.top, 6)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        CountdownBar(attributes: context.attributes, colors: colors)
                        HStack {
                            if let spots = context.state.spotsLabel {
                                SpotPill(label: spots, colors: colors, compact: true)
                            }
                            Spacer()
                            if let code = context.attributes.confirmationCode {
                                Text(code)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.top, 4)
                }
            } compactLeading: {
                BusinessTile(name: context.attributes.businessName, colors: colors, size: 22)
            } compactTrailing: {
                // The spot is what the buyer needs at the door; the time
                // left is in the expanded view.
                if let spot = context.state.spotsLabel {
                    Text(spot.components(separatedBy: " ").dropFirst().joined(separator: " "))
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(colors.accent)
                        .lineLimit(1)
                        .frame(maxWidth: 56)
                } else {
                    StartsIn(start: context.attributes.startAt)
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(colors.accent)
                        .frame(maxWidth: 48)
                }
            } minimal: {
                BusinessTile(name: context.attributes.businessName, colors: colors, size: 22)
            }
            .keylineTint(colors.accent)
        }
    }
}

/// "1:42:10", counting down to the start, then "Now".
private struct StartsIn: View {
    let start: Date

    var body: some View {
        if start > .now {
            Text(timerInterval: Date.now...start, countsDown: true)
        } else {
            Text(LiveSurfacesL10n.string("liveSurfaces.now"))
        }
    }
}

/// A thin bar filling from the booking to the start, in the business's colour.
private struct CountdownBar: View {
    let attributes: BookingActivityAttributes
    let colors: LiveSurfaceColors

    var body: some View {
        ProgressView(timerInterval: attributes.bookedAt...max(attributes.startAt, attributes.bookedAt.addingTimeInterval(1)), countsDown: false) {
            EmptyView()
        } currentValueLabel: {
            EmptyView()
        }
        .progressViewStyle(.linear)
        .tint(colors.accent)
        .labelsHidden()
    }
}

struct BookingLockScreenView: View {
    let attributes: BookingActivityAttributes
    let state: BookingActivityAttributes.ContentState

    private var colors: LiveSurfaceColors {
        LiveSurfaceColors(accentHex: attributes.accentHex, accentOnHex: attributes.accentOnHex)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                BusinessTile(name: attributes.businessName, colors: colors, size: 44)
                VStack(alignment: .leading, spacing: 1) {
                    Text(attributes.title)
                        .font(.headline)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(liveSurfacesRange(attributes.startAt, attributes.endAt))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if let place = attributes.address ?? attributes.placeName {
                        Text(place)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(LiveSurfacesL10n.string("liveSurfaces.startsIn"))
                        .font(.caption2.weight(.semibold))
                        .textCase(.uppercase)
                        .foregroundStyle(.secondary)
                    StartsIn(start: attributes.startAt)
                        .font(.title2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(colors.accent)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 84, alignment: .trailing)
                }
            }
            CountdownBar(attributes: attributes, colors: colors)
            HStack(spacing: 8) {
                if let spots = state.spotsLabel {
                    SpotPill(label: spots, colors: colors)
                }
                if state.places > 1 {
                    Text(String(format: LiveSurfacesL10n.string("liveSurfaces.people %lld"), state.places))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if let code = attributes.confirmationCode {
                    Label(code, systemImage: "qrcode")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(16)
        .activityBackgroundTint(Color(.systemBackground).opacity(0.72))
    }
}
#endif

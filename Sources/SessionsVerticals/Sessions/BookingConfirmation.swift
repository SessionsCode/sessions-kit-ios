import SwiftUI
import SessionsDesignSystem
#if canImport(UIKit)
import UIKit
#endif

// MARK: - What happens next

/// One step on a booking's "what happens next" timeline — a row of the web's
/// `buildWhatHappensNextRows`: the confirmation going out, the moment free
/// cancellation closes, and the check-in.
public struct BookingTimelineRow: Identifiable, Sendable, Hashable {
    public enum Kind: String, Sendable, Hashable {
        case confirmation
        /// "Remind me before class", while the system hasn't been asked;
        /// "Reminders on for this class" once the buyer allowed it.
        case reminder
        case freeCancellation
        case checkIn
    }

    public let kind: Kind
    public let title: String
    /// When: beside the title for the confirmation ("Today"), under it for
    /// the rest ("Tue, Dec 1 · 4:30 PM").
    public let time: String?
    /// A line under the time ("Cancel from the ··· menu until then").
    public let detail: String?
    /// The reminder step still asks: Turn on at its trailing edge, and an
    /// outlined marker, as a step still ahead.
    var offersReminder = false

    public var id: String { kind.rawValue }

    var systemImage: String {
        switch kind {
        case .confirmation: return "envelope"
        case .reminder: return "bell"
        case .freeCancellation: return "arrow.uturn.backward"
        case .checkIn: return "door.left.hand.open"
        }
    }

    var timeBesideTitle: Bool { kind == .confirmation }
}

/// What becomes of a booking at a business in test mode
/// (`BusinessStripe.testRecordClearing`), when it goes away: the "Test
/// booking" note on the check-in step says which. A booking that stays (`kept`, or live payments)
/// has none.
public enum TestBookingFate: String, Sendable, Hashable {
    /// Cleared a week after it was made.
    case cleared
    /// Deleted with a throwaway test business, a day or two on.
    case deleted

    public init?(testRecordClearing: String?) {
        guard let testRecordClearing else { return nil }
        self.init(rawValue: testRecordClearing)
    }
}

/// The rows the booking sheet's confirmation and the session page's status
/// card list, in the web's order and on the web's conditions, so every buyer
/// app makes the same decision:
///
/// 1. "Confirmation sent · Today" — only right after booking.
/// 1a. "Remind me before class" — only right after booking, while the app
///    can still ask for notifications (`reminder`); "Reminders on for this
///    class" once the buyer allowed them there.
/// 2. "Free cancellation closes" — only while `freeCancellationUntil` is
///    still ahead.
/// 3. "Check in at <place>" ("Check in" with no place; "Show your tickets
///    at the door of <place>" for a performance) at the session's start —
///    only while the session is still ahead. At a business in test mode
///    whose bookings go away (`testBooking`), its detail says this is a test
///    booking: no real spot or charge, and when it goes.
///
/// `cancelsFromMenu` says whether the screen drawing the rows has the ···
/// menu that cancels — the session page's booked card does, the just-booked
/// sheet doesn't — and so whether free cancellation adds "Cancel from the
/// ··· menu until then".
public enum BookingTimeline {
    public static func rows(
        justBooked: Bool,
        ticketed: Bool,
        freeCancellationUntil: Date?,
        startAt: Date?,
        placeName: String?,
        timeZone: TimeZone,
        cancelsFromMenu: Bool = true,
        reminder: ReminderStep? = nil,
        testBooking: TestBookingFate? = nil,
        now: Date = .now,
        locale: Locale = .current
    ) -> [BookingTimelineRow] {
        var rows: [BookingTimelineRow] = []
        if justBooked {
            rows.append(BookingTimelineRow(
                kind: .confirmation,
                title: ticketed ? L10n.string("booking.next.ticketsSent") : L10n.string("booking.next.confirmationSent"),
                time: L10n.string("booking.next.today"),
                detail: nil
            ))
        }
        // Between the confirmation and the door, and only for a session still
        // ahead: a reminder of one that has started reminds no one.
        if justBooked, let reminder, startAt.map({ $0 > now }) ?? true {
            let title: String
            switch reminder {
            case .offered:
                title = L10n.string(ticketed ? "booking.next.remindMe.event" : "booking.next.remindMe.class")
            case .on:
                title = L10n.string(ticketed ? "booking.next.remindersOn.event" : "booking.next.remindersOn.class")
            }
            rows.append(BookingTimelineRow(
                kind: .reminder,
                title: title,
                time: nil,
                detail: nil,
                offersReminder: reminder == .offered
            ))
        }
        if let until = freeCancellationUntil, until > now {
            rows.append(BookingTimelineRow(
                kind: .freeCancellation,
                title: L10n.string("booking.next.freeCancellationCloses"),
                time: shortDateTime(until, timeZone: timeZone, locale: locale),
                detail: cancelsFromMenu ? L10n.string("booking.next.freeCancellationDetail") : nil
            ))
        }
        if let startAt, startAt > now {
            let title: String
            if ticketed, let place = placeName?.nilIfBlank {
                title = L10n.format("booking.next.showTicketsAt %@", place)
            } else if ticketed {
                title = L10n.string("booking.next.showTickets")
            } else if let place = placeName?.nilIfBlank {
                title = L10n.format("booking.next.checkInAt %@", place)
            } else {
                title = L10n.string("booking.next.checkIn")
            }
            rows.append(BookingTimelineRow(
                kind: .checkIn,
                title: title,
                time: shortDateTime(startAt, timeZone: timeZone, locale: locale),
                // At a business in test mode, the door's step says the
                // booking is a test: a free one had no checkout that said so.
                detail: testBooking.map { L10n.string($0 == .deleted ? "booking.next.testBookingDeleted" : "booking.next.testBookingCleared") }
            ))
        }
        return rows
    }

    /// "Tuesday, December 1 · 4:30 PM" in the business's time zone — the
    /// line under the class name on the booked confirmation's hero.
    public static func longDateTime(_ date: Date, timeZone: TimeZone, locale: Locale = .current) -> String {
        let day = date.formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).weekday(.wide).month(.wide).day())
        let time = date.formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).hour().minute())
        return "\(day) · \(time)"
    }

    /// The class's length in whole minutes, start to end; nil without an end
    /// or for one that doesn't run forward.
    public static func durationMinutes(startAt: Date, endAt: Date?) -> Int? {
        guard let endAt else { return nil }
        let minutes = Int((endAt.timeIntervalSince(startAt) / 60).rounded())
        return minutes > 0 ? minutes : nil
    }

    /// "Lucy Hua · 50 minutes", "Lucy Hua", "50 minutes" — the About row's
    /// second line; nil when there is neither.
    public static func aboutLine(instructorName: String?, minutes: Int?) -> String? {
        let parts = [instructorName?.nilIfBlank, minutes.map { L10n.string("booking.booked.minutes \($0)") }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "Tue, Dec 1 · 4:30 PM" in the business's time zone — the web's
    /// `formatShortDateTime`, with the time in the device's own clock style.
    public static func shortDateTime(_ date: Date, timeZone: TimeZone, locale: Locale = .current) -> String {
        let day = date.formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).weekday(.abbreviated).month(.abbreviated).day())
        let time = date.formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).hour().minute())
        return "\(day) · \(time)"
    }
}

/// One step of a timeline: a round marker in the leading column, joined to
/// the next step by a rail, and the step's content beside it. `emphasized`
/// fills the marker with the accent, for the step that is the news ("You're
/// in!").
///
/// The timeline keeps one geometry, the web's `WhatHappensNext`:
///
/// - **One column.** Every marker centres in a 40pt column, so the rail runs
///   straight down through all of them and every step's words start on one
///   edge, 12pt past it.
/// - **The head leads.** The step that is the news (``lead()``) draws a 36pt
///   marker and a section-sized title; every other step a 28pt marker and a
///   row title, whatever its kind.
/// - **Done, ahead, acted on.** A step that's done is a filled disc, one
///   still ahead an outlined one, the door an accent ring — always the same
///   outer size, the ring drawn inside the disc.
/// - **One rail.** 2pt, unbroken from each marker to the next.
/// - **Titles on their markers.** The content's first line is centred on the
///   marker, whatever it wraps to; heading buttons take
///   ``SwiftUI/View/timelineHeadingAccessory()`` to centre on it too.
public struct BookingTimelineStep<Content: View>: View {
    let systemImage: String
    let emphasized: Bool
    /// A request waiting on the business: the booked check's calmer sibling
    /// (the web's `RequestSentMedia`) — the accent at a translucent fill, the
    /// mark in the accent's ink, rising into place with no flourish.
    let requestSent: Bool
    /// Draws the rail down to the next step.
    let continues: Bool
    /// The step still ahead that the buyer acts on, under a booking that
    /// already leads with its filled check: an accent ring and glyph rather
    /// than a second filled medallion — the web booked page's door step.
    var ringed = false
    /// A step still ahead that asks nothing yet (free cancellation closing):
    /// an outlined marker, quieter than one that's done.
    var upcoming = false
    /// A person's step (a guest booked on a booking of their own): their
    /// face is the medallion, ringed in the accent, so the step's title and
    /// line sit in the same column as every other step's.
    var face: BookingFace? = nil
    /// The step that is the news: the larger marker and title.
    var leads = false
    /// The step as a way somewhere (``opens(_:)``): the whole row taps, with
    /// a chevron on its trailing edge.
    var action: (() -> Void)? = nil
    let content: Content

    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var column: CGFloat = BookingTimelineMetrics.column
    @ScaledMetric(relativeTo: .body) private var leadSize: CGFloat = BookingTimelineMetrics.leadMarker
    @ScaledMetric(relativeTo: .body) private var stepSize: CGFloat = BookingTimelineMetrics.stepMarker
    @State private var arrived = false

    public init(
        systemImage: String,
        emphasized: Bool = false,
        requestSent: Bool = false,
        continues: Bool,
        ringed: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.systemImage = systemImage
        self.emphasized = emphasized
        self.requestSent = requestSent
        self.continues = continues
        self.ringed = ringed
        self.content = content()
    }

    private var iconSize: CGFloat { leads ? leadSize : stepSize }

    public var body: some View {
        if let action {
            // The whole step, marker and words, is the one target, as an
            // About row is.
            Button(action: action) {
                row.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
        } else {
            row
        }
    }

    @ViewBuilder private var row: some View {
        let titleLine = BookingTimelineMetrics.lineHeight(leads ? .title3 : .body, dynamicTypeSize)
        // The title's first line and the marker share one centre: whichever
        // is shorter is let down by half the difference.
        let titleInset = max(0, (iconSize - titleLine) / 2)
        let markerInset = max(0, (titleLine - iconSize) / 2)
        HStack(alignment: .top, spacing: SessionsSpacing.md) {
            VStack(spacing: 0) {
                marker
                    .padding(.top, markerInset)
                if continues {
                    rail
                }
            }
            .frame(width: column)
            HStack(alignment: .center, spacing: SessionsSpacing.sm) {
                content
                    .environment(\.timelineTitleLine, titleLine)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if action != nil {
                    // The About row's chevron: this step goes somewhere.
                    Image(systemName: "chevron.right")
                        .font(SessionsTypography.caption.weight(.semibold))
                        .foregroundStyle(Color.sessionsSubduedText)
                        .accessibilityHidden(true)
                }
            }
            .padding(.top, titleInset)
            .padding(.bottom, continues ? SessionsSpacing.xl : 0)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The glyph inside a marker, a step up on the head's larger disc.
    private var glyphFont: Font {
        leads ? SessionsTypography.rowSubtitle.weight(.bold) : SessionsTypography.caption.weight(.semibold)
    }

    /// The step's marker: one outer size per role — a ring or a border is
    /// drawn inside the disc, never round it.
    @ViewBuilder private var marker: some View {
        if let face {
            Avatar(name: face.name, url: face.url, thumbHash: face.thumbHash, size: iconSize)
                .overlay { Circle().strokeBorder(brand.accentColor, lineWidth: 1.5) }
                .accessibilityHidden(true)
        } else if requestSent {
            requestMedallion
        } else if ringed {
            Image(systemName: systemImage)
                .font(glyphFont)
                .foregroundStyle(brand.accentTextColor)
                .frame(width: iconSize, height: iconSize)
                .background(brand.surfacePrimaryBackground, in: brand.radii.roundShape)
                .overlay { brand.radii.roundShape.strokeBorder(brand.accentColor, lineWidth: 1.5) }
                .accessibilityHidden(true)
        } else if upcoming {
            Image(systemName: systemImage)
                .font(glyphFont)
                .foregroundStyle(brand.surfacePrimaryTextSubdued)
                .frame(width: iconSize, height: iconSize)
                .background(brand.surfacePrimaryBackground, in: brand.radii.roundShape)
                .overlay { brand.radii.roundShape.strokeBorder(brand.surfacePrimaryTextSubdued.opacity(0.45), lineWidth: 1.5) }
                .accessibilityHidden(true)
        } else {
            Image(systemName: systemImage)
                .font(glyphFont)
                .foregroundStyle(emphasized ? brand.accentOnColor : brand.surfacePrimaryText)
                .frame(width: iconSize, height: iconSize)
                // A done step's disc is a tint of the text colour (the web's
                // `--qui-color-text-a14`), so it reads on any card surface, light
                // or dark, where a tertiary surface fill vanished on the card.
                .background(emphasized ? brand.accentColor : brand.surfacePrimaryText.opacity(0.1), in: brand.radii.roundShape)
                .accessibilityHidden(true)
        }
    }

    /// The rail down to the next step's marker: one width, centred in the
    /// column and meeting both markers. Out of a step that's done it starts
    /// in the accent and fades into the timeline's grey by the time it
    /// leaves the row, the web booked card's rail.
    private var rail: some View {
        let accented = emphasized || requestSent || face != nil
        return Rectangle()
            .fill(LinearGradient(
                stops: [
                    .init(color: accented ? (requestSent ? brand.accentColor.opacity(0.45) : brand.accentColor) : brand.surfacePrimaryBorder, location: 0),
                    .init(color: brand.surfacePrimaryBorder, location: 0.85),
                ],
                startPoint: .top, endPoint: .bottom
            ))
            .frame(width: BookingTimelineMetrics.railWidth)
            .frame(maxHeight: .infinity)
            .accessibilityHidden(true)
    }

    /// The medallion as a person's face rather than a glyph.
    func face(_ face: BookingFace?) -> Self {
        var step = self
        step.face = face
        return step
    }

    /// The step still ahead that asks nothing yet: an outlined marker.
    func upcoming(_ upcoming: Bool) -> Self {
        var step = self
        step.upcoming = upcoming
        return step
    }

    /// The step that is the news, leading the timeline: the larger marker,
    /// and a section-sized title (`sectionTitle`) the marker centres on.
    public func lead() -> Self {
        lead(true)
    }

    /// The step as a way to do what it names: the whole row taps, a
    /// trailing chevron says so, and `action` runs — the same as the sheet's
    /// primary button, so the step and the bar never disagree. Nil keeps the
    /// step a status row.
    public func opens(_ action: (() -> Void)?) -> Self {
        var step = self
        step.action = action
        return step
    }

    /// ``lead()`` when `leads` holds; a plain step otherwise.
    func lead(_ leads: Bool) -> Self {
        var step = self
        step.leads = leads
        return step
    }

    /// The send mark drifts up and over into place as the medallion rises:
    /// the check's arrival, without its flourish.
    private var requestMedallion: some View {
        let shown = arrived || reduceMotion
        return Image(systemName: systemImage)
            .font(glyphFont)
            .foregroundStyle(brand.accentTextColor)
            .offset(x: shown ? 0 : -3, y: shown ? 0 : 3)
            .opacity(shown ? 1 : 0)
            .frame(width: iconSize, height: iconSize)
            .background(brand.accentColor.opacity(0.16), in: brand.radii.roundShape)
            .overlay { brand.radii.roundShape.strokeBorder(brand.accentColor.opacity(0.28), lineWidth: 1) }
            .scaleEffect(shown ? 1 : 0.88)
            .opacity(shown ? 1 : 0)
            .accessibilityHidden(true)
            .onAppear {
                guard !arrived else { return }
                withAnimation(.smooth(duration: 0.42).delay(0.1)) { arrived = true }
            }
    }
}

/// The timeline's one geometry, shared by every step: the marker's size, the
/// rail's width, and the height of the title line the marker centres on.
public enum BookingTimelineMetrics {
    /// The leading column every marker centres in (the web's 2.5rem), at the
    /// default text size (each size here scales with it).
    public static let column: CGFloat = 40
    /// The head's marker, the step that is the news (the web's 2.25rem).
    public static let leadMarker: CGFloat = 36
    /// Every other step's marker, whatever its kind (the web's 1.75rem).
    public static let stepMarker: CGFloat = 28
    /// The rail, from every marker to the next.
    public static let railWidth: CGFloat = 2

    /// The text style of a step's first line.
    enum TitleStyle: Sendable {
        /// `rowTitleStrong`: every step under the head.
        case body
        /// `sectionTitle`: the head.
        case title3
    }

    /// The line height of `style` at `size`: what SwiftUI lays a line of
    /// that text out in, so the marker can centre on the first line.
    static func lineHeight(_ style: TitleStyle, _ size: DynamicTypeSize) -> CGFloat {
        #if canImport(UIKit)
        let textStyle: UIFont.TextStyle = style == .title3 ? .title3 : .body
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
        return UIFont.preferredFont(forTextStyle: textStyle, compatibleWith: traits).lineHeight
        #else
        return style == .title3 ? 25 : 22
        #endif
    }
}

extension EnvironmentValues {
    /// The height of the enclosing timeline step's title line, for the
    /// buttons beside it to centre on (``SwiftUI/View/timelineHeadingAccessory()``).
    @Entry var timelineTitleLine: CGFloat = 22
}

extension View {
    /// A timeline step's heading button (a ⋯, a QR): centred on the title's
    /// first line — and so on the step's marker — taking only that line's
    /// height, so its 44pt target never pushes the title or the lines under
    /// it down.
    public func timelineHeadingAccessory() -> some View {
        modifier(TimelineHeadingAccessory())
    }
}

private struct TimelineHeadingAccessory: ViewModifier {
    @Environment(\.timelineTitleLine) private var line

    func body(content: Content) -> some View {
        content.frame(height: line)
    }
}

/// "What happens next", a step a row — the web's `WhatHappensNext`.
public struct BookingTimelineView: View {
    let rows: [BookingTimelineRow]
    /// Where the check-in is: its address and a small map under that step,
    /// the step the buyer acts on.
    var place: SessionPlace? = nil
    /// Drawn under steps already done (the booked card's "You're booked"
    /// and "Paid"): the check-in rings in the accent rather than filling,
    /// so the filled check at the head stays the one piece of news.
    var ringsCheckIn = false
    /// The booking whose check-in code the check-in step carries, as a ticket
    /// stub under its time (``CheckInStub``).
    var checkInCode: BookingManagementModel? = nil
    /// The booking whose tickets the door step lists as stubs
    /// (``TicketStubList``): the booked page's own booking, or, on the
    /// booking sheet's confirmation, the viewer's booking just made — never
    /// a guest's, whose order is its own.
    var tickets: BookingManagementModel? = nil
    /// Tickets just bought and still being read: their stubs' footprint.
    var pendingTickets = 0
    /// The reminder step's Turn on: the system's prompt, nothing before it.
    var turnOnReminders: (() -> Void)? = nil
    /// The first row's place in a just-booked page's arrival
    /// (``SwiftUI/View/bookingAssemblyStep(_:settles:)``), each row after it
    /// the next; the steps above take the places before it.
    var assemblyOrder = 2

    @Environment(\.openURL) private var openURL
    @Environment(\.brandTheme) private var brand

    public init(rows: [BookingTimelineRow]) {
        self.rows = rows
    }

    init(
        rows: [BookingTimelineRow],
        place: SessionPlace?,
        ringsCheckIn: Bool = false,
        checkInCode: BookingManagementModel? = nil,
        tickets: BookingManagementModel? = nil,
        pendingTickets: Int = 0,
        turnOnReminders: (() -> Void)? = nil,
        assemblyOrder: Int = 2
    ) {
        self.rows = rows
        self.place = place
        self.ringsCheckIn = ringsCheckIn
        self.checkInCode = checkInCode
        self.tickets = tickets
        self.pendingTickets = pendingTickets
        self.turnOnReminders = turnOnReminders
        self.assemblyOrder = assemblyOrder
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                BookingTimelineStep(
                    systemImage: row.systemImage,
                    emphasized: row.kind == .checkIn && !ringsCheckIn,
                    continues: index < rows.count - 1,
                    ringed: row.kind == .checkIn && ringsCheckIn
                ) {
                    VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: SessionsSpacing.xs) {
                    VStack(alignment: .leading, spacing: 2) {
                        if row.timeBesideTitle {
                            HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
                                title(row)
                                if let time = row.time {
                                    Text(time)
                                        .font(SessionsTypography.rowSubtitle)
                                        .foregroundStyle(Color.sessionsSubduedText)
                                }
                            }
                        } else {
                            title(row)
                            if let time = row.time {
                                Text(time)
                                    .font(SessionsTypography.rowSubtitle)
                                    .foregroundStyle(Color.sessionsSubduedText)
                            }
                        }
                        if let detail = row.detail {
                            Text(detail)
                                .font(SessionsTypography.rowSubtitle)
                                .foregroundStyle(Color.sessionsSubduedText)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    // The check-in step's heading buttons: the code as a QR
                    // button when there's no spot for a stub to show, and a ⋯
                    // with what can be done at the door — the web's
                    // `CheckInRowActions`.
                    if row.kind == .checkIn, let checkInCode, checkInCode.doorAction != nil {
                        CheckInRowButtons(model: checkInCode)
                            .timelineHeadingAccessory()
                    }
                    // Only this asks the system for notifications: nothing
                    // pops up over the booking on its own.
                    // A quiet outlined pill, never a filled one: the step is
                    // an offer beside the booking, not its next action
                    // (Android's `TurnOnRemindersButton`).
                    if row.offersReminder, let turnOnReminders {
                        Button(action: turnOnReminders) {
                            Text(L10n.string("booking.next.turnOn"))
                                .font(SessionsTypography.rowSubtitle.weight(.semibold))
                                .foregroundStyle(brand.accentTextColor)
                                .padding(.horizontal, SessionsSpacing.md)
                                .frame(minHeight: 32)
                                .overlay(Capsule().strokeBorder(brand.accentTextColor, lineWidth: 1))
                                // The pill is drawn 32pt tall; its target is 44.
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .timelineHeadingAccessory()
                    }
                    }
                    // With a spot, the code is a ticket stub under the step,
                    // the spot on it; a bare code is the heading's button.
                    if row.kind == .checkIn, let checkInCode, checkInCode.doorAction == .checkIn, checkInCode.booking?.spotLabel != nil {
                        CheckInStub(model: checkInCode)
                            .sessionsPeek(isEnabled: checkInCode.checkInURL() != nil) {
                                Button {
                                    checkInCode.sheet = .checkIn
                                } label: {
                                    Label(L10n.string(checkInCode.hasGuestCodes ? "checkIn.menuPlural" : "checkIn.menu"), systemImage: "qrcode")
                                }
                            } preview: {
                                if let url = checkInCode.checkInURL() {
                                    CheckInCodePeek(model: checkInCode, url: url)
                                }
                            }
                            .padding(.top, SessionsSpacing.md)
                    }
                    // A ticket order's tickets, a stub each: what the buyer
                    // holds up at the door, each opening that ticket.
                    if row.kind == .checkIn, let tickets,
                       TicketStubList.shows(tickets) || TicketStubList.holdsPlace(tickets, pending: pendingTickets) {
                        TicketStubList(model: tickets, pending: pendingTickets)
                            .padding(.top, SessionsSpacing.md)
                    }
                    if row.kind == .checkIn, let place {
                        CheckInPlaceCard(place: place)
                            .modifier(CheckInPlacePeekModifier(place: place))
                            .padding(.top, SessionsSpacing.md)
                    }
                    }
                }
                // Free cancellation closing is ahead and asks nothing yet:
                // an outlined marker, a quieter title. So is a reminder not
                // yet turned on.
                .upcoming(row.kind == .freeCancellation || row.offersReminder)
                .transition(.sessionsCollapse)
                .bookingAssemblyStep(assemblyOrder + index)
            }
        }
        .sessionsAnimation(value: rows)
    }

    /// A step's title: full strength for what's done and the door, a step
    /// quieter for what is only still to come — the web's future row.
    private func title(_ row: BookingTimelineRow) -> some View {
        let quiet = row.kind == .freeCancellation || row.offersReminder
        return Text(row.title)
            .font(quiet ? SessionsTypography.rowTitle : SessionsTypography.rowTitleStrong)
            .foregroundStyle(quiet ? Color.sessionsSubduedText : Color.primary)
    }
}

// MARK: - Confirmation code

/// The booking's confirmation code on a chip of its own — "CONFIRMATION"
/// over the monospaced code, and a copy button that says "Copied" — the
/// web's `ConfirmationCodeChip`. The buyer reads it out at the desk or copies
/// it down, so it isn't one more fact in a line.
public struct ConfirmationCodeChip: View {
    let code: String

    @Environment(\.brandTheme) private var brand
    @Environment(\.toastCenter) private var toasts

    public init(code: String) {
        self.code = code
    }

    public var body: some View {
        // The button's 44pt frame carries its own breathing room.
        HStack(alignment: .center, spacing: SessionsSpacing.xs) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.string("booking.confirmationCode.eyebrow"))
                    .font(SessionsTypography.captionSmall.weight(.semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(Color.sessionsSubduedText)
                Text(code)
                    .font(SessionsTypography.rowTitleStrong.monospaced())
                    .textSelection(.enabled)
                    // Read out a character at a time, as the buyer would
                    // at the desk, not as a word.
                    .speechSpellsOutCharacters()
            }
            // With the copy button's 44pt, the chip's own sm inset.
            .padding(.vertical, SessionsSpacing.xs)
            .accessibilityElement(children: .combine)
            #if canImport(UIKit)
            Button {
                UIPasteboard.general.string = code
                Haptics.notify(.success)
                toasts.show(L10n.string("booking.confirmationCode.copied"))
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(SessionsTypography.rowSubtitle)
                    // The full 44pt target, drawn inside the chip's own
                    // padding so the chip keeps its size.
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(brand.surfacePrimaryTextSubdued)
            .accessibilityLabel(L10n.string("booking.confirmationCode.copy"))
            #endif
        }
        .padding(.leading, SessionsSpacing.md)
        .padding(.trailing, SessionsSpacing.xs)
        .padding(.vertical, SessionsSpacing.xs)
        .background(brand.surfaceTertiaryBackground, in: RoundedRectangle(cornerRadius: brand.radii.md, style: .continuous))
    }
}

// MARK: - Hero

/// The top of a sheet about one thing — the booked class, a product: its
/// image full-bleed, aspect-filled, under a scrim that fades into the sheet's
/// own surface so the words on it (`overlay`) read in either scheme. With no
/// image, the brand's card surface takes its place, so it is never an empty
/// box. It grows past `height` when the words need it (large Dynamic Type).
/// The web's booked-sheet and product-sheet hero.
struct SheetHero<Overlay: View>: View {
    let url: URL?
    let height: CGFloat
    /// Darkens the photo's top edge, for white controls in the bar over it
    /// (the booked confirmation's Done) and the status bar.
    var topScrim = false
    let overlay: Overlay

    @Environment(\.brandTheme) private var brand

    init(url: URL?, height: CGFloat, topScrim: Bool = false, @ViewBuilder overlay: () -> Overlay) {
        self.url = url
        self.height = height
        self.topScrim = topScrim
        self.overlay = overlay()
    }

    var body: some View {
        overlay
            .frame(maxWidth: .infinity, minHeight: height, alignment: .bottomLeading)
            .background {
                ZStack {
                    brand.surfacePrimaryBackground
                    if let url {
                        AsyncImage(url: url, transaction: Transaction(animation: SessionsMotion.swap)) { phase in
                            if case .success(let image) = phase {
                                image
                                    .resizable()
                                    .scaledToFill()
                                    .transition(.opacity)
                            } else {
                                Color.clear
                            }
                        }
                        // The image fills the box the words set; it never
                        // sizes it.
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                        .clipped()
                        if topScrim {
                            LinearGradient(
                                stops: [
                                    .init(color: .black.opacity(0.55), location: 0),
                                    .init(color: .black.opacity(0), location: 0.45),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        }
                    }
                    LinearGradient(
                        stops: [
                            .init(color: brand.surfaceSecondaryBackground.opacity(0), location: 0.3),
                            .init(color: brand.surfaceSecondaryBackground.opacity(0.85), location: 0.8),
                            .init(color: brand.surfaceSecondaryBackground, location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .accessibilityHidden(true)
            }
            .clipped()
    }
}

// MARK: - About this class

/// "About this class", who runs it with their photo and how long it is
/// ("Lucy Hua · 50 minutes"), and a chevron: the booked confirmation's way
/// back to the session, which is already beneath the sheet. The web's
/// `AboutThisSessionRow`. A bought product's "About this pass" draws the
/// same row, with the start of its description as the line.
struct BookingAboutRow: View {
    let title: String
    let instructor: BookingInstructor?
    let line: String?
    /// How many lines the line may wrap to; unlimited by default.
    var lineLimit: Int? = nil
    let action: () -> Void

    @Environment(\.brandTheme) private var brand
    @ScaledMetric(relativeTo: .body) private var avatarSize: CGFloat = 44

    var body: some View {
        Button(action: action) {
            HStack(spacing: SessionsSpacing.md) {
                if let instructor {
                    // A person's avatar always shows their photo.
                    Avatar(name: instructor.name, url: instructor.imageURL, size: avatarSize)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(brand.surfacePrimaryText)
                    if let line {
                        Text(line)
                            .font(SessionsTypography.rowSubtitle)
                            .foregroundStyle(Color.sessionsSubduedText)
                            .lineLimit(lineLimit)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(SessionsTypography.caption.weight(.semibold))
                    .foregroundStyle(Color.sessionsSubduedText)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Add to calendar

/// One "Add to calendar" button, a menu of where: Apple Calendar (the .ics)
/// and Google Calendar, from `Session.calendar`. One control rather
/// than two links side by side, which truncated on a phone.
/// Add to calendar as a row of a booking's ⋯ menu: a submenu with each
/// calendar it can go to. Nothing when there is no calendar link.
public struct AddToCalendarMenuItems: View {
    let calendarURL: URL?
    let googleCalendarURL: URL?

    @Environment(\.openURL) private var openURL

    public init(calendarURL: URL?, googleCalendarURL: URL?) {
        self.calendarURL = calendarURL
        self.googleCalendarURL = googleCalendarURL
    }

    public var body: some View {
        if calendarURL != nil || googleCalendarURL != nil {
            Menu {
                if let url = calendarURL {
                    Button { openURL(url) } label: {
                        Label(L10n.string("session.calendar.apple"), systemImage: "calendar")
                    }
                }
                if let url = googleCalendarURL {
                    Button { openURL(url) } label: {
                        Label(L10n.string("session.calendar.google"), systemImage: "globe")
                    }
                }
            } label: {
                Label(L10n.string("session.calendar.add"), systemImage: "calendar.badge.plus")
            }
        }
    }
}

public struct AddToCalendarMenu: View {
    let calendarURL: URL?
    let googleCalendarURL: URL?

    @Environment(\.brandTheme) private var brand
    @Environment(\.openURL) private var openURL

    public init(calendarURL: URL?, googleCalendarURL: URL?) {
        self.calendarURL = calendarURL
        self.googleCalendarURL = googleCalendarURL
    }

    public var body: some View {
        if calendarURL != nil || googleCalendarURL != nil {
            Menu {
                if let url = calendarURL {
                    Button {
                        openURL(url)
                    } label: {
                        Label(L10n.string("session.calendar.apple"), systemImage: "calendar")
                    }
                }
                if let url = googleCalendarURL {
                    Button {
                        openURL(url)
                    } label: {
                        Label(L10n.string("session.calendar.google"), systemImage: "globe")
                    }
                }
            } label: {
                Self.label
                    .foregroundStyle(brand.surfacePrimaryText)
            }
            // The web's default button: a neutral surface, never the accent —
            // the booking's strong colour is for the booking itself.
            .buttonStyle(.bordered)
            .controlSize(.large)
            .tint(brand.surfacePrimaryText)
        }
    }

    /// The button's face, on its own for the booked card's skeleton.
    static var label: some View {
        Label(L10n.string("session.calendar.add"), systemImage: "calendar.badge.plus")
            .font(SessionsTypography.rowTitleStrong)
    }

    /// The button as the loading card draws it: the same face and size.
    public static var placeholder: some View {
        Button {} label: { label }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .skeleton()
    }
}

// MARK: - Sheet sizing

extension View {
    /// Sizes the sheet this scroll view sits in to its content — the scroll
    /// content plus the bars above and below it — rather than leaving a
    /// half-empty sheet; a page too tall for that stops at the system's
    /// largest. Apply it to the `ScrollView` itself. A field's keyboard can
    /// lift it, and it doesn't drop back under the buyer's thumb when that
    /// goes; it shrinks only when the content itself does — a card's fields
    /// giving way to a pass — so checkout never keeps an empty middle.
    func sheetFitsContent(_ enabled: Bool = true) -> some View {
        modifier(SheetFitsContent(enabled: enabled))
    }
}

private struct SheetFitsContent: ViewModifier {
    let enabled: Bool
    /// The detent; 0 until the first measure, while the sheet is large.
    @State private var height: CGFloat = 0
    /// How much of the scroll insets the detent leaves out: the home
    /// indicator's safe area, which the bottom inset counts. Fitting to the
    /// insets alone left ~34pt of empty sheet above checkout's pay bar. Read
    /// once from a settled layout (the detent less the scroll frame, against
    /// the insets) and then kept: mid-animation or under a keyboard that
    /// difference is no safe area at all.
    @State private var outside: CGFloat?
    /// When the sheet came up. Its first measures run before its bars and
    /// insets settle, so for a moment it fits whatever it measures, either way.
    @State private var appeared: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Measure: Equatable {
        var content: CGFloat
        var container: CGFloat
        var insets: CGFloat
    }

    func body(content: Content) -> some View {
        if enabled {
            content
                .onScrollGeometryChange(for: Measure.self) { geometry in
                    Measure(
                        content: geometry.contentSize.height.rounded(.up),
                        container: geometry.containerSize.height.rounded(),
                        insets: (geometry.contentInsets.top + geometry.contentInsets.bottom).rounded(.up)
                    )
                } action: { old, measured in
                    var learned = false
                    if outside == nil, height > 0, measured.container > 0, measured.container < height {
                        let candidate = measured.insets - (height - measured.container)
                        if (0...60).contains(candidate) {
                            outside = candidate
                            learned = true
                        }
                    }
                    let target = measured.content + measured.insets - (outside ?? 0)
                    // Grows with anything; drops only when the content shrank,
                    // while it settles or once the safe area is known — never
                    // when only a keyboard went.
                    let settling = appeared.map { Date.now.timeIntervalSince($0) < 0.8 } ?? true
                    if target > height + 0.5 || measured.content < old.content - 1 || ((settling || learned) && abs(target - height) > 0.5) {
                        // Once it has come up, it grows and shrinks with what
                        // opens in it — buying a pass, a card's form, a long
                        // list of passes — on the same curve its content
                        // moves on, rather than jumping to fit.
                        if settling || height == 0 || reduceMotion {
                            height = target
                        } else {
                            withAnimation(SessionsMotion.reveal) { height = target }
                        }
                    }
                }
                .onAppear { if appeared == nil { appeared = .now } }
                .presentationDetents(height > 0 ? [.height(height)] : [.large])
        } else {
            content
        }
    }
}

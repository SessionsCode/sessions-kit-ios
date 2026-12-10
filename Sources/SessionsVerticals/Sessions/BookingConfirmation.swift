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

    public var id: String { kind.rawValue }

    var systemImage: String {
        switch kind {
        case .confirmation: return "envelope"
        case .freeCancellation: return "arrow.uturn.backward"
        case .checkIn: return "door.left.hand.open"
        }
    }

    var timeBesideTitle: Bool { kind == .confirmation }
}

/// The rows the booking sheet's confirmation and the session page's status
/// card list, in the web's order and on the web's conditions, so every buyer
/// app makes the same decision:
///
/// 1. "Confirmation sent · Today" — only right after booking.
/// 2. "Free cancellation closes" — only while `freeCancellationUntil` is
///    still ahead.
/// 3. "Check in at <place>" ("Check in" with no place; "Show your tickets
///    at the door of <place>" for a performance) at the session's start —
///    only while the session is still ahead.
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
                detail: nil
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

/// One step of a timeline: a round icon in the leading column, joined to the
/// next step by a rail, and the step's content beside it. `emphasized` fills
/// the icon with the accent, for the step that is the news ("You're in!").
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
    /// A person's step (a guest booked on a booking of their own): their
    /// face is the medallion, ringed in the accent, so the step's title and
    /// line sit in the same column as every other step's.
    var face: BookingFace? = nil
    let content: Content

    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 32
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

    public var body: some View {
        HStack(alignment: .top, spacing: SessionsSpacing.md) {
            VStack(spacing: 0) {
                if let face {
                    Avatar(name: face.name, url: face.url, thumbHash: face.thumbHash, size: iconSize)
                        .overlay { Circle().strokeBorder(brand.accentColor, lineWidth: 2) }
                        .accessibilityHidden(true)
                } else if requestSent {
                    requestMedallion
                } else if ringed {
                    Image(systemName: systemImage)
                        .font(SessionsTypography.caption.weight(.semibold))
                        .foregroundStyle(brand.accentTextColor)
                        .frame(width: iconSize, height: iconSize)
                        .background(brand.surfaceTertiaryBackground, in: brand.radii.roundShape)
                        .overlay { brand.radii.roundShape.strokeBorder(brand.accentColor, lineWidth: 1.5) }
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: systemImage)
                        .font(SessionsTypography.caption.weight(.semibold))
                        .foregroundStyle(emphasized ? brand.accentOnColor : brand.surfacePrimaryTextSubdued)
                        .frame(width: iconSize, height: iconSize)
                        .background(emphasized ? brand.accentColor : brand.surfaceTertiaryBackground, in: brand.radii.roundShape)
                        .overlay {
                            if !emphasized {
                                brand.radii.roundShape.strokeBorder(brand.surfacePrimaryBorder, lineWidth: 1)
                            }
                        }
                        .accessibilityHidden(true)
                }
                if continues {
                    if emphasized || requestSent {
                        // The step that's done hands off down the rail: the
                        // accent fading into the timeline's grey by the time it
                        // leaves the row, the web booked card's rail.
                        UnevenRoundedRectangle(topLeadingRadius: 1.5, topTrailingRadius: 1.5)
                            .fill(LinearGradient(
                                stops: [
                                    .init(color: requestSent ? brand.accentColor.opacity(0.45) : brand.accentColor, location: 0),
                                    .init(color: brand.surfacePrimaryBorder, location: 0.85),
                                ],
                                startPoint: .top, endPoint: .bottom
                            ))
                            .frame(width: 3)
                            .frame(maxHeight: .infinity)
                            .padding(.top, SessionsSpacing.xs)
                            .accessibilityHidden(true)
                    } else {
                        Rectangle()
                            .fill(brand.surfacePrimaryBorder)
                            .frame(width: 2)
                            .frame(maxHeight: .infinity)
                            .padding(.vertical, SessionsSpacing.xs)
                            .accessibilityHidden(true)
                    }
                }
            }
            .frame(width: iconSize)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, continues ? SessionsSpacing.lg : 0)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The medallion as a person's face rather than a glyph.
    func face(_ face: BookingFace?) -> Self {
        var step = self
        step.face = face
        return step
    }

    /// The send mark drifts up and over into place as the medallion rises:
    /// the check's arrival, without its flourish.
    private var requestMedallion: some View {
        let shown = arrived || reduceMotion
        return Image(systemName: systemImage)
            .font(SessionsTypography.caption.weight(.semibold))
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

    @Environment(\.openURL) private var openURL

    public init(rows: [BookingTimelineRow]) {
        self.rows = rows
    }

    init(rows: [BookingTimelineRow], place: SessionPlace?, ringsCheckIn: Bool = false, checkInCode: BookingManagementModel? = nil) {
        self.rows = rows
        self.place = place
        self.ringsCheckIn = ringsCheckIn
        self.checkInCode = checkInCode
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
                                Text(row.title).font(SessionsTypography.rowTitleStrong)
                                if let time = row.time {
                                    Text(time)
                                        .font(SessionsTypography.caption)
                                        .foregroundStyle(Color.sessionsSubduedText)
                                }
                            }
                        } else {
                            Text(row.title).font(SessionsTypography.rowTitleStrong)
                            if let time = row.time {
                                Text(time)
                                    .font(SessionsTypography.caption)
                                    .foregroundStyle(Color.sessionsSubduedText)
                            }
                        }
                        if let detail = row.detail {
                            Text(detail)
                                .font(SessionsTypography.caption)
                                .foregroundStyle(Color.sessionsSubduedText)
                        }
                    }
                    // Level with the round icon's middle.
                    .padding(.top, SessionsSpacing.xs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    // The check-in step's heading buttons: the code as a QR
                    // button when there's no spot for a stub to show, and a ⋯
                    // with what can be done at the door — the web's
                    // `CheckInRowActions`.
                    if row.kind == .checkIn, let checkInCode, checkInCode.doorAction != nil {
                        CheckInRowButtons(model: checkInCode)
                            // The 44pt targets centred on the medallion.
                            .padding(.top, -6)
                    }
                    }
                    // With a spot, the code is a ticket stub under the step,
                    // the spot on it; a bare code is the heading's button.
                    if row.kind == .checkIn, let checkInCode, checkInCode.doorAction == .checkIn, checkInCode.booking?.spotLabel != nil {
                        CheckInStub(model: checkInCode)
                            .padding(.top, SessionsSpacing.sm)
                    }
                    if row.kind == .checkIn, let place {
                        CheckInPlaceCard(place: place)
                            .padding(.top, SessionsSpacing.sm)
                    }
                    }
                }
                .transition(.sessionsCollapse)
            }
        }
        .sessionsAnimation(value: rows)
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

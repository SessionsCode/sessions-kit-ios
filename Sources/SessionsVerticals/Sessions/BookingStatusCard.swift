import SwiftUI
import UIKit
import SessionsDesignSystem
import SessionsModels

/// The viewer's own place on a session's page — the web's
/// `RegistrationStatusCardArea`, shared by the Go and white-label apps so the
/// two draw one decision: a status badge, the booked-on line, calendar links,
/// Accept for an offered spot, and an overflow menu that offers Invite a
/// guest and trails with the cancel. The web's menu leads with View, its
/// account booking page; in the apps the session page *is* the booking's
/// page, so there is no View — the reader is already there — and never a
/// hand-off of that session-gated page to Safari, which has no session.
///
/// With a `management` model the card also carries the booking's own actions:
/// the door button (check-in code or tickets) beside the menu, Update,
/// Reschedule and Change spot first in the menu, and the attendance answer.
///
/// The card never cancels on tap: `onCancel` should set a
/// `ConfirmationRequest` (see ``CancellationNotice``).
public struct BookingStatusCard: View {
    public enum Status: Sendable, Hashable {
        case confirmed
        case waitlisted(position: Int?)
        case offered
        case cancelled
    }

    private let status: Status
    private let bookedOn: Date?
    private let calendarURL: URL?
    private let googleCalendarURL: URL?
    private let canInviteGuest: Bool
    private let isWorking: Bool
    private let onInviteGuest: () -> Void
    private let onAcceptOffer: () -> Void
    private let onCancel: () -> Void
    private let management: BookingManagementModel?
    /// Drawn from a bookings row before the booking has loaded: the status
    /// is real, and the booked-on line and calendar links the loaded card
    /// adds hold their places, so nothing under the card moves when it lands.
    private let isPreview: Bool
    /// The booking's confirmation code, on its chip under the booked-on line.
    private let confirmationCode: String?
    /// What is still to come — free cancellation closing, the check-in —
    /// as the web's reopened sheet lists it.
    private let timeline: [BookingTimelineRow]
    /// What cancelling does to the payment, under the menu's Cancel: "Past
    /// the refund cutoff — no refund" — said before the confirmation opens.
    private let cancelDetail: String?
    /// The check-in's place, for its address and map in the timeline.
    var checkInPlace: SessionPlace? = nil
    /// What paid, as the booked step's payment card with the confirmation
    /// code, its receipt under the card's ⋯ (``BookedPaymentChip``).
    var payment: BookingPaymentLine? = nil
    /// The places the viewer booked for others: a step each under their
    /// own: one "Added" step, a row per guest (``BookedGuestsStep``).
    var guests: [BookedGuest] = []
    /// The guests' places are a show's seats rather than a class's spots.
    var guestsSaySeats = false
    /// A guest's booking changed from its own sheet: the page rereads.
    var onGuestChanged: @MainActor () -> Void = {}

    public init(
        status: Status,
        bookedOn: Date?,
        calendarURL: URL?,
        googleCalendarURL: URL?,
        canInviteGuest: Bool,
        isWorking: Bool,
        onInviteGuest: @escaping () -> Void,
        onAcceptOffer: @escaping () -> Void,
        onCancel: @escaping () -> Void,
        management: BookingManagementModel? = nil,
        isPreview: Bool = false,
        confirmationCode: String? = nil,
        timeline: [BookingTimelineRow] = [],
        cancelDetail: String? = nil
    ) {
        self.status = status
        self.bookedOn = bookedOn
        self.calendarURL = calendarURL
        self.googleCalendarURL = googleCalendarURL
        self.canInviteGuest = canInviteGuest
        self.isWorking = isWorking
        self.onInviteGuest = onInviteGuest
        self.onAcceptOffer = onAcceptOffer
        self.onCancel = onCancel
        self.management = management
        self.isPreview = isPreview
        self.confirmationCode = confirmationCode
        self.timeline = timeline
        self.cancelDetail = cancelDetail
    }

    @Environment(\.brandTheme) private var brand

    public var body: some View {
        card
            // The guests' door codes ride on the viewer's booking, so its
            // check-in stub and code sheet offer theirs too.
            .onChange(of: GuestCodesKey(bookingId: management?.bookingId, guests: guests), initial: true) { _, key in
                management?.guestCodes = key.guests.map {
                    GuestCheckInCode(bookingId: $0.bookingId, name: $0.name, isNamed: $0.isNamed, spotLabel: $0.spotLabel)
                }
            }
    }

    private struct GuestCodesKey: Equatable {
        let bookingId: ID?
        let guests: [BookedGuest]
    }

    private var card: some View {
        SessionsCard {
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                if status == .confirmed {
                    bookedTimeline
                } else {
                    HStack(alignment: .center, spacing: SessionsSpacing.sm) {
                        // A waitlist or an offer keeps its tag.
                        StatusBadge(label, tone: tone)
                        Spacer()
                        trailingActions
                    }
                }

                if let management {
                    BookingAttendanceRow(model: management)
                        .padding(.top, SessionsSpacing.xs)
                    BookingReviewPrompt(model: management)
                }

                if status == .offered {
                    Button(action: onAcceptOffer) {
                        Text(L10n.string("bookingCard.acceptOffer"))
                    }
                    .buttonStyle(.sessions(.primary, isLoading: isWorking))
                    .disabled(isWorking)
                    .padding(.top, SessionsSpacing.xs)
                    .transition(.sessionsCollapse)
                }
            }
            .sessionsAnimation(value: status)
            .sessionsAnimation(value: confirmationCode)
            .sessionsAnimation(value: timeline)
            .sessionsAnimation(value: management?.promptsReview)
        }
    }

    /// Whether the timeline under the booked step has a check-in step to
    /// carry the door's code or tickets — a stub with the spot, or the
    /// step's own QR button and ⋯.
    private var checkInStepCarriesCode: Bool {
        status == .confirmed && !isPreview
            && management?.doorAction != nil
            && timeline.contains { $0.kind == .checkIn }
    }

    /// The door button and the ⋯ menu, at the card's top trailing edge. The
    /// code or tickets are the check-in step's own when the timeline has
    /// one; the button stays only when no such step can carry them.
    @ViewBuilder private var trailingActions: some View {
        if let management, status != .cancelled, !checkInStepCarriesCode {
            BookingDoorButton(model: management)
        }
        if status != .cancelled {
            menu
        }
    }

    /// A held place as one timeline, the web booked page's: the filled check
    /// leads ("You're booked", when, and the payment card — what paid and the
    /// code read out at the door), then what is still to come — free
    /// cancellation closing, the door with its code, map and address — every
    /// step's icon in one column, joined by the rail.
    private var bookedTimeline: some View {
        let shown = isPreview ? [] : timeline
        return VStack(alignment: .leading, spacing: 0) {
            BookingTimelineStep(
                systemImage: "checkmark",
                emphasized: true,
                continues: !shown.isEmpty || (!isPreview && !guests.isEmpty)
            ) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .top, spacing: SessionsSpacing.xs) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(label)
                                .font(SessionsTypography.sectionTitle)
                                .foregroundStyle(.primary)
                            if let bookedOn {
                                Text(String(format: L10n.string("bookingCard.bookedOn %@"), bookedOn.formatted(SessionsDateFormat.style().month().day().year())))
                                    .font(SessionsTypography.rowSubtitle)
                                    .foregroundStyle(Color.sessionsSubduedText)
                            } else if isPreview {
                                // The same line, its date still to come.
                                Text(String(format: L10n.string("bookingCard.bookedOn %@"), Date.now.formatted(SessionsDateFormat.style().month().day().year())))
                                    .font(SessionsTypography.rowSubtitle)
                                    .skeleton()
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        HStack(spacing: 0) {
                            trailingActions
                        }
                        .timelineHeadingAccessory()
                    }
                    // The whole width under the title, past the buttons:
                    // what paid and the code, on one card with its own ⋯.
                    if !isPreview, (payment?.lines.isEmpty == false || confirmationCode != nil) {
                        BookedPaymentChip(
                            lines: payment?.lines ?? [],
                            code: confirmationCode,
                            receiptLink: payment?.receiptLink,
                            bill: payment?.bill
                        )
                        .padding(.top, SessionsSpacing.md)
                        .transition(.sessionsCollapse)
                    }
                }
            }
            .lead()
            // Each guest's place, as a done step of its own: on the
            // timeline, with its receipt a tap away.
            if !isPreview, !guests.isEmpty {
                BookedGuestsStep(guests: guests, continues: !shown.isEmpty, saysSeats: guestsSaySeats, onChanged: onGuestChanged)
                    .transition(.sessionsCollapse)
            }
            if !shown.isEmpty {
                BookingTimelineView(rows: shown, place: checkInPlace, ringsCheckIn: true, checkInCode: management, tickets: management)
                    .transition(.sessionsCollapse)
            }
        }
    }

    private var menu: some View {
        // The changes (Update first), then what else to do with the booking;
        // the way out trails. Six or more rows draw a line between every
        // group; a shorter menu keeps only the one above Cancel.
        let changeCount = management.map {
            [$0.canUpdate, $0.canReschedule, $0.canChangeSpot].filter { $0 }.count
        } ?? 0
        let calendarCount = status == .confirmed && (calendarURL != nil || googleCalendarURL != nil) ? 1 : 0
        let doCount = (canInviteGuest ? 1 : 0) + (management?.canReview == true ? 1 : 0) + calendarCount
        let divided = changeCount + doCount + 1 >= 6
        return Menu {
            if let management {
                BookingManagementMenuItems(model: management)
            }
            if divided, changeCount > 0, doCount > 0 {
                Divider()
            }
            if canInviteGuest {
                Button(action: onInviteGuest) {
                    Label(L10n.string("bookingCard.inviteGuest"), systemImage: "person.badge.plus")
                }
            }
            // Add to calendar is something to do with the booking, not the
            // booking itself: a row of its menu rather than a button on the card.
            if status == .confirmed {
                AddToCalendarMenuItems(calendarURL: calendarURL, googleCalendarURL: googleCalendarURL)
            }
            if let management {
                BookingReviewMenuItem(model: management)
            }
            // A business can keep cancelling with its staff
            // (`buyerCancellation: none`): then the menu says who to ask.
            if let booking = management?.booking, booking.cancelsThroughBusiness {
                Divider()
                Text(String(format: L10n.string("bookingCard.cancelThroughBusiness %@"), booking.businessName ?? ""))
            } else {
                Divider()
                // The card is the booking, so the bare verb; the sheet it
                // opens still says "Cancel booking".
                let cancelTitle = status == .confirmed
                    ? L10n.string("bookingCard.cancel")
                    : CancellationNotice.action(onWaitlist: true)
                if let cancelDetail {
                    // The refund outcome as the menu row's subtitle, so the
                    // buyer reads it before choosing: a menu row draws a
                    // second Text in its label as the subtitle.
                    Button(role: .destructive, action: onCancel) {
                        Text(cancelTitle)
                        Text(cancelDetail)
                        Self.destructiveMenuIcon("xmark.circle")
                    }
                } else {
                    Button(role: .destructive, action: onCancel) {
                        Label {
                            Text(cancelTitle)
                        } icon: {
                            Self.destructiveMenuIcon("xmark.circle")
                        }
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.title3)
                .foregroundStyle(Color.sessionsSubduedText)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(L10n.string("bookingCard.actions"))
        .disabled(isWorking)
    }

    /// A destructive menu row's glyph in the row's own red: the app's accent
    /// tint otherwise wins over the role on a menu's icons, leaving a red
    /// "Cancel" beside a pink glyph. A menu draws a SwiftUI `foregroundStyle`
    /// as the tint, so the colour rides in the image itself.
    static func destructiveMenuIcon(_ systemName: String) -> Image {
        guard let image = UIImage(systemName: systemName)?.withTintColor(.systemRed, renderingMode: .alwaysOriginal) else {
            return Image(systemName: systemName)
        }
        return Image(uiImage: image)
    }

    private var label: String {
        switch status {
        case .confirmed: return L10n.string("bookingCard.status.confirmed")
        case .waitlisted(let position?): return String(format: L10n.string("bookingCard.status.waitlistedAt %lld"), position)
        case .waitlisted(nil): return L10n.string("bookingCard.status.waitlisted")
        case .offered: return L10n.string("bookingCard.status.offered")
        case .cancelled: return L10n.string("bookingCard.status.cancelled")
        }
    }

    private var tone: StatusBadge.Tone {
        switch status {
        case .confirmed: return .positive
        case .waitlisted: return .warning
        case .offered: return .accent
        case .cancelled: return .neutral
        }
    }
}

extension BookingStatusCard {
    /// The check-in step's place: its address and map under that step.
    func checkInPlace(_ place: SessionPlace?) -> BookingStatusCard {
        var card = self
        card.checkInPlace = place
        return card
    }
}

extension BookingStatusCard {
    /// The places the viewer booked for others, a step each. `onChanged`
    /// rereads the page once a guest's booking changed from its own sheet.
    func guests(_ guests: [BookedGuest], saysSeats: Bool = false, onChanged: @escaping @MainActor () -> Void = {}) -> BookingStatusCard {
        var card = self
        card.guests = guests
        card.guestsSaySeats = saysSeats
        card.onGuestChanged = onChanged
        return card
    }
}

/// How the "Added" step and the check-in stub name the viewer's guests:
/// "Goo Bar and Sam Lee", "Goo Bar, Sam Lee and 2 others", "2 guests",
/// "Goo Bar and 2 guests" — the platform's list formatter joining them.
enum BookedGuestNames {
    /// The pieces the list joins: up to three names, else two and "N
    /// others"; the guests never named as one count.
    static func items(_ names: [String?]) -> [String] {
        let named = names.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let unnamed = names.count - named.count
        if named.count > 3 {
            return Array(named.prefix(2)) + [L10n.string("booking.guests.others \(named.count - 2 + unnamed)")]
        }
        return named + (unnamed > 0 ? [L10n.string("booking.guests.count \(unnamed)")] : [])
    }

    /// "Added: Goo Bar and 2 guests".
    static func addedHeading(_ names: [String?], locale: Locale = L10n.locale) -> String {
        L10n.format("booking.guests.added %@", L10n.names(items(names), locale: locale))
    }

    /// The check-in stub's spots, in number order whoever holds them: "4",
    /// "6", "9" — the places without one left out.
    static func sortedSpots(_ labels: [String?]) -> [String] {
        labels.compactMap { $0 }.sorted { a, b in
            switch (Int(a), Int(b)) {
            case let (x?, y?): x < y
            case (.some, nil): true
            case (nil, .some): false
            case (nil, nil): a.localizedStandardCompare(b) == .orderedAscending
            }
        }
    }
}

/// The places the viewer booked for others on a session, as one done step of
/// the booked timeline: a person-add medallion, "Added: Goo Bar and Sam Lee",
/// their spots, and a row per guest booking — their face, name and spot —
/// with its payment card (code and receipt) under it. A row is not a button:
/// pressed and held it offers that guest's own booking's actions
/// (``BookedGuestRow``); their check-in codes stack in the check-in step's
/// card below. Android's `BookedGuestsStep`, the web's `AddedGuestsStep`.
struct BookedGuestsStep: View {
    let guests: [BookedGuest]
    /// Draws the rail on past the step, to the steps still to come.
    let continues: Bool
    /// A show's places are seats, a class's spots, as the page says them.
    var saysSeats = false
    /// A guest's booking changed from its menu's sheets: the page rereads.
    var onChanged: @MainActor () -> Void = {}
    /// The step heads its timeline (booked only for guests, no booked step
    /// above it): the larger accent disc and section-sized title every
    /// timeline's head draws. Under the viewer's own booked step it is a done
    /// step like any other.
    var leads = false

    var body: some View {
        BookingTimelineStep(systemImage: "person.badge.plus", emphasized: leads, continues: continues) {
            VStack(alignment: .leading, spacing: 2) {
                Text(BookedGuestNames.addedHeading(guests.map { $0.isNamed ? $0.name : nil }))
                    .font(leads ? SessionsTypography.sectionTitle : SessionsTypography.rowTitleStrong)
                    .foregroundStyle(.primary)
                if let spots = seatsLabel(guests.compactMap(\.spotLabel), spots: !saysSeats) {
                    Text(spots)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    ForEach(guests) { guest in
                        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                            // Leading its own card, no check-in step below stacks
                            // the guests' codes, so each row's menu offers theirs.
                            BookedGuestRow(guest: guest, saysSeats: saysSeats, offersCode: leads, onChanged: onChanged)
                            if guest.payment?.lines.isEmpty == false || guest.confirmationCode != nil {
                                BookedPaymentChip(
                                    lines: guest.payment?.lines ?? [],
                                    code: guest.confirmationCode,
                                    receiptLink: guest.payment?.receiptLink
                                )
                            }
                        }
                    }
                }
                .padding(.top, SessionsSpacing.md)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .lead(leads)
    }
}

/// One guest's row in the "Added" step: face, name and spot, drawn as plain
/// text rather than a button. Its guest's booking loads with it, so pressed
/// and held it offers only what that booking can still do — Show tickets,
/// Update, Reschedule, Change seat or spot — each opening the same sheet as
/// on the viewer's own booking. With nothing to offer it has no menu at all.
/// Never Cancel: a guest's place is given back from Update. Android's
/// `BookedGuestRow`, the web's `AddedGuestRows`.
private struct BookedGuestRow: View {
    let guest: BookedGuest
    var saysSeats = false
    /// No check-in step on the page stacks the guests' codes (booked only
    /// for others): the menu leads with this guest's own code.
    var offersCode = false
    var onChanged: @MainActor () -> Void = {}

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    /// The guest's own booking, for its menu and the sheets it opens.
    @State private var model: BookingManagementModel?

    var body: some View {
        let face = guest.face(origin: host.webOrigin)
        HStack(spacing: SessionsSpacing.sm) {
            Avatar(name: guest.isNamed ? guest.name : nil, url: face.url, thumbHash: face.thumbHash, size: 28)
            Text(guest.name)
                .font(SessionsTypography.rowTitle)
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer(minLength: SessionsSpacing.sm)
            if let spot = guest.spotLabel.flatMap({ seatsLabel([$0], spots: !saysSeats) }) {
                Text(spot)
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .lineLimit(1)
            }
        }
        .frame(minHeight: 44)
        // The whole row answers a press and hold, the gap between name and
        // spot included, not just its text; the lifted preview keeps the
        // brand's corner.
        .contentShape([.interaction, .contextMenuPreview], RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous))
        .accessibilityElement(children: .combine)
        .modifier(GuestActionsMenu(model: model, offersCode: offersCode))
        .bookingManagementSheets(model)
        .onAppear {
            guard model == nil else { return }
            let model = BookingManagementModel(host: host, bookingId: guest.bookingId, onChanged: onChanged)
            // Their code sheet names them rather than "you".
            model.guestName = guest.name
            self.model = model
        }
    }
}

/// The guest row's press-and-hold menu, attached only once their booking has
/// something to offer, so a hold never opens an empty or stale menu. The
/// order is the booking card's: what's shown at the door leads as the row's
/// View — their tickets, or (``BookedGuestRow/offersCode``) their check-in
/// code — then the Change group: Update, Reschedule, Change seat
/// (``BookingManagementMenuItems``). VoiceOver gets each item as a named
/// action on the row.
private struct GuestActionsMenu: ViewModifier {
    let model: BookingManagementModel?
    var offersCode = false

    func body(content: Content) -> some View {
        let items = model.map { Self.items($0, offersCode: offersCode) } ?? []
        if let model, !items.isEmpty {
            content
                .contextMenu {
                    if let door = Self.door(model, offersCode: offersCode) {
                        Button {
                            model.sheet = door
                        } label: {
                            Label(Self.doorTitle(door), systemImage: door == .tickets && model.booking?.isPerformance == true ? "ticket" : "qrcode")
                        }
                    }
                    BookingManagementMenuItems(model: model)
                }
                .accessibilityActions {
                    ForEach(items, id: \.self) { sheet in
                        Button(Self.title(sheet, model: model)) { model.sheet = sheet }
                    }
                }
        } else {
            content
        }
    }

    /// What the door asks of this guest, when the menu offers it.
    static func door(_ model: BookingManagementModel, offersCode: Bool) -> BookingManagementModel.Sheet? {
        switch model.doorAction {
        case .tickets: .tickets
        case .checkIn where offersCode: .checkIn
        default: nil
        }
    }

    /// Every item, in the menu's order; empty means no menu.
    static func items(_ model: BookingManagementModel, offersCode: Bool) -> [BookingManagementModel.Sheet] {
        [door(model, offersCode: offersCode)].compactMap { $0 }
            + (model.canUpdate ? [.update] : [])
            + (model.canReschedule ? [.reschedule] : [])
            + (model.canChangeSpot ? [.changeSpot] : [])
    }

    private static func doorTitle(_ sheet: BookingManagementModel.Sheet) -> String {
        L10n.string(sheet == .tickets ? "tickets.showTickets" : "checkIn.menu")
    }

    private static func title(_ sheet: BookingManagementModel.Sheet, model: BookingManagementModel) -> String {
        switch sheet {
        case .tickets, .checkIn: doorTitle(sheet)
        case .update: L10n.string("manage.update")
        case .reschedule: L10n.string("manage.reschedule")
        case .changeSpot: L10n.string(model.spotIsSeat ? "manage.changeSeat" : "manage.changeSpot")
        }
    }
}

extension BookingStatusCard {
    /// What paid, as the booked step's payment card.
    func payment(_ line: BookingPaymentLine?) -> BookingStatusCard {
        var card = self
        card.payment = line
        return card
    }
}

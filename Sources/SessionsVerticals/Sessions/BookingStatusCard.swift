import SwiftUI
import UIKit
import SessionsDesignSystem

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
    /// carry the check-in code, as a ticket stub.
    private var checkInStepCarriesCode: Bool {
        status == .confirmed && !isPreview
            && management?.doorAction == .checkIn
            && timeline.contains { $0.kind == .checkIn }
    }

    /// The door button and the ⋯ menu, at the card's top trailing edge. The
    /// check-in code is the check-in step's own when the timeline has one;
    /// the button stays for a ticket order's tickets, and for a code with no
    /// such step to carry it.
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
                continues: !shown.isEmpty
            ) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .top, spacing: SessionsSpacing.xs) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(label)
                                .font(SessionsTypography.rowTitleStrong)
                                .foregroundStyle(.primary)
                                // Level with the medallion's middle.
                                .padding(.top, SessionsSpacing.xs)
                            if let bookedOn {
                                Text(String(format: L10n.string("bookingCard.bookedOn %@"), bookedOn.formatted(.dateTime.month().day().year())))
                                    .font(SessionsTypography.caption)
                                    .foregroundStyle(Color.sessionsSubduedText)
                            } else if isPreview {
                                // The same line, its date still to come.
                                Text(String(format: L10n.string("bookingCard.bookedOn %@"), Date.now.formatted(.dateTime.month().day().year())))
                                    .font(SessionsTypography.caption)
                                    .skeleton()
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        trailingActions
                            // The 44pt targets centred on the medallion.
                            .padding(.top, -6)
                    }
                    // The whole width under the title, past the buttons:
                    // what paid and the code, on one card with its own ⋯.
                    if !isPreview, (payment?.lines.isEmpty == false || confirmationCode != nil) {
                        BookedPaymentChip(
                            lines: payment?.lines ?? [],
                            code: confirmationCode,
                            receiptLink: payment?.receiptLink
                        )
                        .padding(.top, SessionsSpacing.sm)
                        .transition(.sessionsCollapse)
                    }
                }
            }
            if !shown.isEmpty {
                BookingTimelineView(rows: shown, place: checkInPlace, ringsCheckIn: true, checkInCode: management)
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
    /// What paid, as the booked step's payment card.
    func payment(_ line: BookingPaymentLine?) -> BookingStatusCard {
        var card = self
        card.payment = line
        return card
    }
}

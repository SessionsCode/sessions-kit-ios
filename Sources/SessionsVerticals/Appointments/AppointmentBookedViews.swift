import SwiftUI
import SessionsDesignSystem

// The booked appointment in the session sheet's design (the web's
// `AppointmentBookedView`): the status on a tag, who it is with, the booking
// as the first step of "what happens next", and the check-in step carrying
// the place — the class booking flow's own `BookingTimelineView` and
// `CheckInPlaceCard`, so a booked appointment reads like a booked class.

extension BookableActivity {
    /// The details step's lead: the class booking flow's `BookingSummaryCard`
    /// — the practitioner's photo with the business's mark on its corner, the
    /// service, when, and where with whom.
    func summaryCard(when: String) -> BookingSummaryCard<EmptyView> {
        let names = practitioners.map(\.name)
        let with = names.isEmpty
            ? nil
            : L10n.format("booking.summary.with %@", names.formatted(.list(type: .and)))
        let place = [locationName, with].compactMap { $0 }.joined(separator: " · ")
        return BookingSummaryCard(
            title: name,
            when: when,
            place: place.isEmpty ? nil : place,
            staff: practitioners.map { BookingInstructor(name: $0.name, imageURL: $0.imageURL) },
            businessName: businessName,
            businessIconURL: businessIconURL
        )
    }

    /// Where the check-in is, for the timeline's place card.
    var checkInPlace: SessionPlace? {
        guard let locationName else { return nil }
        return SessionPlace(
            name: locationName,
            address: locationAddress,
            latitude: locationLatitude,
            longitude: locationLongitude
        )
    }
}

/// The booked appointment: the date with its status tag, who it is with, then
/// the booking as the first step of "what happens next" — the confirmation,
/// and the check-in with the place's address, map and menu. A request leads with
/// the request-sent medallion, with what comes back after it.
struct AppointmentBookedView: View {
    let activity: BookableActivity
    let slot: BookingSlot?
    let requested: Bool
    /// What paid for it: "$55.00", "10-session pack · 8 left"; nil for free.
    let payment: String?
    /// A guest's Sessions account, offered once they've booked.
    var accountOffer: GuestAccountOffer? = nil

    @Environment(\.brandTheme) private var brand
    @ScaledMetric(relativeTo: .caption) private var chipPhoto: CGFloat = 28
    @State private var landed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    // Side by side while it fits; stacked at large type.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: SessionsSpacing.sm) { when; status }
                        VStack(alignment: .leading, spacing: SessionsSpacing.xs) { when; status }
                    }
                    if !activity.practitioners.isEmpty {
                        practitioners
                    }
                }

                VStack(alignment: .leading, spacing: 0) {
                    BookingTimelineStep(
                        systemImage: requested ? "paperplane.fill" : "checkmark",
                        emphasized: !requested,
                        requestSent: requested,
                        continues: true
                    ) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(requested ? L10n.string("booking.requested.title") : L10n.string("booking.booked.title"))
                                .font(SessionsTypography.sectionTitle)
                                .accessibilityAddTraits(.isHeader)
                            if !requested, let payment {
                                Text(payment)
                                    .font(SessionsTypography.caption)
                                    .foregroundStyle(Color.sessionsSubduedText)
                            }
                        }
                    }
                    .lead()
                    .bookingAssemblyStep(1)
                    if requested {
                        BookingTimelineStep(systemImage: "envelope", continues: false) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.string("booking.next.requestReply"))
                                    .font(SessionsTypography.rowTitleStrong)
                                Text(L10n.string("booking.requested.help"))
                                    .font(SessionsTypography.caption)
                                    .foregroundStyle(Color.sessionsSubduedText)
                            }
                            .accessibilityElement(children: .combine)
                        }
                        .bookingAssemblyStep(2)
                    } else {
                        BookingTimelineView(
                            rows: BookingTimeline.rows(
                                justBooked: true,
                                ticketed: false,
                                freeCancellationUntil: nil,
                                startAt: slot?.startAt,
                                placeName: activity.locationName,
                                timeZone: .current,
                                cancelsFromMenu: false
                            ),
                            place: activity.checkInPlace
                        )
                    }
                }
                // Under what happens next, as on a booked class.
                if let accountOffer {
                    GuestAccountOfferCard(offer: accountOffer)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .sessionsAnimation(value: accountOffer?.isVisible)
        }
        // Drawn only as the booking lands: the head, then each step, as a
        // booked class's page arrives, with one tap of the phone.
        .environment(\.bookingAssemblyPlays, true)
        .sensoryFeedback(.success, trigger: landed) { _, now in now && !requested }
        .onAppear { landed = true }
    }

    @ViewBuilder
    private var when: some View {
        if let slot {
            Text(BookingTimeline.shortDateTime(slot.startAt, timeZone: .current))
                .font(SessionsTypography.rowSubtitle)
                .foregroundStyle(Color.sessionsSubduedText)
        }
    }

    private var status: some View {
        StatusBadge(
            requested ? L10n.string("booking.status.requested") : L10n.string("schedule.status.booked"),
            tone: requested ? .accent : .positive
        )
    }

    /// Who the appointment is with, as chips — where the buyer saw them before
    /// booking. One row that scrolls past what fits.
    private var practitioners: some View {
        ScrollView(.horizontal) {
            HStack(spacing: SessionsSpacing.sm) {
                ForEach(activity.practitioners, id: \.id) { person in
                    HStack(spacing: SessionsSpacing.sm) {
                        Avatar(name: person.name, url: person.imageURL, thumbHash: person.thumbHash, size: chipPhoto)
                            .accessibilityHidden(true)
                        Text(person.name)
                            .font(SessionsTypography.caption.weight(.semibold))
                    }
                    .padding(.leading, SessionsSpacing.xs)
                    .padding(.trailing, SessionsSpacing.md)
                    .padding(.vertical, SessionsSpacing.xs)
                    .background(brand.surfaceTertiaryBackground, in: Capsule())
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }
}

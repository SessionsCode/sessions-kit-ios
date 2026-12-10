import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// A guest's own booking — a child of the viewer's, booked for someone else —
/// opened from its row on the booked timeline's "Added" step: who (the
/// sheet's title), their check-in code and spot, their payment card with
/// View receipt, and what can be changed on it (Show tickets, Update,
/// Reschedule, Change spot), each opening the same sheet the viewer's own
/// booking does. Never Cancel: a guest's place is given back from Update.
/// Android's `GuestBookingSheet`.
struct GuestBookingSheet: View {
    let guest: BookedGuest
    let model: BookingManagementModel
    /// A show's places are seats, a class's spots, as the page says them.
    var saysSeats = false

    @Environment(\.brandTheme) private var brand

    var body: some View {
        ScrollView {
            VStack(spacing: SessionsSpacing.lg) {
                if model.booking == nil {
                    SkeletonView().frame(height: 260)
                } else {
                    content
                }
            }
            .frame(maxWidth: .infinity)
            .padding(SessionsSpacing.lg)
            .sessionsAnimation(value: model.booking == nil)
        }
        .brandedSheetSurface(brand)
        .navigationTitle(guest.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            SessionsCloseToolbarItem()
        }
        .presentationDetents([.large])
        // Its actions' sheets, over this one; the booking loads here too.
        .bookingManagementSheets(model)
    }

    @ViewBuilder private var content: some View {
        // The code shown at the door; a ticket order shows its tickets instead.
        if model.doorAction == .checkIn, let url = model.checkInURL() {
            Text(L10n.string("checkIn.subheadingGuest"))
                .font(SessionsTypography.rowSubtitle)
                .foregroundStyle(Color.sessionsSubduedText)
                .multilineTextAlignment(.center)
            CheckInQRCode(url: url, booking: model.booking)
                .accessibilityLabel(L10n.format("checkIn.qrAriaLabelGuest %@", guest.name))
        }
        if let label = model.booking?.spotLabel ?? guest.spotLabel {
            HStack(spacing: SessionsSpacing.xs) {
                Text(L10n.string(model.spotIsSeat || saysSeats ? "tickets.seat" : "manage.spot"))
                    .foregroundStyle(Color.sessionsSubduedText)
                Text(label).fontWeight(.semibold)
            }
            .font(SessionsTypography.rowTitle)
        }
        if guest.payment?.lines.isEmpty == false || guest.confirmationCode != nil {
            BookedPaymentChip(
                lines: guest.payment?.lines ?? [],
                code: guest.confirmationCode,
                receiptLink: guest.payment?.receiptLink
            )
        }
        actions
    }

    @ViewBuilder private var actions: some View {
        VStack(spacing: SessionsSpacing.sm) {
            if model.doorAction == .tickets {
                action(L10n.string("tickets.showTickets")) { model.sheet = .tickets }
            }
            if model.canUpdate {
                action(L10n.string("manage.update")) { model.openUpdate() }
            }
            if model.canReschedule {
                action(L10n.string("manage.reschedule")) { model.sheet = .reschedule }
            }
            if model.canChangeSpot {
                action(L10n.string(model.spotIsSeat ? "manage.changeSeat" : "manage.changeSpot")) { model.sheet = .changeSpot }
            }
        }
    }

    private func action(_ title: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(title)
        }
        .buttonStyle(.sessions(.secondary))
    }
}

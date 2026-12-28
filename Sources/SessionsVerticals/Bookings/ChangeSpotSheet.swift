import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// Change spot: the session's map, with the booking's own spot marked and the
/// free ones to pick from. A picked spot is held under the same key the booking
/// flow holds seats with, and the move names that key. The web's change-spot
/// sheet, drawn with the booking flow's own seat picker.
struct ChangeSpotSheet: View {
    let model: BookingManagementModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @Environment(VerticalsHost.self) private var host
    @State private var picker: SessionBookingModel?
    @State private var moving = false
    @State private var moved = false
    @State private var error: String?

    private var seat: Bool { model.spotIsSeat }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                if let label = model.booking?.spotLabel {
                    Text(String(format: L10n.string(seat ? "changeSpot.current.seat %@" : "changeSpot.current.spot %@"), label))
                        .font(SessionsTypography.rowTitle)
                }
                if let picker, let detail = picker.detail {
                    SeatPicker(model: picker, detail: detail)
                } else if let picker, case .failed = picker.status {
                    SessionsErrorState(retry: { Task { await picker.load() } })
                        .frame(minHeight: 220)
                } else {
                    SkeletonView().frame(height: 220)
                }
                if let until = model.booking?.spotChangesUntil {
                    Text(until.isAtOrAfter(model.booking?.startAt ?? .distantFuture)
                        ? L10n.string("changeSpot.noteUntilStart")
                        : String(format: L10n.string("changeSpot.noteUntil %@"), "\(SessionsDateFormat.date(until)) · \(SessionsDateFormat.time(until))"))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                if let error {
                    SessionsInlineError(error)
                }
            }
            .padding(SessionsSpacing.lg)
        }
        .brandedSheetSurface(brand)
        .navigationTitle(L10n.string(seat ? "changeSpot.heading.seat" : "changeSpot.heading.spot"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            SessionsCloseToolbarItem()
        }
        .safeAreaInset(edge: .bottom) {
            let target = picker?.heldSeat
            Button {
                Task { await move() }
            } label: {
                Text(target.map { String(format: L10n.string("changeSpot.moveTo %@"), $0.label) }
                    ?? L10n.string(seat ? "changeSpot.pick.seat" : "changeSpot.pick.spot"))
            }
            .buttonStyle(.sessions(.primary, isLoading: moving))
            .disabled(target == nil || moving)
            .padding(SessionsSpacing.lg)
            .background(brand.surfaceSecondaryBackground)
        }
        .task {
            guard picker == nil, let sessionId = model.booking?.sessionId else { return }
            // One booking moves to one seat: a companion seat never brings its space.
            let picker = SessionBookingModel(host: host, sessionId: sessionId, picksPairs: false)
            self.picker = picker
            await picker.load()
        }
        .onDisappear {
            // A spot picked and left behind goes back to the map.
            if !moved { picker?.releaseHolds() }
        }
    }

    private func move() async {
        guard let picker, let target = picker.heldSeat else { return }
        moving = true
        error = nil
        defer { moving = false }
        do {
            let result = try await host.client.run(PublicChangeBookingSpotMutation(variables: .init(
                booking: model.bookingId,
                spot: EntityRef(id: target.id),
                holderKey: picker.holderKey
            ))).changeBookingSpot
            if let message = result.errors.combinedMessage {
                error = message
                return
            }
            moved = true
            await model.changed(String(format: L10n.string("changeSpot.toast %@"), result.booking?.spot?.label ?? target.label))
            dismiss()
        } catch {
            self.error = error.userFacingMessage
        }
    }
}

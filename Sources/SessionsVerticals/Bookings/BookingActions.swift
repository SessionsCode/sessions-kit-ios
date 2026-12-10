import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// The booking's own items for the card's three-dot menu, in the web's order:
/// `Update` first, then `Reschedule` and `Change spot`; the app adds
/// `Book a guest` after these and the destructive `Cancel` last.
public struct BookingManagementMenuItems: View {
    let model: BookingManagementModel

    public init(model: BookingManagementModel) {
        self.model = model
    }

    public var body: some View {
        if model.canUpdate {
            Button {
                model.sheet = .update
            } label: {
                Label(L10n.string("manage.update"), systemImage: "pencil")
            }
        }
        if model.canReschedule {
            Button {
                model.sheet = .reschedule
            } label: {
                Label(L10n.string("manage.reschedule"), systemImage: "calendar.badge.clock")
            }
        }
        if model.canChangeSpot {
            Button {
                model.sheet = .changeSpot
            } label: {
                Label(L10n.string(model.spotIsSeat ? "manage.changeSeat" : "manage.changeSpot"), systemImage: "arrow.left.arrow.right")
            }
        }
    }
}

/// The booking card's Write a review (or Update review): a thing to do with
/// the booking rather than a change to it, so it sits in the menu's Do group
/// after Invite a guest, apart from ``BookingManagementMenuItems``.
public struct BookingReviewMenuItem: View {
    let model: BookingManagementModel

    public init(model: BookingManagementModel) {
        self.model = model
    }

    public var body: some View {
        if model.canReview {
            Button {
                model.openReview()
            } label: {
                Label(model.reviewActionLabel, systemImage: "star")
            }
        }
    }
}

/// After the session, on the booking card: ask for a review of the business
/// or whoever led it, while one is still unwritten. Opens the same review
/// sheet as the menu's Write a review.
public struct BookingReviewPrompt: View {
    let model: BookingManagementModel

    @Environment(\.brandTheme) private var brand

    public init(model: BookingManagementModel) {
        self.model = model
    }

    public var body: some View {
        if model.promptsReview, let booking = model.booking {
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                HStack(alignment: .center, spacing: SessionsSpacing.md) {
                    Image(systemName: "star.fill")
                        .font(.body)
                        .foregroundStyle(brand.accentTextColor)
                        .frame(width: 44, height: 44)
                        .background(
                            brand.accentColor.opacity(0.14),
                            in: RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous)
                        )
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(format: L10n.string("manage.review.promptTitle %@", table: .bookings), booking.sessionName))
                            .font(SessionsTypography.rowTitleStrong)
                        if let target = model.promptTarget {
                            Text(String(format: L10n.string("manage.review.promptBody %@", table: .bookings), target.name))
                                .font(SessionsTypography.caption)
                                .foregroundStyle(Color.sessionsSubduedText)
                        }
                    }
                    Spacer(minLength: 0)
                }
                Button(L10n.string("manage.review.write", table: .bookings)) {
                    model.openReview()
                }
                .buttonStyle(.sessions(.secondary))
            }
            .padding(.top, SessionsSpacing.xs)
            .transition(.sessionsCollapse)
        }
    }
}

/// What the viewer shows at the door, as its own button beside the menu: the
/// check-in code, or "Show tickets" for a ticket order.
public struct BookingDoorButton: View {
    let model: BookingManagementModel

    @Environment(\.brandTheme) private var brand

    public init(model: BookingManagementModel) {
        self.model = model
    }

    public var body: some View {
        if let action = model.doorAction {
            Button {
                model.sheet = action
            } label: {
                // A ticket is a performance's; anything else is shown as a code.
                Image(systemName: action == .tickets && model.booking?.isPerformance == true ? "ticket" : "qrcode")
                    .font(.title3)
                    .foregroundStyle(brand.accentTextColor)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.string(action == .tickets ? "tickets.showTickets" : model.hasGuestCodes ? "checkIn.menuPlural" : "checkIn.menu"))
        }
    }
}

/// "Attending": whether the viewer is coming, answered from the card. Shown
/// only when the activity's reminders ask it.
public struct BookingAttendanceRow: View {
    let model: BookingManagementModel

    @Environment(\.brandTheme) private var brand

    public init(model: BookingManagementModel) {
        self.model = model
    }

    public var body: some View {
        if model.showsAttendance, let booking = model.booking {
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                Text(L10n.string("attendance.rowLabel"))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
                HStack(spacing: SessionsSpacing.sm) {
                    answer(L10n.string("attendance.coming"), coming: true, selected: booking.attendanceResponse == "confirmed")
                    answer(L10n.string("attendance.notComing"), coming: false, selected: booking.attendanceResponse == "declined")
                }
            }
            .disabled(model.attendancePending)
        }
    }

    private func answer(_ label: String, coming: Bool, selected: Bool) -> some View {
        Button {
            guard !selected else { return }
            Task { await model.respondToAttendance(coming: coming) }
        } label: {
            Label(label, systemImage: coming ? "checkmark" : "xmark")
                .font(SessionsTypography.rowSubtitle.weight(.medium))
                .padding(.horizontal, SessionsSpacing.md)
                .padding(.vertical, SessionsSpacing.sm)
                .foregroundStyle(selected ? brand.accentOnColor : brand.surfacePrimaryText)
                .background(
                    brand.radii.roundShape.fill(selected ? brand.accentColor : brand.surfacePrimaryBackground)
                )
                .overlay(brand.radii.roundShape.strokeBorder(selected ? Color.clear : brand.surfacePrimaryBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

public extension View {
    /// Presents the booking's sheets; what changed is reported as a toast.
    /// `nil` until there is a booking to
    /// manage; the modifier stays applied either way, so the screen keeps its
    /// identity when a booking appears.
    ///
    /// The sheets wear `brand` — the booking's business — or, left out, the
    /// brand around them. An app whose chrome is its own (Go) passes the
    /// business's, so the tickets and their codes wear it, as in Blueprint.
    func bookingManagementSheets(_ model: BookingManagementModel?, brand: BrandTheme? = nil) -> some View {
        modifier(BookingManagementSheets(model: model, sheetBrand: brand))
    }
}

private struct BookingManagementSheets: ViewModifier {
    let model: BookingManagementModel?
    var sheetBrand: BrandTheme?

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var environmentBrand

    private var brand: BrandTheme { sheetBrand ?? environmentBrand }

    func body(content: Content) -> some View {
        content
            .task(id: model?.bookingId) { await model?.load() }
            .sheet(item: Binding(get: { model?.sheet }, set: { model?.sheet = $0 })) { sheet in
                if let model {
                    NavigationStack {
                        switch sheet {
                        case .update: UpdateBookingSheet(model: model)
                        case .reschedule: RescheduleBookingSheet(model: model)
                        case .changeSpot: ChangeSpotSheet(model: model)
                        case .checkIn: CheckInCodeSheet(model: model)
                        case .tickets: TicketPassesSheet(model: model)
                        }
                    }
                    .environment(host)
                    .brandedSheet(brand)
                }
            }
            .sheet(item: Binding(get: { model?.review }, set: { model?.review = $0 })) { review in
                ReviewSheet(model: review) { outcome in model?.reviewFinished(outcome) }
                    .brandedSheet(brand)
            }
    }
}

// MARK: - Reporting

/// Reports what a booking action did through the app's toast layer
/// (`ToastCenter`, installed at each app's root with `.sessionsToasts()`).
@MainActor
enum BookingToast {
    static func done(_ message: String) {
        ToastCenter.shared.show(message)
    }

    static func failed(_ message: String, detail: String? = nil) {
        ToastCenter.shared.show(message, detail: detail, tone: .critical)
    }
}

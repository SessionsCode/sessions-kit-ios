import SwiftUI
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

/// Reschedule an appointment or rental: a week of days, the open starts on the
/// chosen one, and — once a start is picked — where the booking is and where it
/// would go. Nothing is charged or refunded; the booking keeps its length and
/// its practitioner. The web's `RescheduleBookingPickSheet`.
struct RescheduleBookingSheet: View {
    let model: BookingManagementModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @Environment(VerticalsHost.self) private var host

    @State private var weekStart: Date
    @State private var day: Date
    @State private var slots: LoadStatus<[PublicBookingRescheduleSlotsQuery.Data.Me.Booking.Slot]> = .idle
    @State private var picked: Date?
    @State private var moving = false
    @State private var error: String?

    init(model: BookingManagementModel) {
        self.model = model
        // Open on the booking's own day, so the other times that day lead.
        var calendar = Calendar.current
        calendar.timeZone = model.booking?.timeZone ?? .current
        let today = calendar.startOfDay(for: .now)
        let bookedDay = model.booking?.startAt.map { calendar.startOfDay(for: $0) } ?? today
        let start = max(today, calendar.date(byAdding: .day, value: -3, to: bookedDay) ?? today)
        _weekStart = State(initialValue: start)
        _day = State(initialValue: max(today, bookedDay))
    }

    /// The business's calendar: days and times are the session's own, wherever
    /// the phone is.
    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.timeZone = zone
        return calendar
    }

    private var zone: TimeZone { model.booking?.timeZone ?? .current }

    /// A day and its time on the session's clock, in the app's language:
    /// "ven. 18 déc. · 16 h 30".
    private func when(_ date: Date) -> String { SessionsDateFormat.shortDayAndTime(date, timeZone: zone) }
    private var days: [Date] { (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: weekStart) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                weekStrip
                times
                if let until = model.booking?.reschedulableUntil {
                    if until.isAtOrBefore(.now) {
                        Text(L10n.string("reschedule.expired"))
                            .font(SessionsTypography.caption)
                            .foregroundStyle(brand.criticalColor)
                    } else if until < (model.booking?.startAt ?? .distantFuture) {
                        Text(String(format: L10n.string("reschedule.until %@"), "\(SessionsDateFormat.date(until, timeZone: zone)), \(SessionsDateFormat.time(until, timeZone: zone))"))
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                }
                if let picked, let from = model.booking?.startAt {
                    VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                        summaryRow(L10n.string("reschedule.moveFrom"), from, strong: false)
                        summaryRow(L10n.string("reschedule.moveTo"), picked, strong: true)
                    }
                    .sessionsCardSurface(padding: SessionsSpacing.md)
                }
                if let error {
                    SessionsInlineError(error)
                }
            }
            .padding(SessionsSpacing.lg)
        }
        .brandedSheetSurface(brand)
        .navigationTitle(L10n.string("reschedule.heading"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            SessionsCloseToolbarItem()
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                Task { await move() }
            } label: {
                Text(L10n.string("reschedule.confirm"))
            }
            .buttonStyle(.sessions(.primary, isLoading: moving))
            .disabled(picked == nil || moving)
            .padding(SessionsSpacing.lg)
            .background(brand.surfaceSecondaryBackground)
        }
        .task(id: weekStart) { await loadWeek() }
    }

    private var weekStrip: some View {
        HStack(spacing: SessionsSpacing.xs) {
            Button {
                shiftWeek(-7)
            } label: {
                Image(systemName: "chevron.left").frame(width: 32, height: 44)
            }
            .disabled(weekStart.isAtOrBefore(calendar.startOfDay(for: .now)))
            .accessibilityLabel(L10n.string("reschedule.previousWeek"))
            ForEach(days, id: \.self) { date in
                let selected = calendar.isDate(date, inSameDayAs: day)
                Button {
                    day = date
                    picked = nil
                } label: {
                    VStack(spacing: 2) {
                        Text(date.formatted(SessionsDateFormat.style(timeZone: zone).weekday(.narrow)))
                            .font(SessionsTypography.caption)
                        Text(date.formatted(SessionsDateFormat.style(timeZone: zone).day()))
                            .font(SessionsTypography.rowTitleStrong)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(selected ? brand.accentOnColor : brand.surfacePrimaryText)
                    .background(RoundedRectangle(cornerRadius: brand.radii.nested.sm).fill(selected ? brand.accentColor : Color.clear))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Button {
                shiftWeek(7)
            } label: {
                Image(systemName: "chevron.right").frame(width: 32, height: 44)
            }
            .accessibilityLabel(L10n.string("reschedule.nextWeek"))
        }
    }

    @ViewBuilder
    private var times: some View {
        switch slots {
        case .idle, .loading:
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 88))], spacing: SessionsSpacing.sm) {
                ForEach(0..<6, id: \.self) { _ in SkeletonView().frame(height: 40) }
            }
        case .failed:
            HStack {
                Text(L10n.string("reschedule.failed"))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(brand.criticalColor)
                Button(L10n.string("manage.update.previewRetry")) { Task { await loadWeek() } }
                    .font(SessionsTypography.caption.weight(.semibold))
            }
        case .loaded(let all):
            let onDay = all.filter { calendar.isDate($0.startAt.date, inSameDayAs: day) }
            if onDay.isEmpty {
                Text(L10n.string("reschedule.noTimes"))
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 88))], spacing: SessionsSpacing.sm) {
                    ForEach(onDay, id: \.self) { slot in
                        let current = slot.startAt.date == model.booking?.startAt
                        let selected = slot.startAt.date == picked
                        Button {
                            picked = current ? nil : slot.startAt.date
                        } label: {
                            Text(SessionsDateFormat.time(slot.startAt.date, timeZone: zone))
                                .font(SessionsTypography.rowSubtitle.weight(.medium))
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .foregroundStyle(selected ? brand.accentOnColor : brand.surfacePrimaryText)
                                .background(RoundedRectangle(cornerRadius: brand.radii.nested.sm).fill(selected ? brand.accentColor : brand.surfacePrimaryBackground))
                                .overlay(RoundedRectangle(cornerRadius: brand.radii.nested.sm).strokeBorder(current ? brand.accentColor : brand.surfacePrimaryBorder))
                        }
                        .buttonStyle(.plain)
                        .disabled(current)
                        .accessibilityHint(current ? L10n.string("reschedule.current") : "")
                    }
                }
            }
        }
    }

    private func summaryRow(_ label: String, _ date: Date, strong: Bool) -> some View {
        HStack {
            Text(label).foregroundStyle(Color.sessionsSubduedText)
            Spacer()
            Text(when(date))
                .strikethrough(!strong)
                .fontWeight(strong ? .semibold : .regular)
        }
        .font(SessionsTypography.rowSubtitle)
    }

    private func shiftWeek(_ days: Int) {
        guard let next = calendar.date(byAdding: .day, value: days, to: weekStart) else { return }
        weekStart = max(calendar.startOfDay(for: .now), next)
        day = weekStart
        picked = nil
    }

    private func loadWeek() async {
        guard let end = calendar.date(byAdding: .day, value: 7, to: weekStart) else { return }
        slots = .loading
        do {
            let data = try await host.client.run(PublicBookingRescheduleSlotsQuery(variables: .init(
                booking: model.bookingId,
                from: DateTime(weekStart),
                to: DateTime(end)
            )))
            slots = .loaded(data.me?.booking?.rescheduleSlots ?? [])
        } catch where error.isCancellation {
        } catch {
            slots = error.isCancellation ? .idle : .failed(error.userFacingMessage)
        }
    }

    private func move() async {
        guard let picked else { return }
        moving = true
        error = nil
        defer { moving = false }
        do {
            let result = try await host.client.run(RescheduleBookingMutation(variables: .init(
                booking: model.bookingId,
                startAt: DateTime(picked)
            ))).rescheduleBooking
            if let message = result.errors.combinedMessage {
                error = message
                return
            }
            await model.changed(String(format: L10n.string("reschedule.moved %@"), SessionsDateFormat.shortDayAndTimeInSentence(picked, timeZone: zone)))
            dismiss()
        } catch {
            self.error = L10n.string("reschedule.failed")
        }
    }
}

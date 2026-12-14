#if canImport(UIKit)
import SwiftUI
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels
import SessionsVerticals

// MARK: - My schedule

/// The viewer's own bookings with this business: Account › Schedule's list
/// (Upcoming or Past, as its filter sheet picks), and the account's Upcoming
/// where a host lists them on the account itself. Drawn in the schedule's
/// own day cards and rows; Week and Month lay out the upcoming ones.
struct MyScheduleContent: View {
    @Environment(BuyerHost.self) private var session
    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary
    @Environment(\.buyerPresentation) private var presentation
    @Environment(CarouselPresenter.self) private var carousel
    let schedule: AccountScheduleModel
    let mode: ScheduleViewMode
    /// Upcoming only, under its own heading (the account's list).
    var fixedWindow = false
    /// The rows the screen's search and filters keep.
    var matches: (AccountModel.BookingRow) -> Bool = { _ in true }
    /// Clears the search and filters, from the "nothing matches" state.
    var onClearFilters: (() -> Void)?
    /// The business's Schedule, from the empty Upcoming list.
    var onBrowse: (() -> Void)?

    var body: some View {
        let rows = schedule.rows.filter(matches)
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            if fixedWindow {
                SectionHeader(L10n.string("account.upcoming"))
            }

            if schedule.loading {
                ForEach(0..<3, id: \.self) { _ in BookingRowCardSkeleton() }
                    .transition(.opacity)
            } else if schedule.rows.isEmpty {
                // Upcoming speaks the business's vocabulary, the words every
                // client's account schedule uses ("No upcoming tickets").
                SessionsEmptyState(
                    schedule.window == .upcoming ? vocabulary.accountEmptyHeading : vocabulary.accountEmptyPastHeading,
                    message: schedule.window == .upcoming ? vocabulary.accountEmptySubheading : nil,
                    systemImage: "calendar"
                ) {
                    if schedule.window == .upcoming, let onBrowse {
                        Button(vocabulary.accountEmptyAction, action: onBrowse)
                            .buttonStyle(.sessions(.secondary, fullWidth: false))
                            .padding(.top, SessionsSpacing.sm)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, SessionsSpacing.xl)
                .transition(.opacity)
            } else if rows.isEmpty {
                SessionsEmptyState(vocabulary.scheduleNoMatching, systemImage: "line.3.horizontal.decrease.circle") {
                    if let onClearFilters {
                        Button(L10n.string("account.schedule.clear"), action: onClearFilters)
                            .buttonStyle(.sessions(.secondary, fullWidth: false))
                            .padding(.top, SessionsSpacing.sm)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, SessionsSpacing.xl)
                .transition(.opacity)
            } else if mode != .list {
                ScheduleCalendar(
                    mode: mode,
                    items: rows,
                    date: { $0.startAt?.date }
                ) { day in
                    // A day as the list draws one: its rows in one card.
                    SessionsCard(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(day.enumerated()), id: \.element.id) { index, row in
                                listRow(row)
                                if index < day.count - 1 { ScheduleRowDivider() }
                            }
                        }
                    }
                }
            } else {
                // The schedule's own layout, as the Schedule's list draws a
                // session: each day's heading over its rows in one card.
                VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                    ForEach(days(rows), id: \.date) { day in
                        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                            ScheduleDayHeading(day.date)
                            SessionsCard(padding: 0) {
                                VStack(spacing: 0) {
                                    ForEach(Array(day.rows.enumerated()), id: \.element.id) { index, row in
                                        listRow(row)
                                            .task { await schedule.loadMoreIfNeeded(currentItem: row) }
                                        if index < day.rows.count - 1 {
                                            ScheduleRowDivider()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                if schedule.loadingMore {
                    BookingRowCardSkeleton()
                        .transition(.opacity)
                }
            }
        }
        .sessionsAnimation(SessionsMotion.swap, value: schedule.loading)
        // A calendar looks ahead: it lays out the upcoming bookings.
        .onChange(of: mode, initial: true) { _, mode in
            if mode != .list, schedule.window != .upcoming { schedule.window = .upcoming }
        }
    }

    /// The rows by the day they start on, in the list's own order.
    private func days(_ rows: [AccountModel.BookingRow]) -> [(date: Date, rows: [AccountModel.BookingRow])] {
        let calendar = Calendar.current
        var days: [(date: Date, rows: [AccountModel.BookingRow])] = []
        for row in rows {
            let day = calendar.startOfDay(for: row.startAt?.date ?? .distantPast)
            if let last = days.indices.last, days[last].date == day {
                days[last].rows.append(row)
            } else {
                days.append((day, [row]))
            }
        }
        return days
    }

    /// One booking as the schedule draws a session: the start time in the
    /// accent over the end, the name and instructors, the cover, a chevron.
    /// Every row is the viewer's own, so a confirmed place carries a tag only
    /// once the door checked them in; a waitlist place or offer carries its own.
    @ViewBuilder
    private func listRow(_ row: AccountModel.BookingRow) -> some View {
        if let start = row.startAt?.date {
            sessionLink(row) {
                ScheduleSessionRow(
                    title: row.title,
                    start: start,
                    end: row.endAt?.date,
                    instructors: row.instructors,
                    cover: row.cover,
                    booking: scheduleStatus(row),
                    checkedIn: row.checkedIn
                )
            }
            .buttonStyle(.plain)
        } else {
            link(row)
        }
    }

    private func scheduleStatus(_ row: AccountModel.BookingRow) -> BookingStatusCard.Status? {
        switch row.status {
        case "waitlisted": return .waitlisted(position: nil)
        case "offered": return .offered
        case "confirmed": return row.checkedIn ? .confirmed : nil
        default: return nil
        }
    }

    private func link(_ row: AccountModel.BookingRow) -> some View {
        sessionLink(row) {
            BookingCard(row: row)
        }
        .buttonStyle(.plain)
    }

    /// The booking's session: pushed in the host's stack, or — where the
    /// screens never push (Sessions Kit) — in the session sheet, swiping
    /// through the list's other bookings.
    @ViewBuilder
    private func sessionLink(_ row: AccountModel.BookingRow, @ViewBuilder label: () -> some View) -> some View {
        if presentation == .push {
            NavigationLink(value: BuyerRoute.session(id: row.sessionId, handle: session.handle, title: row.title, preview: .init(row.preview)), label: label)
        } else {
            Button {
                let refs = schedule.rows.compactMap { row -> SessionRef? in
                    guard let start = row.startAt?.date else { return nil }
                    return SessionRef(id: row.sessionId, handle: session.handle, title: row.title, startAt: start, endAt: row.endAt?.date, preview: row.preview)
                }
                carousel.present(items: refs, selection: row.sessionId)
            } label: {
                label().contentShape(Rectangle())
            }
        }
    }
}

// MARK: - Challenges (account embed)

struct ChallengeListEmbed: View {
    @Environment(\.brandTheme) private var brand
    let challenges: [ChallengesModel.ChallengeItem]

    var body: some View {
        ScrollView {
            VStack(spacing: SessionsSpacing.md) {
                ForEach(challenges) { item in
                    NavigationLink(value: AccountRoute.challenge(item)) {
                        SessionsCard {
                            HStack(spacing: SessionsSpacing.md) {
                                if let progress = item.progress {
                                    ProgressRing(progress: progress.fraction, lineWidth: 6) {
                                        Text("\(Int((progress.fraction * 100).rounded()))%")
                                            .font(.caption2.weight(.bold))
                                    }
                                    .frame(width: 48, height: 48)
                                }
                                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                                    Text(item.name).font(SessionsTypography.rowTitleStrong).foregroundStyle(.primary)
                                    Text(ChallengeFormat.dateRange(item.startAt, item.endAt))
                                        .font(SessionsTypography.caption)
                                        .foregroundStyle(Color.sessionsSubduedText)
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding()
        }
        .background(brand.surfaceSecondaryBackground)
        .navigationTitle(L10n.string("account.challenges"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
#endif

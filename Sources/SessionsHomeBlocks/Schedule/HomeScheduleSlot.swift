import SwiftUI
import SessionsDesignSystem
import SessionsModels
import SessionsVerticals

/// What both buyer apps draw in the home page's `schedule` block: the
/// business's bookable times and leagues (the web's schedule section lists
/// them there), then the next few sessions under "Up next" with a way to the
/// whole Schedule. A business with nothing coming up says so in one quiet
/// line instead of an empty card.
public struct HomeScheduleSlot: View {
    private let handle: String
    private let locations: PublicLocationPages
    private let selectedLocation: ID?
    private let onOpenSession: @MainActor (ScheduleSession, [ScheduleSession]) -> Void
    private let onOpenSchedule: @MainActor () -> Void

    @Environment(VerticalsHost.self) private var host
    @Environment(\.businessVocabulary) private var vocabulary
    @State private var schedule: BusinessScheduleModel?
    @State private var leagues: LeaguesSectionModel?
    @State private var booking: BookingSectionModel?

    /// How many sessions the home page previews.
    private static let previewCount = 4

    public init(
        handle: String,
        locations: PublicLocationPages = .none,
        selectedLocation: ID? = nil,
        onOpenSession: @escaping @MainActor (ScheduleSession, [ScheduleSession]) -> Void,
        onOpenSchedule: @escaping @MainActor () -> Void
    ) {
        self.handle = handle
        self.locations = locations
        self.selectedLocation = selectedLocation
        self.onOpenSession = onOpenSession
        self.onOpenSchedule = onOpenSchedule
    }

    public var body: some View {
        // A VStack, not a Group: `.task` on an empty Group never runs.
        VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
            // Leagues, then bookable times, then Up next: the web's order.
            if let leagues, !leagues.leagues.isEmpty {
                LeaguesSection(model: leagues)
            }
            if let booking, !booking.activities.isEmpty {
                BookingSection(model: booking)
            }
            upNext
        }
        .padding(.horizontal, SessionsSpacing.lg)
        .sessionsAnimation(value: schedule?.status.isSettled ?? false)
        .onAppear { makeModels() }
        .task(id: handle) {
            let (schedule, leagues, booking) = makeModels()
            async let rows: Void = schedule.load()
            async let leagueList: Void = leagues.load()
            async let bookingList: Void = booking.load()
            _ = await (rows, leagueList, bookingList)
        }
    }

    @discardableResult
    private func makeModels() -> (BusinessScheduleModel, LeaguesSectionModel, BookingSectionModel) {
        if let schedule, let leagues, let booking, schedule.handle == handle {
            return (schedule, leagues, booking)
        }
        let schedule = BusinessScheduleModel(client: host.client, handle: handle)
        let leagues = LeaguesSectionModel(host: host, handle: handle)
        let booking = BookingSectionModel(host: host, handle: handle)
        self.schedule = schedule
        self.leagues = leagues
        self.booking = booking
        return (schedule, leagues, booking)
    }

    private var rows: [ScheduleSession] {
        (schedule?.rows ?? []).filter {
            locations.scheduleShows(sessionAt: $0.locationId, selected: selectedLocation)
        }
    }

    /// A league or booking business's schedule is its leagues or its times:
    /// with no sessions of its own, it shows no empty line beside them.
    private var hasOtherSchedule: Bool {
        !(leagues?.leagues.isEmpty ?? true) || !(booking?.activities.isEmpty ?? true)
    }

    @ViewBuilder
    private var upNext: some View {
        let rows = rows
        let loading = !(schedule?.status.isSettled ?? false) && rows.isEmpty
        if loading || !rows.isEmpty || !hasOtherSchedule {
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                HomeBlockHeading(title: L10n.string("schedule.upNext")) {
                    HomeBlockHeadingAction(label: L10n.string("schedule.viewAll"), action: onOpenSchedule)
                }
                if loading {
                    ScheduleSkeleton.dayList(rows: 2)
                        .transition(.opacity)
                } else if rows.isEmpty {
                    Text(vocabulary.scheduleNoneUpcoming)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                } else {
                    let preview = Array(rows.prefix(Self.previewCount))
                    VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                        ForEach(ScheduleSession.days(preview)) { day in
                            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                                ScheduleDayHeading(day.date, level: .subsection)
                                ScheduleDayList(
                                    rows: day.rows,
                                    locations: locations,
                                    selectedLocation: selectedLocation,
                                    onSelect: { onOpenSession($0, preview) }
                                )
                            }
                        }
                    }
                    .transition(.opacity)
                }
            }
        }
    }
}

private extension LoadStatus {
    /// Loaded or failed: nothing more is coming without a retry.
    var isSettled: Bool {
        switch self {
        case .loaded, .failed: true
        case .idle, .loading: false
        }
    }
}

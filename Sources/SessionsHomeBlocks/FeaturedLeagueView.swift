import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// A featured league's season card: sign-ups open/closed tag with spots left,
/// name, season range, pitch, a countdown to the sign-up deadline, the
/// standings teaser (# · W · L · [T] · PTS), and "Sign up now" / "View league" into the
/// league's own screen.
struct FeaturedLeagueView: View {
    let config: FeaturedLeagueBlockConfig
    let actions: HomeBlockActions
    @Environment(\.brandTheme) private var brand

    nonisolated static func hasContent(_ config: FeaturedLeagueBlockConfig?) -> Bool {
        config?.league != nil
    }

    var body: some View {
        if let league = config.league {
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                HomeBlockHeading(title: config.title.nonBlank ?? L10n.string("league.title"))
                SessionsCard {
                    VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                        status(league)
                        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                            Text(league.name)
                                .font(SessionsTypography.sectionTitle)
                            if let season = Self.season(league) {
                                Text(season)
                                    .font(SessionsTypography.rowSubtitle)
                                    .foregroundStyle(Color.sessionsSubduedText)
                            }
                        }
                        if let blurb = (config.blurb ?? league.description).nonBlank {
                            Text(blurb)
                                .font(SessionsTypography.rowSubtitle)
                        }
                        if league.registrationOpen, let closesAt = league.registrationClosesAt, closesAt.date > .now {
                            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                                Text(L10n.string("league.closesIn"))
                                    .font(SessionsTypography.caption.weight(.semibold))
                                    .foregroundStyle(Color.sessionsSubduedText)
                                CountdownView(target: closesAt.date)
                            }
                        }
                        Button(league.registrationOpen ? L10n.string("league.register") : L10n.string("league.view")) {
                            actions.onOpenLeague(league.id, league.name)
                        }
                        .buttonStyle(.sessions(.primary))
                        let standings = config.showStandings ? league.standings : []
                        if !standings.isEmpty {
                            Divider()
                            standingsTable(standings)
                        }
                    }
                }
            }
            .padding(.horizontal, SessionsSpacing.lg)
        }
    }

    private func status(_ league: HomeBlockLeague) -> some View {
        HStack(spacing: SessionsSpacing.sm) {
            StatusBadge(
                league.registrationOpen ? L10n.string("league.open") : L10n.string("league.closed"),
                tone: league.registrationOpen ? .positive : .neutral
            )
            if league.registrationOpen, let spots = league.spotsRemaining, RemainingCount.isShown(spots) {
                Text(L10n.spotsLeft(spots))
                    .font(SessionsTypography.caption.weight(.semibold))
                    .foregroundStyle(brand.accentTextColor)
            }
        }
    }

    /// A teaser column.
    enum Column: CaseIterable, Sendable {
        case wins, losses, draws, points

        var label: String {
            switch self {
            case .wins: L10n.string("league.wins")
            case .losses: L10n.string("league.losses")
            case .draws: L10n.string("league.draws")
            case .points: L10n.string("league.points")
            }
        }

        func value(_ row: HomeBlockLeagueStanding) -> Int {
            switch self {
            case .wins: row.wins
            case .losses: row.losses
            case .draws: row.draws
            case .points: row.points
            }
        }
    }

    /// W, L, T only when a row has a tie, then PTS.
    nonisolated static func columns(_ standings: [HomeBlockLeagueStanding]) -> [Column] {
        standings.contains { $0.draws > 0 } ? [.wins, .losses, .draws, .points] : [.wins, .losses, .points]
    }

    /// "−2" with a real minus; points can go below zero with forfeits.
    nonisolated static func number(_ value: Int) -> String {
        value < 0 ? "\u{2212}\(-value)" : "\(value)"
    }

    private func standingsTable(_ standings: [HomeBlockLeagueStanding]) -> some View {
        let columns = Self.columns(standings)
        return Grid(alignment: .leading, horizontalSpacing: SessionsSpacing.md, verticalSpacing: SessionsSpacing.sm) {
            GridRow {
                Text(L10n.string("league.standings"))
                    .font(SessionsTypography.rowTitleStrong)
                    .accessibilityAddTraits(.isHeader)
                ForEach(columns, id: \.self) { column in
                    Text(column.label)
                        .font(SessionsTypography.caption.weight(.semibold))
                        .foregroundStyle(Color.sessionsSubduedText)
                        .gridColumnAlignment(.trailing)
                }
            }
            // Ranked as the server sends them; a shared place repeats.
            ForEach(Array(standings.enumerated()), id: \.offset) { _, row in
                GridRow {
                    HStack(spacing: SessionsSpacing.sm) {
                        Text(verbatim: "\(row.rank)")
                            .font(SessionsTypography.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Color.sessionsSubduedText)
                        Text(row.teamName)
                            .font(SessionsTypography.rowSubtitle)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                        Text(verbatim: Self.number(column.value(row)))
                            .monospacedDigit()
                            .fontWeight(column == .points ? .semibold : nil)
                    }
                }
                .font(SessionsTypography.rowSubtitle)
            }
        }
    }

    /// "Sep 8 – Nov 24", one bound alone, or nil.
    ///
    /// A season bound is a calendar day, which the server sends as that day's
    /// UTC midnight. Formatted on the device's own zone it lands on the day
    /// before anywhere west of Greenwich, so it is read in UTC: the day the
    /// league list (`LeagueFormat.season`) shows.
    static func season(_ league: HomeBlockLeague) -> String? {
        var style = SessionsDateFormat.style().month(.abbreviated).day()
        style.timeZone = TimeZone(identifier: "UTC")!
        switch (league.startDate?.date, league.endDate?.date) {
        case let (start?, end?): return "\(start.formatted(style)) – \(end.formatted(style))"
        case let (start?, nil): return start.formatted(style)
        case let (nil, end?): return end.formatted(style)
        case (nil, nil): return nil
        }
    }
}

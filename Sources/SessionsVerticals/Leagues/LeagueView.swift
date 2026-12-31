import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// A league's page: overview and sign-up for everyone, and for members the
/// schedule and standings — the web's `PublicLeagueDetailsPage` views, which
/// show a visitor the overview and a Register button only.
public struct LeagueView: View {
    let leagueId: ID
    let name: String

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @State private var model: LeagueModel?
    @State private var schedule: LeagueScheduleModel?
    @State private var tab: Tab = .overview
    @State private var signUp: LeagueSignUpModel?
    /// The viewer's team, for the Overview's roster card.
    @State private var team: TeamModel?
    /// The public league details, from the header's "League details".
    @State private var showsDetails = false

    enum Tab: Hashable {
        case overview, schedule, standings
    }

    public init(leagueId: ID, name: String) {
        self.leagueId = leagueId
        self.name = name
    }

    public var body: some View {
        Group {
            if let model {
                LoadingView(model.status, retry: { Task { await model.load() } }) { detail in
                    content(detail)
                } empty: {
                    EmptyView()
                } skeleton: {
                    LeagueSkeleton()
                }
            } else {
                LeagueSkeleton()
            }
        }
        .background(brand.surfaceSecondaryBackground)
        // The large header names the league; the bar takes the name over once
        // it scrolls away.
        .sessionsResourceTitle(model?.detail?.name ?? name) {
            LeagueArtwork(url: model?.detail?.imageURL, sport: model?.detail?.sport, size: 24)
        }
        // Made on appear, not only in the task, so a kept answer draws on
        // the first frame rather than after a skeleton.
        .onAppear { if model == nil { model = LeagueModel(host: host, leagueId: leagueId) } }
        .task(id: host.isSignedIn) {
            let model = self.model ?? LeagueModel(host: host, leagueId: leagueId)
            self.model = model
            if schedule == nil { schedule = LeagueScheduleModel(host: host, leagueId: leagueId) }
            await model.load()
        }
        .sheet(item: Binding(
            get: { signUp.map { SignUpItem(model: $0) } },
            set: { if $0 == nil { signUp = nil } }
        )) { item in
            LeagueSignUpSheet(model: item.model) {
                Task { await model?.load() }
            }
            .environment(host)
            .brandedSheet(brand)
        }
    }

    private struct SignUpItem: Identifiable {
        let model: LeagueSignUpModel
        var id: ObjectIdentifier { ObjectIdentifier(model) }
    }

    @ViewBuilder
    private func content(_ detail: LeagueDetail) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                header(detail)
                if detail.isMember {
                    Picker(L10n.string("league.tabs"), selection: $tab) {
                        Text(L10n.string("league.tab.overview")).tag(Tab.overview)
                        Text(L10n.string("league.tab.schedule")).tag(Tab.schedule)
                        Text(L10n.string("league.tab.standings")).tag(Tab.standings)
                    }
                    .pickerStyle(.segmented)
                }
                switch detail.isMember ? tab : .overview {
                case .overview:
                    overview(detail)
                case .schedule:
                    if let schedule {
                        LeagueScheduleList(
                            schedule: schedule,
                            memberTeams: detail.memberTeams,
                            otherTeams: detail.divisions.flatMap(\.standings).map { ($0.teamId, $0.teamName) }
                        )
                    }
                case .standings:
                    standings(detail)
                }
            }
            .padding()
        }
        .refreshable {
            async let league: Void? = model?.load()
            async let roster: Void? = team?.load()
            _ = await (league, roster)
        }
        .task(id: viewerRecord(detail)?.team?.id) {
            guard let teamId = viewerRecord(detail)?.team?.id else { return }
            let team = (self.team?.teamId == teamId ? self.team : nil) ?? TeamModel(host: host, teamId: teamId)
            self.team = team
            await team.load()
        }
        .sheet(isPresented: $showsDetails) {
            LeagueDetailsSheet(detail: detail)
                .environment(host)
                .brandedSheet(brand)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // Someone already in the league never sees a sign-up bar.
            if detail.isMember {
                EmptyView()
            } else if detail.offersSignUpsAlert {
                // Nothing to sign up for until they open: hear when they do.
                SignUpsAlertButton(
                    activityId: detail.id,
                    activityName: detail.name,
                    businessName: detail.businessName,
                    opensAt: detail.signUpsOpenAt
                )
                .padding()
                .background(.bar)
            } else if detail.offersSignUp() {
                // Signed out, Sign up signs the viewer in first, reloads the
                // league as them (their teams feed the team picker) and then
                // opens the sign-up — same label, no second tap.
                Button {
                    if host.isSignedIn {
                        signUp = LeagueSignUpModel(host: host, detail: detail)
                    } else {
                        host.requestSignIn(for: .join(detail.name, with: detail.businessName)) {
                            Task {
                                await model?.load()
                                guard let fresh = model?.detail, fresh.state == .open else { return }
                                signUp = LeagueSignUpModel(host: host, detail: fresh)
                            }
                        }
                    }
                } label: {
                    Text(L10n.string("league.signUp"))
                }
                .buttonStyle(.sessions(.primary))
                .padding()
                .background(.bar)
            }
        }
    }

    private func header(_ detail: LeagueDetail) -> some View {
        SessionsResourceHeader(
            detail.name,
            subtitle: [detail.sport, detail.season].compactMap({ $0 }).joined(separator: " · ").nilIfBlank
        ) {
            LeagueArtwork(url: detail.imageURL, sport: detail.sport, size: 64)
        } accessory: {
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                LeagueStateBadge(state: detail.state, opensLater: detail.opensLater)
                if detail.isMember {
                    // Members' tabs leave out the public page: its
                    // description, dates, prices and venue are one tap away.
                    Button {
                        showsDetails = true
                    } label: {
                        Label(L10n.string("league.details"), systemImage: "info.circle")
                            .font(SessionsTypography.caption.weight(.semibold))
                            .foregroundStyle(brand.accentTextColor)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, SessionsSpacing.xs)
                }
            }
        }
    }

    @ViewBuilder
    private func overview(_ detail: LeagueDetail) -> some View {
        if !detail.memberTeams.isEmpty {
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                SectionHeader(L10n.string("league.myTeams"))
                ForEach(detail.memberTeams) { team in
                    VerticalsLink(.team(id: team.id, name: team.name)) {
                        HStack {
                            Image(systemName: "person.3.fill")
                                .foregroundStyle(brand.accentTextColor)
                            Text(team.name).font(SessionsTypography.rowTitleStrong)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.sessionsSubduedText)
                        }
                        .sessionsCardSurface(padding: SessionsSpacing.md)
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        standingsTeaser(detail)

        let record = viewerRecord(detail)
        if let record, let team = record.team {
            LeagueTeamRecordCard(heading: team.name, record: record.record, shape: detail.standingsTable, team: (team.id, team.name))
        }
        if let team, team.teamId == record?.team?.id, case .loaded(let roster) = team.status, !roster.members.isEmpty {
            LeagueRosterCard(team: roster)
        }
        if let record {
            LeagueSeasonCard(dates: detail.seasonLine ?? detail.season, played: record.record.standing.played)
        }

        SessionsCard {
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                if let price = detail.teamPrice, detail.divisions.contains(where: \.acceptsTeams) {
                    detailRow("person.3", L10n.string("league.price.team"), host.moneyOrFree(price))
                }
                if let price = detail.individualPrice, detail.divisions.contains(where: \.acceptsIndividuals) {
                    detailRow("person", L10n.string("league.price.individual"), host.moneyOrFree(price))
                }
                if !detail.locationNames.isEmpty {
                    detailRow("mappin.and.ellipse", L10n.string("league.location"), detail.locationNames.joined(separator: ", "))
                }
                // The Season card says the dates for a team in the table.
                if let season = detail.season, record == nil {
                    detailRow("calendar", L10n.string("league.season"), season)
                }
            }
        }

        if let description = detail.description?.nilIfBlank {
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                SectionHeader(L10n.string("league.about"))
                Text(description).font(.body)
            }
        }

        if !detail.divisions.isEmpty {
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                SectionHeader(L10n.string("league.divisions"))
                ForEach(detail.divisions) { division in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(division.name).font(SessionsTypography.rowTitle)
                            Text(L10n.teams(division.teamIds.count))
                                .font(SessionsTypography.caption)
                                .foregroundStyle(Color.sessionsSubduedText)
                        }
                        Spacer()
                        if division.acceptsTeams || division.acceptsIndividuals {
                            if let opensLater = detail.opensLater {
                                LeagueOpensBadge(opensAt: opensLater)
                            } else {
                                StatusBadge(L10n.string("league.state.open"), tone: .positive)
                            }
                        } else if division.isFull {
                            StatusBadge(L10n.string("league.state.full"), tone: .warning)
                        } else {
                            StatusBadge(L10n.string("league.state.closed"))
                        }
                    }
                    .sessionsCardSurface(padding: SessionsSpacing.md)
                }
            }
        }
    }

    /// The viewer's first team with a row in the league's tables, and that
    /// row — the Overview's record card, roster and season.
    private func viewerRecord(_ detail: LeagueDetail) -> (team: LeagueTeamRef?, record: LeagueTeamRecord)? {
        guard detail.isMember,
              let record = LeagueTeamRecord.find(teamIds: detail.memberTeams.map(\.id), in: detail.divisions)
        else { return nil }
        return (detail.memberTeams.first { $0.id == record.standing.teamId }, record)
    }

    private func detailRow(_ icon: String, _ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
            Image(systemName: icon)
                .frame(width: 20)
                .foregroundStyle(brand.accentTextColor)
            Text(label)
                .foregroundStyle(Color.sessionsSubduedText)
            Spacer()
            Text(value)
                .multilineTextAlignment(.trailing)
        }
        .font(SessionsTypography.rowSubtitle)
    }

    private func standings(_ detail: LeagueDetail) -> some View {
        LeagueStandingsSections(
            divisions: detail.divisions,
            shape: detail.standingsTable,
            viewerTeamIds: Set(detail.memberTeams.map(\.id))
        ) { standing in
            // Another team's name opens the schedule filtered to it.
            schedule?.teamFilter = standing.teamId
            tab = .schedule
        }
    }

    /// The overview's standings teaser, for members: their division's top
    /// five and their own row, with "Full standings" into the tab.
    @ViewBuilder
    private func standingsTeaser(_ detail: LeagueDetail) -> some View {
        let viewerTeamIds = Set(detail.memberTeams.map(\.id))
        if detail.isMember,
           let division = StandingsFormat.teaserDivision(detail.divisions, viewerTeamIds: viewerTeamIds) {
            StandingsTeaser(
                division: division,
                shape: detail.standingsTable,
                viewerTeamIds: viewerTeamIds,
                onSelectTeam: { standing in
                    // Another team's name opens the schedule filtered to it.
                    schedule?.teamFilter = standing.teamId
                    tab = .schedule
                }
            ) {
                tab = .standings
            }
        }
    }
}

/// The public league page for a member: its description, dates, prices and
/// venue, which the members' tabs leave out.
struct LeagueDetailsSheet: View {
    let detail: LeagueDetail

    @Environment(\.dismiss) private var dismiss
    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                    SessionsCard {
                        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                            if let season = detail.seasonLine ?? detail.season {
                                row("calendar", L10n.string("league.season"), season)
                            }
                            if let price = detail.teamPrice {
                                row("person.3", L10n.string("league.price.team"), host.moneyOrFree(price))
                            }
                            if let price = detail.individualPrice {
                                row("person", L10n.string("league.price.individual"), host.moneyOrFree(price))
                            }
                            if !detail.locationNames.isEmpty {
                                row("mappin.and.ellipse", L10n.string("league.location"), detail.locationNames.joined(separator: ", "))
                            }
                        }
                    }
                    if let description = detail.description?.nilIfBlank {
                        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                            SectionHeader(L10n.string("league.about"))
                            Text(description)
                                .font(.body)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding()
            }
            .brandedSheetSurface(brand)
            // Headed by the button that opened it; the league beneath.
            .navigationTitle(L10n.string("league.details"))
            #if os(iOS)
            .navigationSubtitle(detail.name)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                SessionsCloseToolbarItem()
            }
        }
    }

    private func row(_ icon: String, _ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
            Image(systemName: icon)
                .frame(width: 20)
                .foregroundStyle(brand.accentTextColor)
            Text(label)
                .foregroundStyle(Color.sessionsSubduedText)
            Spacer()
            Text(value)
                .multilineTextAlignment(.trailing)
        }
        .font(SessionsTypography.rowSubtitle)
    }
}

/// A league's fixtures, grouped by day, with a "my team" filter for members.
struct LeagueScheduleList: View {
    @Bindable var schedule: LeagueScheduleModel
    let memberTeams: [LeagueTeamRef]
    /// Every team in the league by name, so a filter picked from the
    /// standings (another team) reads in the picker too.
    var otherTeams: [(id: ID, name: String)] = []

    /// The filtered team when it isn't one of the viewer's own.
    private var filteredOtherTeam: (id: ID, name: String)? {
        guard let filter = schedule.teamFilter, !memberTeams.contains(where: { $0.id == filter }) else { return nil }
        return otherTeams.first { $0.id == filter }
    }

    @Environment(\.brandTheme) private var brand
    /// A game its row's press and hold opened (Open game).
    @State private var openedFixture: VerticalsRoute?

    var body: some View {
        list.opensVerticalsRoute($openedFixture)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            if !memberTeams.isEmpty || filteredOtherTeam != nil {
                Picker(L10n.string("league.schedule.filter"), selection: $schedule.teamFilter) {
                    Text(L10n.string("league.schedule.allTeams")).tag(ID?.none)
                    ForEach(memberTeams) { team in
                        Text(team.name).tag(ID?.some(team.id))
                    }
                    if let team = filteredOtherTeam {
                        Text(team.name).tag(ID?.some(team.id))
                    }
                }
                .pickerStyle(.menu)
            }

            let days = Dictionary(grouping: schedule.fixtures) { fixture in
                fixture.startAt.map { Calendar.current.startOfDay(for: $0) } ?? .distantFuture
            }
            let rounds = Self.roundHeadings(days)
            ForEach(days.keys.sorted(), id: \.self) { day in
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    VStack(alignment: .leading, spacing: 2) {
                        // "WEEK 6" over the night that starts a run of the
                        // round, as the league's own site groups its weeks.
                        if let round = rounds[day] {
                            Text(round)
                                .font(SessionsTypography.caption.weight(.bold))
                                .textCase(.uppercase)
                                .foregroundStyle(brand.accentTextColor)
                                .accessibilityAddTraits(.isHeader)
                        }
                        Text(day == .distantFuture
                            ? L10n.string("league.schedule.unscheduled")
                            : day.formatted(SessionsDateFormat.style().weekday(.wide).month(.wide).day()))
                            .font(SessionsTypography.caption.weight(.semibold))
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                    ForEach(days[day] ?? []) { fixture in
                        let answer = schedule.viewerAnswer(for: fixture)
                        VerticalsLink(.fixture(id: fixture.id, title: fixture.title)) {
                            FixtureRow(fixture: fixture, underDayHeader: day != .distantFuture, answer: answer)
                        }
                        .buttonStyle(.plain)
                        .fixtureAnswerControl(answer) { picked in
                            Task { await schedule.respond(picked, to: fixture) }
                        }
                        // A press and hold: the game's own card, larger, with
                        // Open game and the viewer's answer under it.
                        .fixturePeek(fixture, answer: answer, open: {
                            openedFixture = .fixture(id: fixture.id, title: fixture.title)
                        }) { picked in
                            Task { await schedule.respond(picked, to: fixture) }
                        }
                        .onAppear {
                            if fixture.id == schedule.fixtures.last?.id {
                                Task { await schedule.loadMore() }
                            }
                        }
                    }
                }
            }

            if schedule.isLoading {
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    if schedule.fixtures.isEmpty {
                        SkeletonText(characters: 20, font: SessionsTypography.caption.weight(.semibold))
                    }
                    ForEach(0..<(schedule.fixtures.isEmpty ? 4 : 1), id: \.self) { _ in
                        FixtureRowSkeleton()
                    }
                }
                .transition(.opacity)
            } else if schedule.fixtures.isEmpty {
                SessionsEmptyState(
                    L10n.string("league.schedule.empty"),
                    systemImage: "calendar",
                    compact: true
                )
                .transition(.sessionsCollapse)
            }
            if let error = schedule.error {
                SessionsInlineError(error)
            }
        }
        .sessionsAnimation(value: schedule.isLoading)
        .sessionsAnimation(value: schedule.error)
        .toast($schedule.toast)
        .task {
            await schedule.loadIfNeeded()
        }
    }
}

extension LeagueScheduleList {
    /// The round heading each day group starts with: the round its fixtures'
    /// names carry ("Week 6", from "Week 6 · Double Gym B"), on the first
    /// night of each run of the same round. Nothing for a day whose fixtures
    /// name no round, or that carries on the round before it.
    static func roundHeadings(_ days: [Date: [LeagueFixture]]) -> [Date: String] {
        var headings: [Date: String] = [:]
        var previous: String?
        for day in days.keys.sorted() {
            let round = day == .distantFuture
                ? nil
                : days[day]?.lazy.compactMap(\.label.round).first
            if let round, round != previous { headings[day] = round }
            previous = round
        }
        return headings
    }
}

/// The league page while it loads: the artwork header and the details card.
struct LeagueSkeleton: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                HStack(alignment: .top, spacing: SessionsSpacing.md) {
                    SkeletonView(cornerRadius: \.md).frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                        SkeletonText(characters: 18, font: SessionsTypography.sectionTitle)
                        SkeletonText(characters: 16, font: SessionsTypography.rowSubtitle)
                        SkeletonText(characters: 6, font: SessionsTypography.caption)
                    }
                }
                SessionsCard {
                    VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                        ForEach(0..<3, id: \.self) { _ in
                            SkeletonText(characters: 28, font: SessionsTypography.rowSubtitle)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    SkeletonText(characters: 8, font: SessionsTypography.sectionTitle)
                    SkeletonText(characters: 40, font: .body, lines: 3)
                }
            }
            .padding()
        }
        .scrollDisabled(true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.string("common.loading"))
    }
}

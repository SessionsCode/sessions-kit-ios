import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// One fixture: the two sides, when and where, the result, and — for a captain
/// of either side — reporting it. The web's account fixture page.
public struct FixtureView: View {
    let fixtureId: ID
    let title: String

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @State private var model: FixtureModel?
    @State private var reporting = false
    @State private var disputing = false
    @State private var addingSubstitute: FixtureLineup?
    /// The side whose team sheet is up (from its "View team"), and the side
    /// whose full team page is pushed — from the sheet's link, once the
    /// sheet has gone (`pendingTeamPage` holds it until then).
    @State private var showingLineup: FixtureLineup?
    @State private var pendingTeamPage: FixtureLineup?
    @State private var viewingTeam: FixtureLineup?

    public init(fixtureId: ID, title: String) {
        self.fixtureId = fixtureId
        self.title = title
    }

    public var body: some View {
        Group {
            if let model {
                LoadingView(model.status, retry: { Task { await model.load() } }) { detail in
                    content(detail, model: model)
                } empty: {
                    EmptyView()
                } skeleton: {
                    skeleton
                }
            } else {
                skeleton
            }
        }
        .background(brand.surfaceSecondaryBackground)
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        // Made on appear, not only in the task, so a kept answer draws on
        // the first frame rather than after a skeleton.
        .onAppear { if model == nil { model = FixtureModel(host: host, fixtureId: fixtureId) } }
        .task {
            let model = self.model ?? FixtureModel(host: host, fixtureId: fixtureId)
            self.model = model
            await model.load()
        }
    }

    @ViewBuilder
    private func content(_ detail: FixtureDetail, model: FixtureModel) -> some View {
        let fixture = detail.fixture
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                // The match card, as this fixture's headline: home on the
                // left, away on the right, the score (or the start time)
                // between them, the set chips beneath. Each side the viewer
                // may see the lineup of opens a menu from its badge and name
                // (a small "…" on the badge says so): its team, and adding
                // a substitute where they may.
                FixtureMatchCard(fixture: fixture, menus: teamMenus(detail, model: model))

                // Where, and the league. The date too, unless the match card
                // already says when it starts.
                let showsDate = fixture.startAt != nil && !FixtureCardCenter(fixture).showsStart
                if showsDate || fixture.whereLine != nil || detail.leagueName != nil {
                    SessionsCard {
                        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                            if showsDate, let start = fixture.startAt {
                                Label {
                                    Text(start.formatted(.dateTime.weekday(.wide).month().day().hour().minute()))
                                } icon: {
                                    Image(systemName: "calendar").foregroundStyle(brand.accentTextColor)
                                }
                            }
                            if let location = fixture.whereLine {
                                Label {
                                    VStack(alignment: .leading) {
                                        Text(location)
                                        if let address = detail.locationAddress {
                                            Text(address)
                                                .font(SessionsTypography.caption)
                                                .foregroundStyle(Color.sessionsSubduedText)
                                        }
                                    }
                                } icon: {
                                    Image(systemName: "mappin.and.ellipse").foregroundStyle(brand.accentTextColor)
                                }
                            }
                            if let league = detail.leagueName {
                                Label {
                                    Text(league)
                                } icon: {
                                    Image(systemName: "trophy").foregroundStyle(brand.accentTextColor)
                                }
                            }
                        }
                        .font(SessionsTypography.rowSubtitle)
                    }
                }

                // The set chips under the card already say each set's score;
                // the table is for the scores they don't show (periods).
                if detail.rows.count > 1, fixture.setScores.isEmpty {
                    VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                        SectionHeader(L10n.string("league.fixture.breakdown"))
                        SessionsCard(padding: 0) {
                            VStack(spacing: 0) {
                                ForEach(Array(detail.rows.enumerated()), id: \.offset) { index, row in
                                    if index > 0 { Divider() }
                                    HStack {
                                        Text(rowLabel(index, rules: detail.rules))
                                            .foregroundStyle(Color.sessionsSubduedText)
                                        Spacer()
                                        Text("\(row.home) – \(row.away)")
                                            .monospacedDigit()
                                    }
                                    .font(SessionsTypography.rowSubtitle)
                                    .padding(.horizontal, SessionsSpacing.md)
                                    .padding(.vertical, SessionsSpacing.sm)
                                }
                            }
                        }
                    }
                }

                if detail.isDisputed {
                    Label(
                        detail.disputeReason.map { L10n.format("leagues.dispute.underReviewWithReason %@", table: .leagues, $0) }
                            ?? L10n.string("leagues.dispute.underReview", table: .leagues),
                        systemImage: "exclamationmark.bubble"
                    )
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsWarningText)
                    .transition(.opacity)
                }

                if let viewer = detail.lineups.lazy.compactMap(\.viewerPlayer).first, viewer.canRespond {
                    FixtureAnswerCard(model: model, player: viewer)
                }
            }
            .padding()
            .animation(.default, value: detail.isDisputed)
        }
        .refreshable { await model.load() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if detail.viewerCanReport || detail.canDispute {
                VStack(spacing: SessionsSpacing.sm) {
                    if detail.viewerCanReport {
                        Button {
                            reporting = true
                        } label: {
                            Text(detail.hasResult
                                ? L10n.string("league.report.update")
                                : L10n.string("league.report.title"))
                        }
                        .buttonStyle(.sessions(detail.hasResult ? .secondary : .primary))
                    }
                    if detail.canDispute {
                        Button {
                            model.actionError = nil
                            disputing = true
                        } label: {
                            Text(L10n.string("leagues.dispute.action", table: .leagues))
                        }
                        .buttonStyle(.sessions(.secondary))
                    }
                }
                .padding()
                .background(.bar)
            }
        }
        .toast(Binding(get: { model.toast }, set: { model.toast = $0 }))
        .sheet(isPresented: $reporting) {
            ReportResultSheet(model: model, detail: detail)
                .brandedSheet(brand)
        }
        .sheet(isPresented: $disputing) {
            DisputeResultSheet(model: model, detail: detail)
                .brandedSheet(brand)
        }
        .sheet(item: $addingSubstitute) { lineup in
            AddSubstituteSheet(model: model, detail: detail, lineup: lineup)
                .brandedSheet(brand)
        }
        .sheet(item: $showingLineup, onDismiss: {
            // Push the team page only once the sheet is down.
            if let team = pendingTeamPage {
                pendingTeamPage = nil
                viewingTeam = team
            }
        }) { lineup in
            FixtureLineupSheet(model: model, teamId: lineup.teamId, onViewTeamPage: {
                pendingTeamPage = lineup
                showingLineup = nil
            })
            .brandedSheet(brand)
        }
        .navigationDestination(item: $viewingTeam) { lineup in
            TeamView(teamId: lineup.teamId, name: lineup.teamName)
        }
    }

    /// A menu for each side with a lineup the viewer may see: "View team"
    /// (the team sheet) always, then "Add a substitute" where the lineup's
    /// own footer offers it. A side without one stays plain.
    private func teamMenus(_ detail: FixtureDetail, model: FixtureModel) -> [ScoreSheet.Side: FixtureTeamMenu] {
        var menus: [ScoreSheet.Side: FixtureTeamMenu] = [:]
        for side in [ScoreSheet.Side.home, .away] {
            guard let lineup = detail.lineup(for: side) else { continue }
            let canAdd = lineup.viewerCanEdit && detail.substituteRoom(for: lineup) == .open && !model.isSubmitting
            menus[side] = FixtureTeamMenu(
                onViewTeam: { showingLineup = lineup },
                onAddSubstitute: canAdd ? {
                    model.actionError = nil
                    addingSubstitute = lineup
                } : nil
            )
        }
        return menus
    }

    /// The match card and the where card, in their real paddings.
    private var skeleton: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                FixtureMatchCardSkeleton()
                SessionsCard {
                    VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                        ForEach(0..<2, id: \.self) { index in
                            Label {
                                SkeletonText(characters: [18, 14][index], font: SessionsTypography.rowSubtitle)
                            } icon: {
                                Image(systemName: ["mappin.and.ellipse", "trophy"][index])
                                    .foregroundStyle(Color.sessionsSeparator)
                            }
                        }
                    }
                    .font(SessionsTypography.rowSubtitle)
                }
            }
            .padding()
        }
        .scrollDisabled(true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.string("common.loading"))
    }
}

func rowLabel(_ index: Int, rules: ScoreSheetRules) -> String {
    if rules.shape == .single { return L10n.string("league.score.row.score") }
    switch rules.periodKind {
    case "quarter": return String(format: L10n.string("league.score.row.quarter %lld"), index + 1)
    case "half": return String(format: L10n.string("league.score.row.half %lld"), index + 1)
    case "period": return String(format: L10n.string("league.score.row.period %lld"), index + 1)
    case "round": return String(format: L10n.string("league.score.row.round %lld"), index + 1)
    default: return String(format: L10n.string("league.score.row.set %lld"), index + 1)
    }
}

/// Played / forfeited / postponed, then the score grid for a played match —
/// the web's report outcome sheet.
struct ReportResultSheet: View {
    let model: FixtureModel
    let detail: FixtureDetail

    enum Choice: Hashable {
        case played, forfeit, postponed
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @State private var choice: Choice = .played
    @State private var sheet: ScoreSheet
    @State private var forfeitSide: FixtureModel.ForfeitSide?

    init(model: FixtureModel, detail: FixtureDetail) {
        self.model = model
        self.detail = detail
        _sheet = State(initialValue: ScoreSheet(rules: detail.rules))
    }

    private var homeName: String { detail.fixture.homeName ?? L10n.string("league.fixture.home") }
    private var awayName: String { detail.fixture.awayName ?? L10n.string("league.fixture.away") }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(L10n.string("league.report.outcome"), selection: $choice) {
                        Text(L10n.string("league.report.played")).tag(Choice.played)
                        Text(L10n.string("league.report.forfeit")).tag(Choice.forfeit)
                        Text(detail.isPostponed
                            ? L10n.string("league.report.unpostpone")
                            : L10n.string("league.report.postponed")).tag(Choice.postponed)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                switch choice {
                case .played:
                    scoreSection
                case .forfeit:
                    Section(L10n.string("league.report.whoForfeited")) {
                        Picker(L10n.string("league.report.whoForfeited"), selection: $forfeitSide) {
                            Text(homeName).tag(FixtureModel.ForfeitSide?.some(.home))
                            Text(awayName).tag(FixtureModel.ForfeitSide?.some(.away))
                            Text(L10n.string("league.report.bothForfeited")).tag(FixtureModel.ForfeitSide?.some(.both))
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                case .postponed:
                    Section {
                        Text(detail.isPostponed
                            ? L10n.string("league.report.unpostponeHelp")
                            : L10n.string("league.report.postponedHelp"))
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                }

                if let error = model.actionError {
                    Section {
                        SessionsInlineError(error)
                    }
                }
            }
            .brandedSheetSurface(brand)
            .navigationTitle(detail.hasResult ? L10n.string("league.report.update") : L10n.string("league.report.title"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save")) {
                        Task {
                            if await save() { dismiss() }
                        }
                    }
                    .disabled(!canSave || model.isSubmitting)
                }
            }
        }
    }

    private var scoreSection: some View {
        ScoreGridSection(sheet: $sheet, rules: detail.rules, homeName: homeName, awayName: awayName)
    }

    private var canSave: Bool {
        switch choice {
        case .played: return sheet.isReady
        case .forfeit: return forfeitSide != nil
        case .postponed: return true
        }
    }

    private func save() async -> Bool {
        switch choice {
        case .played: return await model.reportScore(sheet)
        case .forfeit: return await model.reportForfeit(forfeitSide ?? .both)
        case .postponed: return await model.setPostponed(!detail.isPostponed)
        }
    }
}

/// The rows a captain types a result into — one per set or period, a column
/// per side — shared by the report sheet and the dispute sheet. Seeded with a
/// recorded result (a dispute), a changed cell shows the recorded number
/// struck through under the new one, the web grid's diff.
struct ScoreGridSection: View {
    @Binding var sheet: ScoreSheet
    let rules: ScoreSheetRules
    let homeName: String
    let awayName: String

    @Environment(\.brandTheme) private var brand
    /// The cell being typed in, and each cell's selection: a tapped cell
    /// selects its number, so typing replaces it (the web cell's `select()`) —
    /// correcting "25" to "23" must not give "2523".
    @FocusState private var focused: Cell?
    @State private var selections: [Cell: TextSelection] = [:]

    struct Cell: Hashable {
        let row: Int
        let side: ScoreSheet.Side
    }

    var body: some View {
        Section {
            HStack {
                Text("").frame(maxWidth: .infinity, alignment: .leading)
                Text(homeName).frame(width: 88).lineLimit(1)
                Text(awayName).frame(width: 88).lineLimit(1)
            }
            .font(SessionsTypography.caption.weight(.semibold))
            .foregroundStyle(Color.sessionsSubduedText)
            .accessibilityHidden(true)

            ForEach(sheet.rows.indices, id: \.self) { index in
                HStack {
                    Text(rowLabel(index, rules: rules))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    scoreField(index: index, side: .home)
                    scoreField(index: index, side: .away)
                }
                .swipeActions {
                    if sheet.canChangeRowCount, sheet.rows.count > 1 {
                        Button(L10n.string("league.score.removeRow"), role: .destructive) {
                            sheet.removeRow(at: index)
                        }
                    }
                }
            }

            if sheet.canChangeRowCount {
                Button(L10n.string("league.score.addRow")) { sheet.addRow() }
            }
        } footer: {
            if rules.shape != .single {
                let totals = sheet.totals
                Text(String(format: L10n.string("league.score.totals %lld %lld"), totals.home, totals.away))
            }
        }
    }

    private func scoreField(index: Int, side: ScoreSheet.Side) -> some View {
        let recorded = sheet.recorded(row: index, side: side)
        let team = side == .home ? homeName : awayName
        return VStack(spacing: 2) {
            let cell = Cell(row: index, side: side)
            TextField("0", text: Binding(
                get: { side == .home ? sheet.rows[index].home : sheet.rows[index].away },
                set: { sheet.update(row: index, side: side, value: $0) }
            ), selection: Binding(
                get: { selections[cell] },
                set: { selections[cell] = $0 }
            ))
            .focused($focused, equals: cell)
            .onChange(of: focused) { _, now in
                guard now == cell else { return }
                let text = side == .home ? sheet.rows[index].home : sheet.rows[index].away
                selections[cell] = TextSelection(range: text.startIndex..<text.endIndex)
            }
            #if os(iOS)
            .keyboardType(.numberPad)
            #endif
            .multilineTextAlignment(.center)
            .font(SessionsTypography.numberMedium.monospacedDigit())
            .padding(.vertical, SessionsSpacing.xs)
            .background(
                recorded == nil ? Color.sessionsSecondaryBackground : brand.accentColor.opacity(0.14),
                in: RoundedRectangle(cornerRadius: brand.radii.nested.sm)
            )
            .accessibilityLabel("\(rowLabel(index, rules: rules)), \(team)")
            // The diff is the point of the dispute grid: say it with the value,
            // not as a hint VoiceOver may never read.
            .accessibilityValue(recorded.map {
                let now = side == .home ? sheet.rows[index].home : sheet.rows[index].away
                return "\(now), " + L10n.format("leagues.dispute.recordedValue %@", table: .leagues, $0)
            } ?? (side == .home ? sheet.rows[index].home : sheet.rows[index].away))
            if let recorded {
                Text(recorded)
                    .font(SessionsTypography.caption.monospacedDigit())
                    .strikethrough()
                    .foregroundStyle(Color.sessionsSubduedText)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: 88)
    }
}

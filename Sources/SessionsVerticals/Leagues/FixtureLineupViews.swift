import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// "Your answer for this game": the viewer's own playing / absent / unsure,
/// above the lineup it moves. Intent only — it books and cancels nothing.
struct FixtureAnswerCard: View {
    let model: FixtureModel
    let player: FixtureLineup.Player

    @Environment(\.brandTheme) private var brand

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @ViewBuilder
    private var answerChips: some View {
        ForEach(FixtureAnswer.allCases, id: \.self) { answer in
            let selected = player.answer == answer
            Button {
                guard !selected else { return }
                Task { await model.respond(answer, for: player) }
            } label: {
                Label(answer.label, systemImage: answer.systemImage)
                    .labelStyle(.titleAndIcon)
                    .font(SessionsTypography.rowSubtitle.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.vertical, SessionsSpacing.xs)
                    .foregroundStyle(selected ? brand.accentOnColor : brand.accentTextColor)
                    .background(
                        selected ? brand.accentColor : brand.accentColor.opacity(0.1),
                        in: RoundedRectangle(cornerRadius: brand.radii.nested.button, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .disabled(model.isSubmitting)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }

    var body: some View {
        SessionsCard {
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                Text(L10n.string("leagues.answer.question", table: .leagues))
                    .font(SessionsTypography.rowTitleStrong)
                // Side by side when the three fit; stacked when a longer
                // label (French, large text) would not, and always at the
                // accessibility sizes. Labels never shrink to fit.
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: SessionsSpacing.sm) { answerChips }
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: SessionsSpacing.sm) { answerChips }
                        VStack(spacing: SessionsSpacing.sm) { answerChips }
                    }
                }
                if player.relayed {
                    Text(L10n.string("leagues.answer.relayed", table: .leagues))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
        }
    }
}

/// One side of the fixture: who is on it, what each has said, and — for a
/// captain of that side — answering for teammates and managing substitutes.
/// Where the viewer may read the answers (their own side, or staff) the
/// players are grouped under Playing, Unsure, Not playing and No answer,
/// each with its count, and the groups stand in for the attendance line; a
/// side whose answers stay private is a plain list under that line.
struct FixtureLineupSection: View {
    let model: FixtureModel
    let detail: FixtureDetail
    let lineup: FixtureLineup
    @Binding var adding: FixtureLineup?
    @Binding var removing: FixtureLineup.Player?
    @Environment(\.brandTheme) private var brand
    /// "Lineup · <Team>" over the counts. Off in the team sheet, whose
    /// title is the team; the counts stay.
    var showsHeading = true

    private var grouped: Bool { lineup.showsAnswers && !lineup.players.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            if showsHeading {
                SectionHeader(
                    L10n.format("leagues.lineup.heading %@", table: .leagues, lineup.teamName),
                    subtitle: lineup.summary
                )
            } else if !grouped, let summary = lineup.summary {
                Text(summary)
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
            if lineup.players.isEmpty {
                // A designed empty state: what fills the lineup, and — for a
                // captain — the way to add someone, under it.
                if lineup.viewerIsMember {
                    SessionsEmptyState(
                        L10n.string("leagues.lineup.emptyTitle", table: .leagues),
                        message: L10n.string("leagues.lineup.emptyMessage", table: .leagues),
                        systemImage: "person.2",
                        compact: true
                    )
                    if lineup.viewerCanEdit {
                        footer
                            .padding(.horizontal, SessionsSpacing.lg)
                    }
                } else {
                    SessionsEmptyState(
                        L10n.string("leagues.lineup.otherTeam", table: .leagues),
                        systemImage: "lock",
                        compact: true
                    )
                }
            } else if grouped {
                groups
            } else {
                players
            }
        }
    }

    /// The answer groups in order, each a small header with its count over
    /// its own card; a captain's footer in a card of its own under them.
    private var groups: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            ForEach(lineup.answerGroups, id: \.group) { entry in
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    HStack(spacing: SessionsSpacing.xs) {
                        Text(Self.title(entry.group))
                            .font(SessionsTypography.rowSubtitle.weight(.semibold))
                            .foregroundStyle(brand.surfacePrimaryText)
                        Text("\(entry.players.count)")
                            .font(SessionsTypography.rowSubtitle.monospacedDigit())
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                    .padding(.horizontal, SessionsSpacing.xs)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    SessionsCard(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(entry.players.enumerated()), id: \.element.id) { index, player in
                                if index > 0 { Divider().padding(.leading, 56) }
                                row(player, showsAnswer: false)
                                    .transition(.opacity.combined(with: .move(edge: .leading)))
                            }
                        }
                    }
                }
                .transition(.sessionsCollapse)
            }
            if lineup.viewerCanEdit {
                SessionsCard {
                    footer
                }
            }
        }
        .animation(.default, value: lineup.players)
    }

    static func title(_ group: FixtureLineup.AnswerGroup) -> String {
        switch group {
        case .playing: L10n.string("leagues.answer.playing", table: .leagues)
        case .unsure: L10n.string("leagues.answer.unsure", table: .leagues)
        case .notPlaying: L10n.string("leagues.lineup.group.notPlaying", table: .leagues)
        case .noAnswer: L10n.string("leagues.answer.awaiting", table: .leagues)
        }
    }

    private var players: some View {
        SessionsCard(padding: 0) {
            VStack(spacing: 0) {
                ForEach(Array(lineup.players.enumerated()), id: \.element.id) { index, player in
                    if index > 0 { Divider().padding(.leading, 56) }
                    row(player)
                        .transition(.opacity.combined(with: .move(edge: .leading)))
                }
                if lineup.viewerCanEdit {
                    Divider()
                    footer
                        .padding(SessionsSpacing.md)
                }
            }
            .animation(.default, value: lineup.players)
        }
    }

    @ViewBuilder
    private var footer: some View {
        switch detail.substituteRoom(for: lineup) {
        case .open:
            Button {
                model.actionError = nil
                adding = lineup
            } label: {
                Label(L10n.string("leagues.substitute.add", table: .leagues), systemImage: "person.badge.plus")
                    .font(SessionsTypography.rowTitle)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .disabled(model.isSubmitting)
        case .closed(let why):
            Text(why)
                .font(SessionsTypography.caption)
                .foregroundStyle(Color.sessionsSubduedText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// One player. In a grouped list the group says the answer, so the row
    /// drops its badge and keeps only a captain's having recorded it.
    private func row(_ player: FixtureLineup.Player, showsAnswer: Bool = true) -> some View {
        let canRemove = lineup.viewerCanEdit && player.isSubstitute
        let answersForTeammate = player.canRespond && !player.isViewer
        return HStack(alignment: .center, spacing: SessionsSpacing.md) {
            Avatar(name: player.name, url: player.photoURL, thumbHash: player.thumbHash, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(player.name).font(SessionsTypography.rowTitle)
                tags(player)
                if let line = player.absenceLine {
                    Text(line)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                if !showsAnswer, player.relayed, player.answer != nil {
                    Text(L10n.string("leagues.answer.relayed", table: .leagues))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
            Spacer(minLength: SessionsSpacing.sm)
            if showsAnswer {
                FixtureAnswerBadge(answer: player.answer, relayed: player.relayed)
            }
            if answersForTeammate || canRemove {
                Menu {
                    if answersForTeammate {
                        Section(L10n.format("leagues.answer.for %@", table: .leagues, player.name)) {
                            ForEach(FixtureAnswer.allCases, id: \.self) { answer in
                                Button {
                                    Task { await model.respond(answer, for: player) }
                                } label: {
                                    if player.answer == answer {
                                        Label(answer.label, systemImage: "checkmark")
                                    } else {
                                        Text(answer.label)
                                    }
                                }
                            }
                        }
                    }
                    if canRemove {
                        Button(role: .destructive) {
                            removing = player
                        } label: {
                            Label(L10n.string("leagues.substitute.removeItem", table: .leagues), systemImage: "person.badge.minus")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(L10n.format("leagues.lineup.actions %@", table: .leagues, player.name))
                .disabled(model.isSubmitting)
            }
        }
        .padding(.horizontal, SessionsSpacing.md)
        .padding(.vertical, SessionsSpacing.sm)
        .opacity(player.isSubdued ? 0.6 : 1)
    }

    private func tags(_ player: FixtureLineup.Player) -> some View {
        HStack(spacing: SessionsSpacing.xs) {
            if player.isViewer {
                Pill(L10n.string("leagues.you", table: .leagues), tint: .sessionsSubduedText)
            }
            if player.isSubstitute {
                Pill(L10n.string("team.role.substitute"), tint: .sessionsSubduedText)
            }
            if let tag = player.absenceTag {
                // Blue, the web's `info` absence tone: apart from the captain's tag and
                // never read as an alarm.
                Pill(tag, tint: .blue)
            }
        }
    }
}

/// One side's team for this game in a sheet, from its "View team" on the
/// fixture's match card: the team's name as the title, its players with
/// what each has said (grouped by answer where the viewer may read them),
/// a captain's "Add a substitute" footer and each player's actions, and a
/// link through to the full team page. It reads the side from the model on
/// every update, so an answer or a substitute shows at once.
struct FixtureLineupSheet: View {
    let model: FixtureModel
    let teamId: ID
    /// Leaves the sheet for the team's own page.
    var onViewTeamPage: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @State private var adding: FixtureLineup?
    @State private var removing: FixtureLineup.Player?
    @State private var confirmation: ConfirmationRequest?

    var body: some View {
        NavigationStack {
            Group {
                if let detail = model.detail, let lineup = detail.lineups.first(where: { $0.teamId == teamId }) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                            FixtureLineupSection(
                                model: model,
                                detail: detail,
                                lineup: lineup,
                                adding: $adding,
                                removing: $removing,
                                showsHeading: false
                            )
                            if let onViewTeamPage {
                                teamPageLink(onViewTeamPage)
                            }
                        }
                        .padding()
                    }
                    .navigationTitle(lineup.teamName)
                    .sheet(item: $adding) { lineup in
                        AddSubstituteSheet(model: model, detail: detail, lineup: lineup)
                            .brandedSheet(brand)
                    }
                }
            }
            .brandedSheetSurface(brand)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                SessionsCloseToolbarItem()
            }
        }
        // A row's "Remove substitute" asks first, through the shared confirmation.
        .onChange(of: removing) { _, player in
            guard let player else { return }
            removing = nil
            confirmation = model.removeSubstituteConfirmation(player)
        }
        .sessionsConfirmation($confirmation)
    }

    /// "Team page", a quiet row at the sheet's foot through to the team's
    /// own page.
    private func teamPageLink(_ open: @escaping () -> Void) -> some View {
        SessionsCard {
            Button(action: open) {
                HStack(spacing: SessionsSpacing.md) {
                    Label(L10n.string("leagues.fixture.teamPage", table: .leagues), systemImage: "person.2")
                        .font(SessionsTypography.rowTitle)
                        .foregroundStyle(brand.surfacePrimaryText)
                    Spacer(minLength: SessionsSpacing.sm)
                    Image(systemName: "chevron.right")
                        .font(SessionsTypography.caption.weight(.semibold))
                        .foregroundStyle(Color.sessionsSubduedText)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// What a player has said about a fixture, with "No answer" for silence.
struct FixtureAnswerBadge: View {
    let answer: FixtureAnswer?
    let relayed: Bool

    var body: some View {
        let tone: StatusBadge.Tone = switch answer {
        case .playing: .positive
        case .notPlaying: .critical
        case .unsure: .warning
        case nil: .neutral
        }
        StatusBadge(answer?.label ?? L10n.string("leagues.answer.awaiting", table: .leagues), tone: tone)
            .accessibilityHint(relayed ? L10n.string("leagues.answer.relayed", table: .leagues) : "")
    }
}

/// A captain recording someone filling in for one game: a name, and an email
/// so the game lands on their own schedule when they have an account.
struct AddSubstituteSheet: View {
    let model: FixtureModel
    let detail: FixtureDetail
    let lineup: FixtureLineup

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @State private var name = ""
    @State private var email = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L10n.string("leagues.substitute.namePlaceholder", table: .leagues), text: $name)
                        #if os(iOS)
                        .textContentType(.name)
                        #endif
                } header: {
                    Text(L10n.string("leagues.substitute.name", table: .leagues))
                }
                Section {
                    TextField(L10n.string("leagues.substitute.email", table: .leagues), text: $email)
                        #if os(iOS)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                } header: {
                    Text(L10n.string("leagues.substitute.email", table: .leagues))
                } footer: {
                    Text(L10n.string("leagues.substitute.emailHelp", table: .leagues))
                }
                if let rules = detail.substituteRules {
                    Section {
                        Text(rules)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                }
                if let error = model.actionError {
                    Section {
                        Label(error, systemImage: "exclamationmark.circle.fill")
                            .foregroundStyle(Color.sessionsCriticalText)
                    }
                }
            }
            .brandedSheetSurface(brand)
            .navigationTitle(L10n.string("leagues.substitute.add", table: .leagues))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text(L10n.string("leagues.substitute.add", table: .leagues)).font(SessionsTypography.rowTitleStrong)
                        Text(lineup.teamName)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if model.isSubmitting {
                        ProgressView()
                    } else {
                        Button(L10n.string("leagues.substitute.submit", table: .leagues)) {
                            Task {
                                if await model.addSubstitute(team: lineup, name: name, email: email) { dismiss() }
                            }
                        }
                        .disabled(name.nilIfBlank == nil)
                    }
                }
            }
        }
    }
}

/// A captain contesting the recorded result, in the two shapes a complaint
/// takes — the web's `DisputeResultSheet`. "The score is wrong" leads and
/// opens the score grid prefilled with the result on the board, so the
/// captain corrects the set they disagree with; the corrected line travels as
/// `sets` and an optional note as `reason`. "Something else" is the free-text
/// path for what a scoreline can't say, and needs its reason. The sheet is
/// the confirmation — its button repeats the verb.
struct DisputeResultSheet: View {
    let model: FixtureModel
    let detail: FixtureDetail

    enum Choice: Hashable {
        case score, other
    }

    /// The server's free-text cap on `reason` (the web's `DISPUTE_REASON_MAX`).
    static let reasonLimit = 5_000

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @State private var choice: Choice?
    @State private var sheet: ScoreSheet
    @State private var note = ""
    @State private var reason = ""

    init(model: FixtureModel, detail: FixtureDetail) {
        self.model = model
        self.detail = detail
        _sheet = State(initialValue: ScoreSheet(rules: detail.rules, recorded: detail.rows))
    }

    private var homeName: String { detail.fixture.homeName ?? L10n.string("league.fixture.home") }
    private var awayName: String { detail.fixture.awayName ?? L10n.string("league.fixture.away") }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    // Name the fixture: contesting a result is consequential
                    // enough to say which one, as the web sheet's subheading does.
                    Text(String(format: L10n.string("league.fixture.versus %@ %@"), homeName, awayName))
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(brand.surfacePrimaryText)
                    Text(L10n.string("leagues.dispute.body", table: .leagues))
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                Section {
                    option(
                        .score,
                        systemImage: "trophy",
                        title: L10n.string("leagues.dispute.optionScore", table: .leagues),
                        detail: detail.rows.isEmpty
                            ? L10n.string("leagues.dispute.detailScoreBlank", table: .leagues)
                            : L10n.string("leagues.dispute.detailScore", table: .leagues)
                    )
                    option(
                        .other,
                        systemImage: "flag",
                        title: L10n.string("leagues.dispute.optionOther", table: .leagues),
                        detail: L10n.string("leagues.dispute.detailOther", table: .leagues)
                    )
                }
                switch choice {
                case .score:
                    ScoreGridSection(sheet: $sheet, rules: detail.rules, homeName: homeName, awayName: awayName)
                    Section {
                        TextField(L10n.string("leagues.dispute.notePlaceholder", table: .leagues), text: limited($note), axis: .vertical)
                            .lineLimit(2...6)
                    } header: {
                        Text(L10n.string("leagues.dispute.noteLabel", table: .leagues))
                    }
                case .other:
                    Section {
                        TextField(L10n.string("leagues.dispute.reasonPlaceholder", table: .leagues), text: limited($reason), axis: .vertical)
                            .lineLimit(3...8)
                    } header: {
                        Text(L10n.string("leagues.dispute.reasonLabel", table: .leagues))
                    }
                case nil:
                    EmptyView()
                }
                if let error = model.actionError {
                    Section {
                        Label(error, systemImage: "exclamationmark.circle.fill")
                            .foregroundStyle(Color.sessionsCriticalText)
                    }
                }
                Section {
                    Button {
                        Task {
                            if await submit() { dismiss() }
                        }
                    } label: {
                        Text(L10n.string("leagues.dispute.submit", table: .leagues))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.sessions(.primary, isLoading: model.isSubmitting))
                    .disabled(choice == nil || model.isSubmitting)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .sessionsAnimation(value: choice)
            .brandedSheetSurface(brand)
            .navigationTitle(L10n.string("leagues.dispute.heading", table: .leagues))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { dismiss() }
                }
            }
        }
    }

    /// One kind of complaint, as a row that selects — the web's resource
    /// list with its selected mark.
    private func option(_ value: Choice, systemImage: String, title: String, detail: String) -> some View {
        Button {
            choice = value
            model.actionError = nil
        } label: {
            HStack(spacing: SessionsSpacing.md) {
                Image(systemName: systemImage)
                    .foregroundStyle(brand.accentTextColor)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(SessionsTypography.rowTitle)
                        .foregroundStyle(brand.surfacePrimaryText)
                    Text(detail)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                Spacer(minLength: 0)
                if choice == value {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(brand.accentTextColor)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(choice == value ? .isSelected : [])
    }

    /// Caps typed prose at the server's limit, so the captain finds out at
    /// the keystroke rather than at submit.
    private func limited(_ text: Binding<String>) -> Binding<String> {
        Binding(
            get: { text.wrappedValue },
            set: { text.wrappedValue = String($0.prefix(Self.reasonLimit)) }
        )
    }

    private func submit() async -> Bool {
        switch choice {
        case .score:
            return await model.dispute(correcting: sheet, note: note)
        case .other:
            return await model.dispute(reason: reason)
        case nil:
            return false
        }
    }
}

import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// The viewer's teams, for an account page. Renders nothing for a viewer on no
/// team (or signed out), so it can sit on any account screen.
public struct MyTeamsSection: View {
    /// Limit to teams playing this business's leagues (white-label); nil for
    /// every team (Go).
    let businessHandle: String?

    @Environment(VerticalsHost.self) private var host
    @State private var model: MyTeamsModel?
    /// What `model` was made for; a change makes a new one.
    @State private var modelKey: Bool?

    public init(businessHandle: String? = nil) {
        self.businessHandle = businessHandle
    }

    public var body: some View {
        // A VStack, not a Group: `.task` on a Group with no children never
        // runs, and this section starts out empty.
        VStack(alignment: .leading, spacing: 0) {
            if let model, case .loaded(let teams) = model.status, !teams.isEmpty {
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    SectionHeader(L10n.string("team.myTeams"))
                    ForEach(teams) { team in
                        VerticalsLink(.team(id: team.id, name: team.name)) {
                            TeamRow(team: team)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .modifier(SelfHidingSectionPadding())
            }
        }
        // Made on appear, not in the task, so a kept answer draws on the
        // first frame rather than after a skeleton.
        .onAppear { makeModel() }
        .task(id: host.isSignedIn) {
            await makeModel().load()
        }
    }

    @discardableResult
    private func makeModel() -> MyTeamsModel {
        if let model, modelKey == host.isSignedIn { return model }
        let model = MyTeamsModel(host: host, businessHandle: businessHandle)
        self.model = model
        modelKey = host.isSignedIn
        return model
    }
}

struct TeamRow: View {
    let team: TeamSummary

    @Environment(\.brandTheme) private var brand

    var body: some View {
        HStack(spacing: SessionsSpacing.md) {
            Avatar(name: team.name, size: 40, rounded: true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: SessionsSpacing.xs) {
                    Text(team.name).font(SessionsTypography.rowTitleStrong)
                    if team.isCaptain {
                        Pill(L10n.string("team.role.captain"))
                    }
                }
                Text(([L10n.players(team.playerCount)] + team.leagues)
                    .joined(separator: " · "))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .lineLimit(2)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.sessionsSubduedText)
        }
        .sessionsCardSurface(padding: SessionsSpacing.md)
    }
}

/// A team's roster, where it plays and how it stands, and — for members — an
/// invite link to share.
public struct TeamView: View {
    let teamId: ID
    let name: String

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @State private var model: TeamModel?
    @State private var settingAvailability: TeamDetail.Member?
    @State private var handingOver: TeamDetail.Member?
    @State private var updatingBranding = false

    public init(teamId: ID, name: String) {
        self.teamId = teamId
        self.name = name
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
        // The large header names the team; the bar takes the name over once
        // it scrolls away.
        .sessionsResourceTitle(model?.detail?.name ?? name) {
            Avatar(
                name: model?.detail?.name ?? name,
                url: model?.detail?.branding.icon?.url,
                size: 24,
                rounded: true
            )
        }
        // Made on appear, not only in the task, so a kept answer draws on
        // the first frame rather than after a skeleton.
        .onAppear { if model == nil { model = TeamModel(host: host, teamId: teamId) } }
        .task {
            let model = self.model ?? TeamModel(host: host, teamId: teamId)
            self.model = model
            await model.load()
        }
    }

    /// The team header and roster card, with placeholder rows in the
    /// roster's own avatar size and paddings.
    private var skeleton: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                    SkeletonView(cornerRadius: \.md).frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                        SkeletonText(characters: 14, font: SessionsTypography.pageTitle)
                        SkeletonText(characters: 9, font: SessionsTypography.rowSubtitle)
                    }
                }
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    SectionHeader(L10n.string("team.roster"))
                    SessionsCard(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(0..<5, id: \.self) { index in
                                if index > 0 { Divider().padding(.leading, 60) }
                                HStack(spacing: SessionsSpacing.md) {
                                    SkeletonView(cornerRadius: \.round).frame(width: 36, height: 36)
                                    SkeletonText(characters: 14, font: SessionsTypography.rowTitle)
                                    Spacer()
                                }
                                .padding(.horizontal, SessionsSpacing.md)
                                .padding(.vertical, SessionsSpacing.sm)
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .scrollDisabled(true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.string("common.loading"))
    }

    private func content(_ detail: TeamDetail, model: TeamModel) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                SessionsResourceHeader(detail.name, subtitle: L10n.players(detail.playerCount)) {
                    Avatar(
                        name: detail.name,
                        url: detail.branding.icon?.url,
                        thumbHash: detail.branding.icon?.thumbhash,
                        size: 64,
                        rounded: true
                    )
                }

                // The team's record in each league it plays, first: its
                // place, its figures and its last results.
                ForEach(detail.divisions) { division in
                    if let record = LeagueTeamRecord.find(teamIds: [detail.id], in: [division.asLeagueDivision]) {
                        LeagueTeamRecordCard(
                            heading: L10n.string("leagues.record.heading", table: .leagues),
                            record: detail.divisions.count > 1
                                ? record.named(division.leagueName ?? division.name)
                                : record,
                            shape: division.standingsTable,
                            isViewers: detail.isMember
                        )
                    }
                }

                if detail.isMember {
                    SessionsCard {
                        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                            Text(L10n.string("team.invite.title")).font(SessionsTypography.rowTitleStrong)
                            Text(L10n.string("team.invite.help"))
                                .font(SessionsTypography.rowSubtitle)
                                .foregroundStyle(Color.sessionsSubduedText)
                            TeamInviteButton(model: model)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    SectionHeader(L10n.string("team.roster"), subtitle: availabilitySummary(detail)) {
                        // A captain updates the team's settings from here.
                        if detail.isCaptain {
                            Button(L10n.string("league.team.update")) {
                                model.actionError = nil
                                updatingBranding = true
                            }
                            .font(SessionsTypography.caption.weight(.semibold))
                        }
                    }
                    SessionsCard(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(detail.members.enumerated()), id: \.element.id) { index, member in
                                if index > 0 { Divider().padding(.leading, 60) }
                                TeamMemberRow(
                                    member: member,
                                    detail: detail,
                                    onSetAvailability: { settingAvailability = member },
                                    onHandOver: { handingOver = member }
                                )
                            }
                        }
                        .animation(.default, value: detail.members)
                    }
                }

                ForEach(detail.divisions) { division in
                    VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                        SectionHeader(
                            division.leagueName ?? division.name,
                            subtitle: division.leagueName == nil ? nil : division.name
                        ) {
                            if let leagueId = division.leagueId {
                                VerticalsLink(.league(id: leagueId, name: division.leagueName ?? division.name)) {
                                    Text(L10n.string("team.viewLeague"))
                                        .font(SessionsTypography.caption.weight(.semibold))
                                }
                            }
                        }
                        // This page's team is tinted; "You" only when the viewer
                        // plays on it, and its own name isn't a link back here.
                        StandingsTable(
                            standings: division.standings,
                            shape: division.standingsTable,
                            highlighted: [detail.id],
                            highlightIsViewers: detail.isMember,
                            linksHighlightedTeams: false,
                            // "Open game" only for games the viewer's own team played.
                            viewerTeamIds: detail.isMember ? [detail.id] : []
                        )
                    }
                }
            }
            .padding()
        }
        .refreshable { await model.load() }
        .toolbar {
            if detail.isCaptain {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            model.actionError = nil
                            updatingBranding = true
                        } label: {
                            Label(L10n.string("leagues.branding.action", table: .leagues), systemImage: "pencil")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel(L10n.string("leagues.team.actions", table: .leagues))
                }
            }
        }
        .toast(Binding(get: { model.toast }, set: { model.toast = $0 }))
        .sheet(item: $settingAvailability) { member in
            TeamAvailabilitySheet(model: model, member: member)
                .brandedSheet(brand)
                .onAppear { model.actionError = nil }
        }
        .sheet(item: $handingOver) { member in
            TransferCaptaincySheet(model: model, member: member, leagues: detail.captainedLeagues)
                .brandedSheet(brand)
                .onAppear { model.actionError = nil }
        }
        .sheet(isPresented: $updatingBranding) {
            TeamBrandingSheet(model: model, branding: detail.branding)
                .brandedSheet(brand)
        }
    }

    /// "2 out" under the roster heading — who a captain can't count on.
    private func availabilitySummary(_ detail: TeamDetail) -> String? {
        let out = detail.members.filter { $0.absence != nil }.count
        return out == 0 ? nil : L10n.format("leagues.availability.outCount %lld", table: .leagues, out)
    }
}

/// A roster row: the player's photo, their role and absence, and — when the
/// viewer may act on them — setting availability and handing over captaincy.
struct TeamMemberRow: View {
    let member: TeamDetail.Member
    let detail: TeamDetail
    let onSetAvailability: () -> Void
    let onHandOver: () -> Void

    var body: some View {
        HStack(spacing: SessionsSpacing.md) {
            Avatar(name: member.name, url: member.photoURL, thumbHash: member.thumbHash, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: SessionsSpacing.xs) {
                    Text(member.name).font(SessionsTypography.rowTitle)
                    if member.isViewer {
                        Pill(L10n.string("leagues.you", table: .leagues), tint: .sessionsSubduedText)
                    }
                }
                if let absence = member.absence {
                    HStack(spacing: SessionsSpacing.xs) {
                        // Blue, the web's `info` absence tone.
                        Pill(absence.tag, tint: .blue)
                        if let line = absence.detail {
                            Text(line)
                                .font(SessionsTypography.caption)
                                .foregroundStyle(Color.sessionsSubduedText)
                                .lineLimit(2)
                        }
                    }
                }
            }
            Spacer()
            switch member.role {
            case "captain": Pill(L10n.string("team.role.captain"))
            case "substitute": Pill(L10n.string("team.role.substitute"), tint: .sessionsSubduedText)
            default: EmptyView()
            }
            let canSet = detail.canSetAvailability(for: member)
            let canHandOver = detail.canHandOver(to: member)
            if canSet || canHandOver {
                Menu {
                    if canSet {
                        Button(action: onSetAvailability) {
                            Label(
                                member.isViewer
                                    ? L10n.string("leagues.availability.ownAction", table: .leagues)
                                    : L10n.string("leagues.availability.action", table: .leagues),
                                systemImage: "person.badge.clock"
                            )
                        }
                    }
                    if canHandOver {
                        Button(action: onHandOver) {
                            Label(L10n.string("leagues.handOver.action", table: .leagues), systemImage: "person.2.badge.gearshape")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(Color.sessionsSubduedText)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(L10n.format("leagues.lineup.actions %@", table: .leagues, member.name))
            }
        }
        .padding(.horizontal, SessionsSpacing.md)
        .padding(.vertical, SessionsSpacing.xs)
    }
}

struct TeamInviteButton: View {
    let model: TeamModel

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
            if let url = model.inviteURL {
                ShareLink(item: url, message: Text(L10n.string("team.invite.message"))) {
                    Label(L10n.string("team.invite.share"), systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.sessions(.primary))
            } else {
                Button {
                    Task { await model.createInvite() }
                } label: {
                    Label(L10n.string("team.invite.create"), systemImage: "link")
                }
                .buttonStyle(.sessions(.secondary, isLoading: model.isCreatingInvite))
            }
            if let error = model.error {
                SessionsInlineError(error)
            }
        }
        .sessionsAnimation(value: model.error)
    }
}

extension TeamDetail.Division {
    /// The division as the league's tables read it, for the record card.
    var asLeagueDivision: LeagueDivision {
        LeagueDivision(id: id, name: name, teamIds: Set(standings.map(\.teamId)), standings: standings)
    }
}

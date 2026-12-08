import SwiftUI
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

// MARK: - Model

/// The invite a shared link names, as the accept screen reads it.
public struct TeamInviteDetail: Sendable, Hashable {
    public struct Teammate: Identifiable, Sendable, Hashable {
        public let id: ID
        public let name: String
        public let isCaptain: Bool
        public let isSubstitute: Bool
        public let photoURL: URL?
        public let thumbHash: String?
    }

    public let teamId: ID
    public let teamName: String
    public let inviterName: String?
    /// `pending`, `accepted`, `declined`.
    public let status: String
    /// The address an emailed invite was sent to; nil for a shared link.
    public let email: String?
    /// "Tuesday Rec · Riverside Sports", for each league the team plays.
    public let leagues: [String]
    /// Captain first, capped so the accept button stays on the first screen.
    public let roster: [Teammate]
    /// How many teammates the capped roster left out.
    public let rosterOverflow: Int
    /// The signed-in viewer is already on the team.
    public let viewerIsMember: Bool
    let viewerEmail: String?

    /// The invite was addressed to someone else — the server refuses that
    /// accept, so the screen says so instead of offering a button that fails.
    public var signedInAsSomeoneElse: Bool {
        guard status == "pending", let email, let viewerEmail else { return false }
        return email.trimmingCharacters(in: .whitespaces).lowercased()
            != viewerEmail.trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// How many teammates the invite screen lists before folding the rest.
    static let rosterLimit = 6

    init(_ invite: TeamInviteQuery.Data.Invite, viewerEmail: String?) {
        teamId = invite.team.id
        teamName = invite.team.name
        inviterName = invite.invitedBy?.name?.full?.nilIfBlank
        status = invite.status
        email = invite.email
        self.viewerEmail = viewerEmail
        viewerIsMember = invite.team.viewerMember != nil
        leagues = invite.team.divisions.compactMap { division in
            guard let activity = division.activity else { return division.name }
            return [activity.name, activity.business?.name].compactMap { $0 }.joined(separator: " · ")
        }
        // Alumni say nothing about who you'd be playing with; the captain —
        // whose invite this effectively is — leads.
        let active = invite.team.members
            .filter { $0.status != "alumnus" }
            .enumerated()
            .sorted { ($0.element.role == "captain" ? 0 : 1, $0.offset) < ($1.element.role == "captain" ? 0 : 1, $1.offset) }
            .map(\.element)
        roster = active.prefix(Self.rosterLimit).map {
            Teammate(
                id: $0.id,
                name: $0.participant.name,
                isCaptain: $0.role == "captain",
                isSubstitute: $0.role == "substitute",
                photoURL: $0.participant.avatar?.imageURL,
                thumbHash: $0.participant.avatar?.thumbhash
            )
        }
        rosterOverflow = max(0, active.count - Self.rosterLimit)
    }
}

@MainActor
@Observable
public final class TeamInviteModel {
    public enum Status: Sendable, Equatable {
        case loading
        case failed
        case notFound
        case loaded(TeamInviteDetail)
    }

    public private(set) var status: Status = .loading
    public private(set) var isAccepting = false
    /// The team the viewer just joined.
    public private(set) var joined: (id: ID, name: String)?
    public var error: String?

    private let host: VerticalsHost
    public let token: String

    public init(host: VerticalsHost, token: String) {
        self.host = host
        self.token = token
    }

    public var invite: TeamInviteDetail? {
        if case .loaded(let invite) = status { return invite }
        return nil
    }

    public func load() async {
        if invite == nil { status = .loading }
        do {
            let data = try await host.client.run(TeamInviteQuery(variables: .init(token: token)))
            guard let invite = data.teamInvite else {
                status = .notFound
                return
            }
            status = .loaded(TeamInviteDetail(invite, viewerEmail: data.me?.user?.email))
        } catch {
            if error.isCancellation { return }
            if invite == nil { status = .failed }
        }
    }

    /// What the sign-in sheet says it is for: joining this team. The screen
    /// re-reads once the viewer is in, so accepting is the next tap.
    public var signInPurpose: SignInPurpose? {
        guard let invite else { return nil }
        return SignInPurpose(
            heading: L10n.string("leagues.invite.signIn", table: .leagues),
            reason: L10n.format("leagues.invite.signInContext %@", table: .leagues, invite.teamName)
        )
    }

    public var isSignedIn: Bool { host.isSignedIn }

    public func accept() async {
        guard let invite, host.isSignedIn, !isAccepting else { return }
        isAccepting = true
        error = nil
        defer { isAccepting = false }
        do {
            let payload = try await host.client.run(
                AcceptTeamInviteMutation(variables: .init(token: token))
            ).acceptTeamInvite
            if let message = payload.errors.combinedMessage {
                error = message
                return
            }
            joined = (payload.team?.id ?? invite.teamId, payload.team?.name ?? invite.teamName)
        } catch {
            self.error = error.userFacingMessage
        }
    }
}

// MARK: - Views

/// The accept screen for a team invite link, in its own navigation stack so
/// "View your team" lands on the team. Present it as a sheet from wherever the
/// link was opened.
///
/// `onSignIn` is the presenter's: a sheet can't raise the app's sign-in sheet
/// over itself, so the presenter closes this one, signs the viewer in, and
/// opens the invite again once they are.
public struct TeamInviteSheet: View {
    let token: String
    let onSignIn: @MainActor (SignInPurpose) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand

    public init(token: String, onSignIn: @escaping @MainActor (SignInPurpose) -> Void) {
        self.token = token
        self.onSignIn = onSignIn
    }

    public var body: some View {
        NavigationStack {
            TeamInviteView(token: token, onSignIn: onSignIn, onClose: { dismiss() })
                .navigationTitle(L10n.string("leagues.invite.title", table: .leagues))
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    SessionsCloseToolbarItem()
                }
                .verticalsDestinations()
        }
        .brandedSheet(brand)
    }
}

public struct TeamInviteView: View {
    let token: String
    let onSignIn: @MainActor (SignInPurpose) -> Void
    let onClose: () -> Void

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @State private var model: TeamInviteModel?

    public init(
        token: String,
        onSignIn: @escaping @MainActor (SignInPurpose) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.token = token
        self.onSignIn = onSignIn
        self.onClose = onClose
    }

    public var body: some View {
        ScrollView {
            Group {
                if let model {
                    content(model)
                } else {
                    TeamInviteSkeleton()
                }
            }
            .padding(SessionsSpacing.lg)
            .frame(maxWidth: .infinity)
        }
        .background(brand.surfaceSecondaryBackground)
        .animation(.default, value: model?.status)
        // Fetched anonymously first; signing in from here doesn't navigate,
        // so read the invite again as the viewer once they have.
        .task(id: host.isSignedIn) {
            let model = self.model ?? TeamInviteModel(host: host, token: token)
            self.model = model
            await model.load()
        }
    }

    @ViewBuilder
    private func content(_ model: TeamInviteModel) -> some View {
        switch model.status {
        case .loading:
            TeamInviteSkeleton()
        case .failed:
            InviteMessage(
                systemImage: "exclamationmark.triangle",
                title: L10n.string("leagues.invite.error.heading", table: .leagues),
                message: L10n.string("leagues.invite.error.text", table: .leagues)
            ) {
                Button(L10n.string("leagues.invite.error.retry", table: .leagues)) {
                    Task { await model.load() }
                }
                .buttonStyle(.sessions(.secondary))
            }
        case .notFound:
            InviteMessage(
                systemImage: "link.badge.plus",
                title: L10n.string("leagues.invite.notFound.heading", table: .leagues),
                message: L10n.string("leagues.invite.notFound.text", table: .leagues)
            ) { EmptyView() }
        case .loaded(let invite):
            if let joined = model.joined {
                InviteMessage(
                    systemImage: "checkmark.circle.fill",
                    tint: .sessionsPositiveText,
                    title: L10n.format("leagues.invite.success.heading %@", table: .leagues, joined.name),
                    message: L10n.string("leagues.invite.success.text", table: .leagues)
                ) {
                    VerticalsLink(.team(id: joined.id, name: joined.name)) {
                        Text(L10n.string("leagues.invite.viewTeam", table: .leagues))
                    }
                    .buttonStyle(.sessions(.primary))
                }
            } else if model.isSignedIn, invite.viewerIsMember {
                InviteMessage(
                    systemImage: "person.2.fill",
                    title: L10n.format("leagues.invite.member.heading %@", table: .leagues, invite.teamName),
                    message: L10n.string("leagues.invite.member.text", table: .leagues)
                ) {
                    VerticalsLink(.team(id: invite.teamId, name: invite.teamName)) {
                        Text(L10n.string("leagues.invite.viewTeam", table: .leagues))
                    }
                    .buttonStyle(.sessions(.primary))
                }
            } else if invite.status != "pending" {
                InviteMessage(
                    systemImage: "clock.badge.xmark",
                    title: L10n.string("leagues.invite.inactive.heading", table: .leagues),
                    message: L10n.string("leagues.invite.inactive.text", table: .leagues)
                ) { EmptyView() }
            } else {
                pending(invite, model: model)
            }
        }
    }

    private func pending(_ invite: TeamInviteDetail, model: TeamInviteModel) -> some View {
        VStack(spacing: SessionsSpacing.lg) {
            VStack(spacing: SessionsSpacing.sm) {
                Avatar(name: invite.teamName, size: 72, rounded: true)
                Text(L10n.format("leagues.invite.heading %@", table: .leagues, invite.teamName))
                    .font(SessionsTypography.pageTitle)
                    .multilineTextAlignment(.center)
                Text(invite.inviterName.map { L10n.format("leagues.invite.invitedBy %@", table: .leagues, $0) }
                    ?? L10n.string("leagues.invite.invited", table: .leagues))
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .multilineTextAlignment(.center)
                ForEach(invite.leagues, id: \.self) { league in
                    Label(league, systemImage: "trophy")
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }

            if let error = model.error {
                Label(error, systemImage: "exclamationmark.circle.fill")
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsCriticalText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .sessionsCardSurface(padding: SessionsSpacing.md)
            }

            roster(invite)

            if model.isSignedIn, invite.signedInAsSomeoneElse {
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    Text(L10n.format("leagues.invite.wrongAccount.heading %@", table: .leagues, invite.email ?? ""))
                        .font(SessionsTypography.rowTitleStrong)
                    Text(L10n.format("leagues.invite.wrongAccount.text %@", table: .leagues, invite.email ?? ""))
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .sessionsCardSurface(padding: SessionsSpacing.md)
            }

            VStack(spacing: SessionsSpacing.sm) {
                if !model.isSignedIn {
                    Button(L10n.string("leagues.invite.signIn", table: .leagues)) {
                        if let purpose = model.signInPurpose { onSignIn(purpose) }
                    }
                        .buttonStyle(.sessions(.primary))
                } else if !invite.signedInAsSomeoneElse {
                    Button(L10n.string("leagues.invite.accept", table: .leagues)) {
                        Task { await model.accept() }
                    }
                    .buttonStyle(.sessions(.primary, isLoading: model.isAccepting))
                    .disabled(model.isAccepting)
                }
                // There is nothing to decline server-side: an invite left
                // unaccepted simply stays unused.
                Button(L10n.string("leagues.invite.notNow", table: .leagues)) { onClose() }
                    .buttonStyle(.sessions(.secondary))
            }
        }
    }

    @ViewBuilder
    private func roster(_ invite: TeamInviteDetail) -> some View {
        if invite.roster.isEmpty {
            // "You'd be the first" is a reason to accept, where a gap reads
            // as a screen that failed to load.
            Text(L10n.string("leagues.invite.rosterEmpty", table: .leagues))
                .font(SessionsTypography.rowSubtitle)
                .foregroundStyle(Color.sessionsSubduedText)
                .multilineTextAlignment(.center)
        } else {
            VStack(spacing: SessionsSpacing.xs) {
                SessionsCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(invite.roster.enumerated()), id: \.element.id) { index, teammate in
                            if index > 0 { Divider().padding(.leading, 56) }
                            HStack(spacing: SessionsSpacing.md) {
                                Avatar(name: teammate.name, url: teammate.photoURL, thumbHash: teammate.thumbHash, size: 32)
                                Text(teammate.name).font(SessionsTypography.rowTitle)
                                Spacer()
                                if teammate.isCaptain {
                                    Pill(L10n.string("team.role.captain"))
                                } else if teammate.isSubstitute {
                                    Pill(L10n.string("team.role.substitute"), tint: .sessionsSubduedText)
                                }
                            }
                            .padding(.horizontal, SessionsSpacing.md)
                            .padding(.vertical, SessionsSpacing.sm)
                        }
                    }
                }
                if invite.rosterOverflow > 0 {
                    Text(String(localized: "leagues.invite.rosterMore \(invite.rosterOverflow)", table: "Leagues", bundle: .module))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
        }
    }
}

/// A centred icon, heading, message and action — the invite's end states.
private struct InviteMessage<Actions: View>: View {
    let systemImage: String
    var tint: Color?
    let title: String
    let message: String
    @ViewBuilder let actions: () -> Actions

    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(spacing: SessionsSpacing.md) {
            Image(systemName: systemImage)
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(tint ?? brand.accentTextColor)
                .padding(.bottom, SessionsSpacing.xs)
            Text(title)
                .font(SessionsTypography.sectionTitle)
                .multilineTextAlignment(.center)
            Text(message)
                .font(SessionsTypography.rowSubtitle)
                .foregroundStyle(Color.sessionsSubduedText)
                .multilineTextAlignment(.center)
            actions()
                .padding(.top, SessionsSpacing.sm)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, SessionsSpacing.xxl)
    }
}

/// The pending invite's shape while it loads: mark, heading, line, roster rows
/// and the action.
private struct TeamInviteSkeleton: View {
    var body: some View {
        VStack(spacing: SessionsSpacing.lg) {
            VStack(spacing: SessionsSpacing.sm) {
                SkeletonView(cornerRadius: \.full)
                    .frame(width: 72, height: 72)
                // The heading and the inviter line in their own fonts.
                SkeletonText(characters: 18, font: SessionsTypography.pageTitle)
                SkeletonText(characters: 24, font: SessionsTypography.rowSubtitle)
            }
            SessionsCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { index in
                        if index > 0 { Divider().padding(.leading, 56) }
                        HStack(spacing: SessionsSpacing.md) {
                            SkeletonView(cornerRadius: \.full).frame(width: 32, height: 32)
                            SkeletonText(characters: 14, font: SessionsTypography.rowTitle)
                            Spacer()
                        }
                        .padding(.horizontal, SessionsSpacing.md)
                        .padding(.vertical, SessionsSpacing.sm)
                    }
                }
            }
            SkeletonView(cornerRadius: \.button).frame(height: 50)
        }
        .accessibilityHidden(true)
    }
}

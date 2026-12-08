import Foundation
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

/// One row of a challenge's public board.
struct ChallengeBoardEntry: Sendable, Hashable {
    let rank: Int
    let completedSessionCount: Int
    let completed: Bool
    let displayName: String
    let anonymous: Bool

    var name: String { anonymous ? L10n.Challenges.anonymousEntrant : displayName }
}

/// The viewer's own board row, from their registration — the per-viewer
/// identification the shared board payload deliberately doesn't carry.
struct ChallengeViewerEntry: Sendable, Hashable {
    let rank: Int
    let won: Bool
    let completedSessionCount: Int
    let displayName: String
    let anonymous: Bool

    var name: String { anonymous ? L10n.Challenges.anonymousEntrant : displayName }
}

/// Everything the details screen paints, from the public half.
struct ChallengeDetail: Sendable, Hashable {
    let id: ID
    let name: String
    let description: String?
    let startAt: Date
    let endAt: Date
    let sessionCount: Int
    let registrationCount: Int
    /// The board is on show: a non-public challenge has no board, whatever
    /// its own setting says.
    let showsLeaderboard: Bool
    /// `FIRST_NAME`, `FULL_NAME` or `ALIAS` — how an entrant is listed.
    let leaderboardNameDisplay: String
    /// The board shows names the members choose (`ALIAS`), so one without an
    /// alias is listed as Anonymous.
    var showsAliases: Bool { showsLeaderboard && leaderboardNameDisplay == "ALIAS" }
    let leaderboard: [ChallengeBoardEntry]
    let appearance: ChallengeAppearance
    /// The challenge's business's vocabulary — what the goal counts.
    let vocabulary: BusinessVocabulary

    /// What the join sheet restates.
    var joinSheet: ChallengeJoinSheetChallenge {
        ChallengeJoinSheetChallenge(
            id: id,
            name: name,
            description: description,
            startAt: startAt,
            endAt: endAt,
            sessionCount: sessionCount,
            registrationCount: registrationCount,
            showsLeaderboard: showsLeaderboard,
            leaderboardNameDisplay: leaderboardNameDisplay
        )
    }
}

/// The signed-in viewer's registration on one challenge.
struct ChallengeViewerRegistration: Sendable, Hashable {
    let id: ID
    let alias: String?
    let completedSessionCount: Int
    let remainingSessionCount: Int
    let fraction: Double
    let completed: Bool
    let completedAt: Date?
    let entry: ChallengeViewerEntry?
    /// The days they turned up, over the challenge's window.
    let attendance: ChallengeAttendance?
}

extension ChallengeBoardEntry {
    /// The board minus the viewer's own row, for a board that pins that row
    /// above it (`withoutViewerEntry`): the FIRST row matching their rank,
    /// count and display name — with ties sharing a name and a count, the
    /// removed row is interchangeable with theirs.
    static func without(_ viewer: ChallengeViewerEntry?, in entries: [ChallengeBoardEntry]) -> [ChallengeBoardEntry] {
        guard let viewer,
              let index = entries.firstIndex(where: {
                  $0.rank == viewer.rank
                      && $0.completedSessionCount == viewer.completedSessionCount
                      && $0.displayName == viewer.displayName
              })
        else { return entries }
        var remaining = entries
        remaining.remove(at: index)
        return remaining
    }
}

/// Loads one challenge by id — the public half and the viewer's own half in
/// parallel, as the web's details page does — and owns the join action.
@MainActor
@Observable
public final class ChallengeDetailModel {
    private(set) var status: LoadStatus<ChallengeDetail> = .idle
    private(set) var registration: ChallengeViewerRegistration?
    private(set) var isJoining = false
    private(set) var joinError: String?
    /// The join sheet on show — opened by Join once the viewer is signed in.
    var joining: ChallengeJoinSheetChallenge?
    /// What the last join or name save did, for the toast.
    var toast: Toast?
    private(set) var isSavingName = false
    private(set) var nameError: String?

    let challengeId: ID
    private let host: VerticalsHost

    public init(host: VerticalsHost, challengeId: ID) {
        self.host = host
        self.challengeId = challengeId
        // Opens on the challenge, and the viewer's place in it, as they were
        // last time; `load` refreshes both in place.
        if let challenge = host.client.cached(ChallengeDetailQuery(variables: .init(id: challengeId)))?.challenge {
            status = .loaded(Self.detail(challenge))
            registration = host.client.cached(ChallengeViewerRegistrationsQuery())?.me?.challengeRegistrations.nodes
                .first { $0.challenge.id == challengeId }
                .map(Self.registration)
        }
    }

    func load() async {
        if case .loaded = status {} else { status = .loading }
        let client = host.client
        let id = challengeId
        async let publicHalf = client.run(ChallengeDetailQuery(variables: .init(id: id)))
        async let viewerHalf = client.run(ChallengeViewerRegistrationsQuery())
        do {
            let data = try await publicHalf
            // The viewer half is best-effort: a failure leaves the challenge
            // on screen with the join panel, rather than an error page.
            let viewer = try? await viewerHalf
            registration = viewer?.me?.challengeRegistrations.nodes
                .first { $0.challenge.id == challengeId }
                .map(Self.registration)
            guard let challenge = data.challenge else {
                status = .failed("not-found")
                return
            }
            status = .loaded(Self.detail(challenge))
        } catch {
            _ = try? await viewerHalf
            if case .loaded = status { return }
            status = error.isCancellation ? .idle : .failed(error.sessionsFriendlyMessage)
        }
    }

    var isNotFound: Bool {
        if case .failed(let reason) = status { return reason == "not-found" }
        return false
    }

    /// The viewer's place on the board: their own row's rank. Null when they
    /// have no row yet (no qualifying attendance).
    var viewerRank: Int? { registration?.entry?.rank }

    /// Opens the join sheet — after sign-in, for a visitor — as the web's
    /// `openJoinSheet` does. A viewer who turns out to be registered already
    /// (the refetch after signing in found them) gets no sheet.
    /// Whether to offer "Choose your leaderboard name": the viewer is in, the
    /// board shows aliases, and they have none — signed up by buying a pass,
    /// which brings no alias, so the board lists them as Anonymous.
    var needsLeaderboardName: Bool {
        guard case .loaded(let challenge) = status, let registration else { return false }
        return challenge.showsAliases && registration.alias?.nilIfBlank == nil
    }

    func clearNameError() {
        nameError = nil
    }

    /// Sends the chosen name through the same `registerForChallenge` a join
    /// does, which fills in a missing alias. True once it's saved.
    func saveLeaderboardName(_ alias: String) async -> Bool {
        let alias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !alias.isEmpty, !isSavingName else { return false }
        isSavingName = true
        nameError = nil
        defer { isSavingName = false }
        do {
            let result = try await host.client.run(
                JoinChallengeMutation(variables: .init(challenge: EntityRef(id: challengeId), alias: alias))
            )
            if let message = result.registerForChallenge.errors.combinedMessage {
                nameError = message
                Haptics.notify(.error)
                return false
            }
            Haptics.notify(.success)
            await load()
            // Seen as well as felt — the haptic alone left a member unsure
            // the name had taken; the web says so in a toast too. Raised
            // after the refetch, which takes the card (and the sheet hung off
            // it) away, so it doesn't play out behind the sheet.
            toast = Toast(L10n.Challenges.nameSaved(alias))
            return true
        } catch {
            nameError = L10n.Challenges.nameFailed
            Haptics.notify(.error)
            return false
        }
    }

    func join() {
        host.whenSignedIn { [weak self] in
            guard let self else { return }
            Task {
                if case .loaded = self.status {} else { await self.load() }
                guard self.registration == nil, case .loaded(let challenge) = self.status else { return }
                self.joinError = nil
                self.joining = challenge.joinSheet
            }
        }
    }

    /// Registers the viewer, with the alias an alias board asked for.
    /// Returns whether it went through, so the sheet can close.
    func performJoin(alias: String?) async -> Bool {
        isJoining = true
        joinError = nil
        defer { isJoining = false }
        do {
            let result = try await host.client.run(
                JoinChallengeMutation(variables: .init(challenge: EntityRef(id: challengeId), alias: alias))
            )
            if let message = result.registerForChallenge.errors.combinedMessage {
                joinError = message
                Haptics.notify(.error)
                return false
            }
            Haptics.notify(.success)
            if case .loaded(let challenge) = status {
                toast = Toast(L10n.Challenges.joined(challenge.name))
            }
            // Refetch both halves, so the count and the board pick up the
            // new entrant.
            await load()
            return true
        } catch {
            if error.isCancellation { return false }
            joinError = L10n.Challenges.errorDescription
            Haptics.notify(.error)
            return false
        }
    }

    private static func detail(_ challenge: ChallengeDetailQuery.Data.Challenge) -> ChallengeDetail {
        ChallengeDetail(
            id: challenge.id,
            name: challenge.name,
            description: challenge.description?.nilIfBlank,
            startAt: challenge.startAt.date,
            endAt: challenge.endAt.date,
            sessionCount: challenge.sessionCount,
            registrationCount: challenge.registrationCount,
            showsLeaderboard: challenge.isPublic && challenge.leaderboardEnabled,
            leaderboardNameDisplay: challenge.leaderboardNameDisplay,
            leaderboard: challenge.leaderboard.map {
                ChallengeBoardEntry(
                    rank: $0.rank,
                    completedSessionCount: $0.completedSessionCount,
                    completed: $0.completed,
                    displayName: $0.displayName,
                    anonymous: $0.anonymous
                )
            },
            appearance: ChallengeAppearance(challenge),
            vocabulary: BusinessVocabulary(
                structures: challenge.business.structures,
                activityTypes: challenge.business.activityTypes
            )
        )
    }

    private static func registration(_ node: ChallengeViewerRegistrationData) -> ChallengeViewerRegistration {
        ChallengeViewerRegistration(
            id: node.id,
            alias: node.alias,
            completedSessionCount: node.progress.completedSessionCount,
            remainingSessionCount: node.progress.remainingSessionCount,
            fraction: node.progress.percentComplete,
            completed: node.progress.completed,
            completedAt: node.completedAt?.date,
            entry: node.leaderboardEntry.map {
                ChallengeViewerEntry(
                    rank: $0.rank,
                    won: $0.won,
                    completedSessionCount: $0.completedSessionCount,
                    displayName: $0.displayName,
                    anonymous: $0.anonymous
                )
            },
            attendance: node.attendance
        )
    }
}

/// Mints (or reuses) the private share link for a completed challenge — the
/// web's celebration and medal-shelf flow — for the system share sheet.
@MainActor
@Observable
final class AchievementShareModel {
    /// The link to hand the share sheet; set once minted, cleared on dismiss.
    var sharing: SharedLink?
    private(set) var isSharing = false
    private(set) var error: String?

    struct SharedLink: Identifiable, Sendable {
        let url: URL
        var id: String { url.absoluteString }
    }

    private let client: GraphQLClient

    init(client: GraphQLClient) {
        self.client = client
    }

    /// The achievement descriptor `createAchievementShare` takes for a
    /// completed challenge: `c_` and the registration's own row id.
    static func achievementId(registration: ID) -> String {
        let raw = registration.rawValue
        let row = raw.hasPrefix("gid://") ? String(raw.split(separator: "/").last ?? "") : raw
        return "c_\(row)"
    }

    func share(registration: ID) async {
        guard !isSharing else { return }
        isSharing = true
        error = nil
        defer { isSharing = false }
        do {
            let result = try await client.run(
                CreateAchievementShareMutation(
                    variables: .init(achievement: Self.achievementId(registration: registration))
                )
            )
            let payload = result.createAchievementShare
            guard payload.errors.isEmpty,
                  let share = payload.share,
                  let url = URL(string: share.url.go)
            else {
                error = L10n.Challenges.shareError
                Haptics.notify(.error)
                return
            }
            sharing = SharedLink(url: url)
        } catch {
            self.error = L10n.Challenges.shareError
            Haptics.notify(.error)
        }
    }
}

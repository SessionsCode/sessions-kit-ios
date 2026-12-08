#if canImport(UIKit)
import Foundation
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

@MainActor
@Observable
public final class ChallengesModel {
    var status: LoadStatus<[ChallengeItem]> = .idle

    public struct ChallengeItem: Identifiable, Sendable, Hashable {
        public let id: ID
        let name: String
        let description: String?
        let startAt: Date
        let endAt: Date
        let goalSessionCount: Int
        let active: Bool
        var participantCount: Int
        /// Viewer progress when registered; `nil` when not joined / signed out.
        var progress: Progress?

        var isJoined: Bool { progress != nil }

        public struct Progress: Sendable, Hashable {
            let completed: Int
            let remaining: Int
            let fraction: Double
            let isComplete: Bool
        }
    }

    private let client: GraphQLClient
    private let handle: String

    init(client: GraphQLClient, handle: String) {
        self.client = client
        self.handle = handle
    }

    func load() async {
        status = .loading
        do {
            let result = try await client.run(
                BusinessChallengesQuery(variables: .init(handle: handle))
            )
            let progressByChallenge = Self.progressIndex(result.me)
            let items = (result.business?.challenges.nodes ?? []).map { node in
                Self.item(from: node, progress: progressByChallenge[node.id])
            }
            .sorted { lhs, rhs in
                // Active first, then soonest-ending.
                if lhs.active != rhs.active { return lhs.active && !rhs.active }
                return lhs.endAt < rhs.endAt
            }
            status = .loaded(items)
        } catch {
            status = error.isCancellation ? .idle : .failed(error.sessionsFriendlyMessage)
        }
    }

    private static func progressIndex(
        _ me: BusinessChallengesQuery.Data.Me?
    ) -> [ID: ChallengeItem.Progress] {
        var index: [ID: ChallengeItem.Progress] = [:]
        for node in me?.challengeRegistrations.nodes ?? [] {
            index[node.challenge.id] = ChallengeItem.Progress(
                completed: node.progress.completedSessionCount,
                remaining: node.progress.remainingSessionCount,
                fraction: node.progress.percentComplete,
                isComplete: node.progress.completed
            )
        }
        return index
    }

    private static func item(
        from node: ChallengeNode,
        progress: ChallengeItem.Progress?
    ) -> ChallengeItem {
        ChallengeItem(
            id: node.id,
            name: node.name,
            description: node.description,
            startAt: node.startAt.date,
            endAt: node.endAt.date,
            goalSessionCount: node.sessionCount,
            active: node.active,
            participantCount: node.registrationCount,
            progress: progress
        )
    }

    /// Optimistically marks a challenge joined after a successful mutation so
    /// the row updates without a full reload.
    func applyJoined(challengeId: ID, progress: ChallengeProgressData) {
        guard case .loaded(var items) = status,
              let idx = items.firstIndex(where: { $0.id == challengeId }) else { return }
        let wasJoined = items[idx].isJoined
        items[idx].progress = ChallengeItem.Progress(
            completed: progress.completedSessionCount,
            remaining: progress.remainingSessionCount,
            fraction: progress.percentComplete,
            isComplete: progress.completed
        )
        if !wasJoined {
            items[idx].participantCount += 1
        }
        status = .loaded(items)
    }
}
#endif

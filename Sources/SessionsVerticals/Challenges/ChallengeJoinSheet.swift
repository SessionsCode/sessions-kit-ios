import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// What the join sheet restates about a challenge, from whichever query the
/// opening screen already holds — the web's `ChallengeJoinSheetChallenge`.
public struct ChallengeJoinSheetChallenge: Sendable, Hashable, Identifiable {
    public let id: ID
    public let name: String
    public let description: String?
    public let startAt: Date
    public let endAt: Date
    public let sessionCount: Int
    public let registrationCount: Int
    /// The board is on show: public, with its leaderboard on. A challenge
    /// with no board has nowhere to name yourself.
    public let showsLeaderboard: Bool
    /// `FIRST_NAME`, `FULL_NAME` or `ALIAS`.
    public let leaderboardNameDisplay: String

    public init(
        id: ID,
        name: String,
        description: String?,
        startAt: Date,
        endAt: Date,
        sessionCount: Int,
        registrationCount: Int,
        showsLeaderboard: Bool,
        leaderboardNameDisplay: String
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.startAt = startAt
        self.endAt = endAt
        self.sessionCount = sessionCount
        self.registrationCount = registrationCount
        self.showsLeaderboard = showsLeaderboard
        self.leaderboardNameDisplay = leaderboardNameDisplay
    }

    /// An alias board asks for one; every other board only says how you'll
    /// be listed.
    var asksForAlias: Bool { showsLeaderboard && leaderboardNameDisplay == "ALIAS" }
}

/// Joining a challenge, confirmed — the web's `ChallengeJoinSheet`. Restates
/// what the challenge asks for (its description, goal and how many have
/// signed up), says how the member will appear on its board, and on an alias
/// board asks for the alias, with "Anonymous" — what the board lists a blank
/// alias as — as its placeholder. `onJoin` gets the trimmed alias (nil when
/// blank) and returns whether the join went through; the sheet closes on
/// success.
public struct ChallengeJoinSheet: View {
    let challenge: ChallengeJoinSheetChallenge
    let isJoining: Bool
    let error: String?
    let onJoin: @MainActor (_ alias: String?) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary
    @State private var alias = ""

    public init(
        challenge: ChallengeJoinSheetChallenge,
        isJoining: Bool,
        error: String?,
        onJoin: @escaping @MainActor (_ alias: String?) async -> Bool
    ) {
        self.challenge = challenge
        self.isJoining = isJoining
        self.error = error
        self.onJoin = onJoin
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                        Text(window)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                        if let description = challenge.description?.nilIfBlank {
                            Text(description)
                                .foregroundStyle(brand.surfacePrimaryText)
                        }
                        HStack(spacing: SessionsSpacing.xl) {
                            stat("\(challenge.sessionCount)", caption: L10n.Challenges.statSessions(vocabulary))
                            if challenge.registrationCount > 0 {
                                stat("\(challenge.registrationCount)", caption: L10n.Challenges.statParticipants)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .padding(.vertical, SessionsSpacing.xs)
                }
                if challenge.asksForAlias {
                    Section {
                        TextField(
                            L10n.Challenges.aliasLabel,
                            text: $alias,
                            // What the board lists a blank alias as, in
                            // place of a note under the field (the web's).
                            prompt: Text(L10n.Challenges.anonymousEntrant)
                        )
                        #if os(iOS)
                        .textContentType(.nickname)
                        #endif
                        .autocorrectionDisabled()
                        .submitLabel(.join)
                        .onSubmit { Task { await join() } }
                    }
                } else if challenge.showsLeaderboard, let note = L10n.Challenges.nameNote(challenge.leaderboardNameDisplay) {
                    Section {
                    } footer: {
                        Text(note)
                    }
                }
                if let error {
                    Section {
                        SessionsInlineError(error)
                    }
                }
                Section {
                    Button {
                        Task { await join() }
                    } label: {
                        Text(L10n.Challenges.joinAction)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.sessions(.primary, isLoading: isJoining))
                    .disabled(isJoining)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .brandedSheetSurface(brand)
            // Headed by the button that opened it; which challenge, beneath.
            .navigationTitle(L10n.Challenges.joinTitle)
            #if os(iOS)
            .navigationSubtitle(challenge.name)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// "You joined October Streak" — the toast once the sheet has closed.
    public static func joinedMessage(_ name: String) -> String { L10n.Challenges.joined(name) }

    /// "Oct 1 – Oct 31", the web sheet's subheading.
    private var window: String {
        let style = Date.FormatStyle().month(.abbreviated).day()
        return "\(challenge.startAt.formatted(style)) – \(challenge.endAt.formatted(style))"
    }

    private func stat(_ value: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(SessionsTypography.numberMedium)
                .foregroundStyle(brand.surfacePrimaryText)
            Text(caption)
                .font(SessionsTypography.caption)
                .foregroundStyle(Color.sessionsSubduedText)
        }
        .accessibilityElement(children: .combine)
    }

    private func join() async {
        guard !isJoining else { return }
        if await onJoin(alias.nilIfBlank) { dismiss() }
    }
}

public extension View {
    /// Presents ``ChallengeJoinSheet`` in the brand's colours — for an app
    /// screen outside this module that has its own join to run.
    func challengeJoinSheet(
        _ challenge: Binding<ChallengeJoinSheetChallenge?>,
        isJoining: Bool,
        error: String?,
        onJoin: @escaping @MainActor (_ challenge: ChallengeJoinSheetChallenge, _ alias: String?) async -> Bool
    ) -> some View {
        modifier(ChallengeJoinSheetPresenter(
            challenge: challenge,
            isJoining: isJoining,
            error: error,
            onJoin: onJoin
        ))
    }
}

private struct ChallengeJoinSheetPresenter: ViewModifier {
    @Binding var challenge: ChallengeJoinSheetChallenge?
    let isJoining: Bool
    let error: String?
    let onJoin: @MainActor (ChallengeJoinSheetChallenge, String?) async -> Bool

    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary

    func body(content: Content) -> some View {
        content.sheet(item: $challenge) { challenge in
            ChallengeJoinSheet(
                challenge: challenge,
                isJoining: isJoining,
                error: error,
                onJoin: { await onJoin(challenge, $0) }
            )
            .environment(\.businessVocabulary, vocabulary)
            .brandedSheet(brand)
        }
    }
}

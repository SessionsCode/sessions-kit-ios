import Foundation
import SessionsGraphQL
import SessionsModels

// Documents for the challenge buyer surface, read from the web's own:
// `ChallengeDetailsPage` (the result-cached public half),
// `ChallengeDetailsPageViewer` + `BusinessPublicPageViewer` (the per-viewer
// half the celebration also reads), `AcknowledgeChallengeCelebration`, and
// `CelebrationAchievementShare`.

/// `ChallengeColors` — an authored `oklch(…)` pair.
struct ChallengeColorPairData: Decodable, Sendable, Hashable {
    let accentColor: String
    let secondaryColor: String?
}

/// `ChallengeLeaderboardEntry` as a public viewer reads it.
struct ChallengeLeaderboardEntryData: Decodable, Sendable, Hashable {
    let rank: Int
    let completedSessionCount: Int
    let completed: Bool
    let displayName: String
    let anonymous: Bool
}

/// One challenge, with its public board. No `participant` on the rows: it
/// resolves only for the business's admins, and the row's `displayName` is the
/// public projection (see the web document's note).
struct ChallengeDetailQuery: CachedGraphQLOperation {
    static let operationName = "ChallengeDetail"
    static let document = """
    query ChallengeDetail($id: ID!) {
      challenge(id: $id) {
        id
        name
        description
        startAt
        endAt
        sessionCount
        registrationCount
        public
        leaderboardEnabled
        leaderboardNameDisplay
        business { structures activityTypes }
        accentColor
        secondaryColor
        completedColors { accentColor secondaryColor }
        leaderColors { accentColor secondaryColor }
        winnerColors { accentColor secondaryColor }
        leaderboard {
          rank
          completedSessionCount
          completed
          displayName
          anonymous
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let id: ID
    }

    struct Data: Decodable, Sendable {
        struct Challenge: Decodable, Sendable {
            struct Business: Decodable, Sendable {
                let structures: [String]
                let activityTypes: [String]
            }
            let id: ID
            let name: String
            let description: String?
            let startAt: DateTime
            let endAt: DateTime
            let sessionCount: Int
            let registrationCount: Int
            let isPublic: Bool
            let leaderboardEnabled: Bool
            let leaderboardNameDisplay: String
            /// The vocabulary hints, so the page counts "classes" or "games"
            /// on whichever stack pushed it.
            let business: Business
            let accentColor: String?
            let secondaryColor: String?
            let completedColors: ChallengeColorPairData?
            let leaderColors: ChallengeColorPairData?
            let winnerColors: ChallengeColorPairData?
            let leaderboard: [ChallengeLeaderboardEntryData]

            enum CodingKeys: String, CodingKey {
                case id, name, description, startAt, endAt, sessionCount, registrationCount
                case isPublic = "public"
                case leaderboardEnabled, leaderboardNameDisplay, business
                case accentColor, secondaryColor, completedColors, leaderColors, winnerColors
                case leaderboard
            }
        }
        let challenge: Challenge?
    }

    let variables: Variables
}

/// The viewer's own challenge registrations: progress, their own board row
/// (never on the shared board payload), and whether a finish still owes its
/// one-time celebration. Feeds both the details screen and the celebration.
struct ChallengeViewerRegistrationsQuery: CachedGraphQLOperation {
    static let operationName = "ChallengeViewerRegistrations"
    static let document = """
    query ChallengeViewerRegistrations {
      me {
        challengeRegistrations(first: 50) {
          nodes {
            id
            challenge {
              id
              name
              sessionCount
              business { handle }
              accentColor
              secondaryColor
              completedColors { accentColor secondaryColor }
              leaderColors { accentColor secondaryColor }
              winnerColors { accentColor secondaryColor }
            }
            alias
            progress {
              completedSessionCount
              remainingSessionCount
              percentComplete
              completed
            }
            completedAt
            celebrationPending
            attendance {
              start
              end
              today
              sessionCount
              days { date sessionCount participantCount }
            }
            leaderboardEntry {
              rank
              won
              completedSessionCount
              completed
              displayName
              anonymous
            }
          }
        }
      }
    }
    """

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            let challengeRegistrations: GraphQLConnection<ChallengeViewerRegistrationData>
        }
        let me: Me?
    }

    let variables = EmptyVariables()
}

struct ChallengeViewerRegistrationData: Decodable, Sendable, Hashable {
    struct Challenge: Decodable, Sendable, Hashable {
        struct Business: Decodable, Sendable, Hashable {
            let handle: String
        }
        let id: ID
        let name: String
        let sessionCount: Int
        let business: Business
        let accentColor: String?
        let secondaryColor: String?
        let completedColors: ChallengeColorPairData?
        let leaderColors: ChallengeColorPairData?
        let winnerColors: ChallengeColorPairData?
    }
    struct Progress: Decodable, Sendable, Hashable {
        let completedSessionCount: Int
        let remainingSessionCount: Int
        let percentComplete: Double
        let completed: Bool
    }
    struct LeaderboardEntry: Decodable, Sendable, Hashable {
        let rank: Int
        let won: Bool
        let completedSessionCount: Int
        let completed: Bool
        let displayName: String
        let anonymous: Bool
    }

    let id: ID
    let challenge: Challenge
    /// The board name they chose. None for a sign-up made by buying a pass.
    let alias: String?
    let progress: Progress
    let completedAt: DateTime?
    let celebrationPending: Bool
    /// The days they turned up, for the calendar. Optional so a payload
    /// without it (an older cached response) still decodes.
    let attendance: ChallengeAttendance?
    let leaderboardEntry: LeaderboardEntry?
}

/// Registers the signed-in viewer for a challenge, with the alias an alias
/// board asked for. Public so Go's challenge list joins with this same
/// document rather than a copy of it.
/// On a registration that has no alias (a pass purchase's sign-up), an alias
/// fills the board name in; it never overwrites one already chosen.
public struct JoinChallengeMutation: GraphQLOperation {
    public static let operationName = "RegisterForChallenge"
    public static let document = """
    mutation RegisterForChallenge($challenge: EntityRef!, $alias: String) {
      registerForChallenge(challenge: $challenge, alias: $alias) {
        registration {
          id
          progress {
            completedSessionCount
            remainingSessionCount
            percentComplete
            completed
          }
        }
        errors { field message }
      }
    }
    """

    public struct Variables: Encodable, Sendable {
        public let challenge: EntityRef
        /// Omitted when blank: an alias board then lists them as Anonymous.
        public var alias: String?

        public init(challenge: EntityRef, alias: String? = nil) {
            self.challenge = challenge
            self.alias = alias
        }
    }

    public struct Data: Decodable, Sendable {
        public struct Payload: Decodable, Sendable {
            public struct Registration: Decodable, Sendable {
                /// Where the new entrant stands — already part-way when
                /// sessions they attended fall inside the challenge.
                public struct Progress: Decodable, Sendable {
                    public let completedSessionCount: Int
                    public let remainingSessionCount: Int
                    public let percentComplete: Double
                    public let completed: Bool
                }
                public let id: ID
                public let progress: Progress
            }
            public let registration: Registration?
            public let errors: [OperationErrorData]
        }
        public let registerForChallenge: Payload
    }

    public let variables: Variables

    public init(variables: Variables) {
        self.variables = variables
    }
}

/// Stamps a finish's celebration as seen, so no other visit or device replays
/// it. Sent the moment the celebration opens, as the web does.
struct AcknowledgeChallengeCelebrationMutation: GraphQLOperation {
    static let operationName = "AcknowledgeChallengeCelebration"
    static let document = """
    mutation AcknowledgeChallengeCelebration($registration: EntityRef!) {
      acknowledgeChallengeCelebration(registration: $registration) {
        registration {
          id
          celebrationPending
        }
        errors {
          message
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let registration: EntityRef
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Registration: Decodable, Sendable {
                let id: ID
                let celebrationPending: Bool
            }
            let registration: Registration?
            let errors: [OperationErrorData]
        }
        let acknowledgeChallengeCelebration: Payload
    }

    let variables: Variables
}

/// Mints (or reuses) the private share link for a completed challenge.
struct CreateAchievementShareMutation: GraphQLOperation {
    static let operationName = "CreateAchievementShare"
    static let document = """
    mutation CreateAchievementShare($achievement: ID!) {
      createAchievementShare(achievement: $achievement) {
        share {
          token
          url {
            go
          }
        }
        errors {
          field
          message
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let achievement: String
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Share: Decodable, Sendable {
                struct Url: Decodable, Sendable {
                    let go: String
                }
                let token: String
                let url: Url
            }
            let share: Share?
            let errors: [OperationErrorData]
        }
        let createAchievementShare: Payload
    }

    let variables: Variables
}

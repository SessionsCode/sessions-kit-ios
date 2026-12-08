import Foundation
import SessionsGraphQL
import SessionsModels

// Documents for what a player does with their team and its fixtures, read
// from the web's own: `TeamInvitePageQuery` / `AcceptTeamInvite` (the invite
// page), `RecordFixtureResponse`, `AddMatchSubstitute`,
// `RemoveMatchSubstitute` and `DisputeMatch` (the account fixture page), and
// `SetTeamMemberAvailability`, `UpdateTeamProfile` and
// `TransferTeamCaptaincy` (the team page).

/// `Image { id url thumbhash }` — a person's photo.
struct PhotoData: Decodable, Sendable, Hashable {
    let id: ID?
    let url: String?
    let thumbhash: String?

    var imageURL: URL? { url.flatMap(URL.init(string:)) }
}

/// `TeamMemberAvailability`, as every roster reads it.
struct AvailabilityData: Decodable, Sendable, Hashable {
    let status: String
    let reason: String?
    let note: String?
    let expectedReturn: String?
    let since: DateTime?
}

// MARK: - Invite

/// The invite a link names: who sent it, to which team, and who is on it.
/// `me` rides along so the page can tell an invite addressed to someone else
/// apart, and `viewerMember` an invitee who is already on the team.
struct TeamInviteQuery: GraphQLOperation {
    static let operationName = "TeamInvite"
    static let document = """
    query TeamInvite($token: String!) {
      me { user { id email } }
      teamInvite(token: $token) {
        id status email
        invitedBy { id name { full } }
        team {
          id name playerCount
          viewerMember { id }
          members {
            id role status
            participant { id name avatar { id url thumbhash } }
          }
          divisions { id name activity { id name business { id name } } }
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let token: String
    }

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            struct User: Decodable, Sendable {
                let id: ID
                let email: String?
            }

            let user: User?
        }

        struct Invite: Decodable, Sendable {
            struct Inviter: Decodable, Sendable {
                struct Name: Decodable, Sendable { let full: String? }
                let id: ID
                let name: Name?
            }

            struct Team: Decodable, Sendable {
                struct Member: Decodable, Sendable {
                    struct Participant: Decodable, Sendable {
                        let id: ID
                        let name: String
                        let avatar: PhotoData?
                    }

                    let id: ID
                    let role: String
                    let status: String?
                    let participant: Participant
                }

                struct Division: Decodable, Sendable {
                    struct Activity: Decodable, Sendable {
                        struct Business: Decodable, Sendable {
                            let id: ID
                            let name: String
                        }

                        let id: ID
                        let name: String
                        let business: Business?
                    }

                    let id: ID
                    let name: String
                    let activity: Activity?
                }

                struct ViewerMember: Decodable, Sendable { let id: ID }

                let id: ID
                let name: String
                let playerCount: Int
                let viewerMember: ViewerMember?
                let members: [Member]
                let divisions: [Division]
            }

            let id: ID
            let status: String
            let email: String?
            let invitedBy: Inviter?
            let team: Team
        }

        let me: Me?
        let teamInvite: Invite?
    }

    let variables: Variables
}

struct AcceptTeamInviteMutation: GraphQLOperation {
    static let operationName = "AcceptTeamInvite"
    static let document = """
    mutation AcceptTeamInvite($token: String!) {
      acceptTeamInvite(token: $token) {
        team { id name }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let token: String
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Team: Decodable, Sendable {
                let id: ID
                let name: String
            }

            let team: Team?
            let errors: [OperationErrorData]
        }

        let acceptTeamInvite: Payload
    }

    let variables: Variables
}

// MARK: - Fixture

/// `MatchLineup`: one side of a fixture, who is on it, and what they said.
struct MatchLineupData: Decodable, Sendable, Hashable {
    struct Team: Decodable, Sendable, Hashable {
        let id: ID
        let name: String
    }

    struct Player: Decodable, Sendable, Hashable {
        struct Booking: Decodable, Sendable, Hashable { let id: ID }

        struct Participant: Decodable, Sendable, Hashable {
            let id: ID
            let name: String
            let avatar: PhotoData?
        }

        struct Availability: Decodable, Sendable, Hashable {
            let status: String
            let reason: String?
            let expectedReturn: String?
        }

        struct Response: Decodable, Sendable, Hashable {
            struct Recorder: Decodable, Sendable, Hashable { let id: ID }
            let id: ID
            let status: String
            let note: String?
            let recordedBy: Recorder?
        }

        let booking: Booking
        let participant: Participant
        let role: String
        let availability: Availability?
        let isViewer: Bool
        let viewerCanRespond: Bool
        let response: Response?
    }

    let team: Team
    let viewerIsMember: Bool
    let viewerCanEdit: Bool
    let playingCount: Int
    let notPlayingCount: Int
    let unsureCount: Int
    let awaitingCount: Int
    let players: [Player]
}

/// `SubstitutePolicy`: the captains' rules for filling in.
struct SubstitutePolicyData: Decodable, Sendable, Hashable {
    let allowed: Bool
    let maxPerGame: Int?
    let maxGamesPerPerson: Int?
    let allowOtherRosters: Bool
}

/// A player's answer to a fixture: their own, or — for a captain — a
/// teammate's. Intent only; it books and cancels nothing.
struct RecordFixtureResponseMutation: GraphQLOperation {
    static let operationName = "RecordFixtureResponse"
    static let document = """
    mutation RecordFixtureResponse($session: EntityRef!, $status: FixtureResponseStatus!, $participant: EntityRef) {
      recordFixtureResponse(session: $session, status: $status, participant: $participant) {
        session { id }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let session: EntityRef
        let status: String
        /// Nil answers for the viewer.
        let participant: EntityRef?
    }

    struct Data: Decodable, Sendable {
        let recordFixtureResponse: MatchMutationPayload
    }

    let variables: Variables
}

/// `MatchSubstituteInput`: someone filling in, by name and (optionally) email.
struct MatchSubstituteInput: Encodable, Sendable, Equatable {
    let name: String
    let email: String?
}

struct AddMatchSubstituteMutation: GraphQLOperation {
    static let operationName = "AddMatchSubstitute"
    static let document = """
    mutation AddMatchSubstitute($session: EntityRef!, $team: EntityRef!, $player: MatchSubstituteInput!) {
      addMatchSubstitute(session: $session, team: $team, player: $player) {
        session { id }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let session: EntityRef
        let team: EntityRef
        let player: MatchSubstituteInput
    }

    struct Data: Decodable, Sendable {
        let addMatchSubstitute: MatchMutationPayload
    }

    let variables: Variables
}

struct RemoveMatchSubstituteMutation: GraphQLOperation {
    static let operationName = "RemoveMatchSubstitute"
    static let document = """
    mutation RemoveMatchSubstitute($booking: EntityRef!) {
      removeMatchSubstitute(booking: $booking) {
        session { id }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let booking: EntityRef
    }

    struct Data: Decodable, Sendable {
        let removeMatchSubstitute: MatchMutationPayload
    }

    let variables: Variables
}

/// A captain contesting a recorded result, for staff to adjudicate — with
/// the corrected scoreline in `sets` when the complaint is "the score is
/// wrong", as the web's `DisputeMatch` sends it.
struct DisputeMatchMutation: GraphQLOperation {
    static let operationName = "DisputeMatch"
    static let document = """
    mutation DisputeMatch($session: EntityRef!, $reason: String!, $sets: [MatchSetInput!]) {
      disputeMatch(session: $session, reason: $reason, sets: $sets) {
        session { id match { id reviewStatus dispute { resolved reason } } }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let session: EntityRef
        /// The captain's own words; may be empty when `sets` carries the complaint.
        let reason: String
        /// The proposed result; omitted for a complaint a scoreline can't express.
        let sets: [MatchSetInput]?
    }

    struct Data: Decodable, Sendable {
        let disputeMatch: MatchMutationPayload
    }

    let variables: Variables
}

// MARK: - Team

/// A player marking themselves out (or back), or a captain marking anyone on
/// the roster.
struct SetTeamMemberAvailabilityMutation: GraphQLOperation {
    static let operationName = "SetTeamMemberAvailability"
    static let document = """
    mutation SetTeamMemberAvailability(
      $team: EntityRef!
      $participant: EntityRef!
      $status: TeamMemberAvailabilityStatus!
      $reason: TeamMemberAbsenceReason
      $note: String
      $expectedReturn: String
    ) {
      setTeamMemberAvailability(
        team: $team
        participant: $participant
        status: $status
        reason: $reason
        note: $note
        expectedReturn: $expectedReturn
      ) {
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let team: EntityRef
        let participant: EntityRef
        let status: String
        let reason: String?
        let note: String?
        /// `YYYY-MM-DD`.
        let expectedReturn: String?
    }

    struct Data: Decodable, Sendable {
        let setTeamMemberAvailability: MatchMutationPayload
    }

    let variables: Variables
}

/// `TeamColorsInput`: every set is sent, so an emptied one is cleared.
struct TeamColorsInput: Encodable, Sendable, Equatable {
    let primary: [String]
    let homeJersey: [String]
    let awayJersey: [String]
}

/// A captain's update of the team's branding — the web's `UpdateTeamProfile`.
struct UpdateTeamProfileMutation: GraphQLOperation {
    static let operationName = "UpdateTeamProfile"
    static let document = """
    mutation UpdateTeamProfile($id: ID!, $abbreviation: String, $colors: TeamColorsInput, $icon: EntityRef) {
      updateTeam(id: $id, abbreviation: $abbreviation, colors: $colors, icon: $icon) {
        team { id name icon { id } abbreviation { display authored } }
        errors { field message }
      }
    }
    """

    /// What to do with the icon: leave it (the variable is omitted, so the
    /// argument is too), clear it (an explicit null), or point it at an upload.
    enum IconChange: Sendable, Equatable {
        case unchanged
        case remove
        case set(ID)
    }

    struct Variables: Encodable, Sendable {
        let id: ID
        /// Empty clears the authored abbreviation back to the derived one.
        let abbreviation: String
        let colors: TeamColorsInput
        let icon: IconChange

        private enum CodingKeys: String, CodingKey {
            case id, abbreviation, colors, icon
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(id, forKey: .id)
            try container.encode(abbreviation, forKey: .abbreviation)
            try container.encode(colors, forKey: .colors)
            switch icon {
            case .unchanged: break
            case .remove: try container.encodeNil(forKey: .icon)
            case .set(let image): try container.encode(EntityRef(id: image), forKey: .icon)
            }
        }
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Team: Decodable, Sendable { let id: ID }
            let team: Team?
            let errors: [OperationErrorData]
        }

        let updateTeam: Payload
    }

    let variables: Variables
}

/// Hands the viewer's captaincy of the named leagues to a teammate, as one unit.
struct TransferTeamCaptaincyMutation: GraphQLOperation {
    static let operationName = "TransferTeamCaptaincy"
    static let document = """
    mutation TransferTeamCaptaincy($team: EntityRef!, $divisions: [EntityRef!]!, $participant: EntityRef!) {
      transferTeamCaptaincy(team: $team, divisions: $divisions, participant: $participant) {
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let team: EntityRef
        let divisions: [EntityRef]
        let participant: EntityRef
    }

    struct Data: Decodable, Sendable {
        let transferTeamCaptaincy: MatchMutationPayload
    }

    let variables: Variables
}

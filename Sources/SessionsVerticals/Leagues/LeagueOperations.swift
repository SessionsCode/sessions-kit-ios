import Foundation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

// Documents for the league buyer surface, read from the web's own:
// `BusinessPublicLeagues`, `PublicLeagueSheet`, `PublicLeagueDetailsPage`,
// `PublicLeagueSchedule`, `AccountTeamsPage`, `TeamDetailsPage`, and the
// account fixture page's match mutations.

struct PriceTierData: Decodable, Sendable, Hashable {
    let priceCents: Int
    let until: DateTime?
    let label: String?
}

struct RegistrationTypeRestrictionData: Decodable, Sendable, Hashable {
    let allowed: Bool
}

struct DivisionRegistrationData: Decodable, Sendable, Hashable {
    struct Restrictions: Decodable, Sendable, Hashable {
        let teams: RegistrationTypeRestrictionData
        let individuals: RegistrationTypeRestrictionData
    }

    let status: String
    let restrictions: Restrictions
}

/// The competitor selection every fixture row reads:
/// `{ id name abbreviation colors { values textColors on } }`. The badge
/// fields are optional so a document that selects only `{ id name }` decodes.
public struct CompetitorData: Decodable, Sendable, Hashable {
    public struct Colors: Decodable, Sendable, Hashable {
        public let values: [String]
        public let textColors: [String]?
        public let on: String?
    }

    public let id: ID
    public let name: String
    public let abbreviation: String?
    public let colors: Colors?

    /// The team's badge: its abbreviation on its colours, or neutral.
    public var mark: TeamMark {
        TeamMark(
            name: name,
            abbreviation: abbreviation,
            colors: colors?.values ?? [],
            textColors: colors?.textColors ?? [],
            ink: colors?.on
        )
    }
}

/// A booked session's `match { homeCompetitor { … } awayCompetitor { … } }`,
/// as the account schedule documents select it: a league fixture draws its
/// two team lines in place of the session's own name.
public struct BookingMatchData: Decodable, Sendable, Hashable {
    public let homeCompetitor: CompetitorData?
    public let awayCompetitor: CompetitorData?

    /// "Home vs Away" once both sides are set, else nil — the spoken title.
    public var matchupTitle: String? {
        guard let home = homeCompetitor?.name, let away = awayCompetitor?.name else { return nil }
        return L10n.format("league.fixture.versus %@ %@", home, away)
    }

    /// Both sides' badges and names, once both are set.
    public var matchup: BookingRowCard.Matchup? {
        guard let home = homeCompetitor, let away = awayCompetitor else { return nil }
        return BookingRowCard.Matchup(home: home.mark, away: away.mark)
    }
}

extension MatchData {
    /// A scored result: a winner, or a played-out draw.
    var hasResultScore: Bool { winner != nil || drawn == true }
}

struct MatchData: Decodable, Sendable, Hashable {
    struct Segment: Decodable, Sendable, Hashable {
        struct Game: Decodable, Sendable, Hashable {
            let id: ID
            let scoreUs: Int
            let scoreThem: Int
        }

        let id: ID
        let winner: String?
        let games: [Game]
    }

    struct Dispute: Decodable, Sendable, Hashable {
        let resolved: Bool
        let reason: String?
    }

    let id: ID
    let winner: String?
    /// Played out level: a result with no ``winner``. Nil from an older selection.
    let drawn: Bool?
    let forfeitedBy: String?
    let postponedAt: DateTime?
    let reviewStatus: String
    let viewerCanReport: Bool?
    let dispute: Dispute?
    let sets: [Segment]
    let homeCompetitor: CompetitorData?
    let awayCompetitor: CompetitorData?
    /// Selected by the fixture page only; nil from the schedule.
    let lineups: [MatchLineupData]?
    /// The schedule's `viewerLineups: lineups { … }`: only who is the viewer
    /// and what they said, for the row's answer control. Nil from the
    /// fixture page, which selects the full ``lineups``.
    let viewerLineups: [ViewerLineupData]?
}

/// `MatchLineup` as a schedule row selects it: whether each player is the
/// viewer, whether the viewer may answer for them, and the answer given.
struct ViewerLineupData: Decodable, Sendable, Hashable {
    struct Player: Decodable, Sendable, Hashable {
        struct Response: Decodable, Sendable, Hashable {
            struct Recorder: Decodable, Sendable, Hashable { let id: ID }
            let status: String
            let recordedBy: Recorder?
        }

        let isViewer: Bool
        let viewerCanRespond: Bool
        let response: Response?
    }

    let players: [Player]
}

/// Every league a business runs, for the leagues section.
struct BusinessLeaguesQuery: CachedGraphQLOperation {
    static let operationName = "BusinessLeagues"
    static let document = """
    query BusinessLeagues($handle: String!) {
      business(handle: $handle) {
        id
        leagues: activities(first: 50, filter: { structures: [league] }) {
          nodes {
            id name type description startDate endDate
            coverImage { url(width: 800) thumbhash }
            registration {
              status
              price { team individual }
              # When sign-ups open: "Opens <date>" rather than Open until then.
              opensAt { fixed beforeStart { minutes hours days } }
            }
            divisions {
              id isFull isFullIndividuals
              registration { status restrictions { teams { allowed } individuals { allowed } } }
            }
            availableLocations { id name }
          }
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let handle: String
    }

    struct Data: Decodable, Sendable {
        struct Business: Decodable, Sendable {
            struct League: Decodable, Sendable {
                struct Image: Decodable, Sendable {
                    let url: String?
                    let thumbhash: String?
                }

                struct Registration: Decodable, Sendable {
                    struct Price: Decodable, Sendable {
                        let team: Int?
                        let individual: Int?
                    }

                    let status: String
                    let price: Price?
                    let opensAt: RegistrationTimingData?
                }

                struct Division: Decodable, Sendable {
                    let id: ID
                    let isFull: Bool
                    let isFullIndividuals: Bool
                    let registration: DivisionRegistrationData
                }

                struct Location: Decodable, Sendable {
                    let id: ID
                    let name: String
                }

                let id: ID
                let name: String
                let type: String?
                let description: String?
                let startDate: String?
                let endDate: String?
                let coverImage: Image?
                let registration: Registration
                let divisions: [Division]
                let availableLocations: [Location]
            }

            let id: ID
            let leagues: GraphQLConnection<League>
        }

        let business: Business?
    }

    let variables: Variables
}

/// One league: its season, sign-up terms, divisions and standings, plus the
/// viewer's teams so the sign-up sheet can offer them and the page can tell a
/// member from a visitor.
struct LeagueDetailsQuery: CachedGraphQLOperation {
    static let operationName = "LeagueDetails"
    static let document = """
    query LeagueDetails($id: ID!) {
      me {
        user { id }
        teams { id name playerCount divisions { id } }
      }
      activity(id: $id) {
        id name type description startDate endDate price stripePublishableKey
        coverImage { url(width: 1200) thumbhash }
        business { id handle name }
        registration {
          status
          # Only a league booked as a whole has sign-ups to wait for.
          scope
          price { team individual }
          restrictions { teams { allowed } individuals { allowed } }
          # When sign-ups open, for "Notify me when sign-ups open".
          opensAt { fixed beforeStart { minutes hours days } }
          closesAt { fixed beforeStart { minutes hours days } }
        }
        teamRegistrationPriceTiers { priceCents until label }
        individualRegistrationPriceTiers { priceCents until label }
        availableLocations { id name address latitude longitude }
        \(registrationBlocksSelection)
        \(standingsTableSelection)
        divisions {
          id name isFull isFullIndividuals
          registration { status restrictions { teams { allowed } individuals { allowed } } }
          teams { id name }
          \(standingsEntrySelection)
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let id: ID
    }

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            struct Team: Decodable, Sendable {
                struct Division: Decodable, Sendable { let id: ID }
                let id: ID
                let name: String
                let playerCount: Int
                let divisions: [Division]
            }

            let teams: [Team]
        }

        struct Activity: Decodable, Sendable {
            struct Image: Decodable, Sendable {
                let url: String?
                let thumbhash: String?
            }

            struct Business: Decodable, Sendable {
                let id: ID
                let handle: String
                let name: String
            }

            struct Registration: Decodable, Sendable {
                struct Price: Decodable, Sendable {
                    let team: Int?
                    let individual: Int?
                }

                let status: String
                let scope: String?
                let price: Price?
                let restrictions: DivisionRegistrationData.Restrictions
                let opensAt: RegistrationTimingData?
                /// When sign-ups close: after the start means late sign-ups.
                let closesAt: RegistrationTimingData?
            }

            struct Location: Decodable, Sendable {
                let id: ID
                let name: String
                let address: String?
                let latitude: Double?
                let longitude: Double?
            }

            struct Division: Decodable, Sendable {
                struct TeamRef: Decodable, Sendable {
                    let id: ID
                    let name: String
                }

                let id: ID
                let name: String
                let isFull: Bool
                let isFullIndividuals: Bool
                let registration: DivisionRegistrationData
                let teams: [TeamRef]
                let standings: [StandingsEntryData]
            }

            let id: ID
            let name: String
            let type: String?
            let description: String?
            let startDate: String?
            let endDate: String?
            let price: Int?
            let stripePublishableKey: String?
            let coverImage: Image?
            let business: Business?
            let registration: Registration
            let teamRegistrationPriceTiers: [PriceTierData]
            let individualRegistrationPriceTiers: [PriceTierData]
            let availableLocations: [Location]
            let registrationBlocks: [RegistrationBlockData]
            let standingsTable: StandingsTableData?
            let divisions: [Division]
        }

        let me: Me?
        let activity: Activity?
    }

    let variables: Variables
}

/// A page of a league's fixtures, soonest first.
struct LeagueScheduleQuery: CachedGraphQLOperation {
    static let operationName = "LeagueSchedule"
    static let document = """
    query LeagueSchedule($id: ID!, $after: String, $filter: SessionFilter) {
      activity(id: $id) {
        id
        sessions(first: 25, after: $after, sort: startAsc, filter: $filter) {
          nodes {
            id name startAt endAt status
            location { id name }
            myBooking { id }
            rules { scoringFamily winAt setCap fixedSetCount periodRules { count kind } }
            match {
              id winner drawn forfeitedBy postponedAt reviewStatus
              sets { id winner games { id scoreUs scoreThem } }
              homeCompetitor { id name abbreviation colors { values textColors on } }
              awayCompetitor { id name abbreviation colors { values textColors on } }
              # The viewer's own answer to "are you playing?", for the row's
              # control. Aliased: the fixture page's full `lineups` decode
              # into a different shape.
              viewerLineups: lineups {
                players { isViewer viewerCanRespond response { status recordedBy { id } } }
              }
            }
          }
          pageInfo { endCursor hasNextPage }
        }
      }
    }
    """

    struct Filter: Encodable, Sendable {
        let competitor: [EntityRef]
    }

    struct Variables: Encodable, Sendable {
        let id: ID
        let after: String?
        let filter: Filter?
    }

    struct Data: Decodable, Sendable {
        struct Activity: Decodable, Sendable {
            struct Session: Decodable, Sendable {
                struct Location: Decodable, Sendable {
                    let id: ID
                    let name: String
                }

                struct Booking: Decodable, Sendable { let id: ID }

                let id: ID
                let name: String?
                let startAt: DateTime?
                let endAt: DateTime?
                let status: String
                let location: Location?
                let myBooking: Booking?
                let rules: LeagueFixtureQuery.Data.Session.Rules?
                let match: MatchData?
            }

            let sessions: GraphQLPageConnection<Session>
        }

        let activity: Activity?
    }

    let variables: Variables
}

/// One fixture, with the rules that decide how its score sheet adds up.
struct LeagueFixtureQuery: CachedGraphQLOperation {
    static let operationName = "LeagueFixture"
    static let document = """
    query LeagueFixture($id: ID!) {
      session(id: $id) {
        id name startAt endAt status
        location { id name address latitude longitude }
        rules {
          scoringFamily winAt setCap fixedSetCount
          periodRules { count kind }
        }
        activity {
          id name business { id handle }
          substitutePolicy { allowed maxPerGame maxGamesPerPerson allowOtherRosters }
        }
        match {
          id winner drawn forfeitedBy postponedAt reviewStatus viewerCanReport
          dispute { resolved reason }
          sets { id winner games { id scoreUs scoreThem } }
          homeCompetitor { id name abbreviation colors { values textColors on } }
          awayCompetitor { id name abbreviation colors { values textColors on } }
          lineups {
            team { id name }
            viewerIsMember viewerCanEdit
            playingCount notPlayingCount unsureCount awaitingCount
            players {
              booking { id }
              participant { id name avatar { id url thumbhash } }
              role
              availability { status reason expectedReturn }
              isViewer viewerCanRespond
              response { id status note recordedBy { id } }
            }
          }
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let id: ID
    }

    struct Data: Decodable, Sendable {
        struct Session: Decodable, Sendable {
            struct Location: Decodable, Sendable {
                let id: ID
                let name: String
                let address: String?
            }

            struct Rules: Decodable, Sendable {
                struct Periods: Decodable, Sendable {
                    let count: Int
                    let kind: String
                }

                let scoringFamily: String
                let winAt: Int?
                let setCap: Int?
                let fixedSetCount: Bool?
                let periodRules: Periods?
            }

            struct Activity: Decodable, Sendable {
                let id: ID
                let name: String
                let substitutePolicy: SubstitutePolicyData?
            }

            let id: ID
            let name: String?
            let startAt: DateTime?
            let endAt: DateTime?
            let status: String
            let location: Location?
            let rules: Rules?
            let activity: Activity?
            let match: MatchData?
        }

        let session: Session?
    }

    let variables: Variables
}

/// The viewer's teams, across every business.
struct MyTeamsQuery: CachedGraphQLOperation {
    static let operationName = "MyTeams"
    static let document = """
    query MyTeams {
      me {
        teams {
          id name playerCount
          viewerMember { id role }
          divisions { id name activity { id name startDate endDate business { id handle name } } }
        }
      }
    }
    """

    typealias Variables = EmptyVariables

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            struct Team: Decodable, Sendable {
                struct Member: Decodable, Sendable {
                    let id: ID
                    let role: String
                }

                struct Division: Decodable, Sendable {
                    struct Activity: Decodable, Sendable {
                        struct Business: Decodable, Sendable {
                            let id: ID
                            let handle: String
                            let name: String
                        }

                        let id: ID
                        let name: String
                        let startDate: String?
                        let endDate: String?
                        let business: Business?
                    }

                    let id: ID
                    let name: String
                    let activity: Activity?
                }

                let id: ID
                let name: String
                let playerCount: Int
                let viewerMember: Member?
                let divisions: [Division]
            }

            let teams: [Team]
        }

        let me: Me?
    }

    let variables = EmptyVariables()
}

/// A team's roster and the divisions it plays in.
struct TeamDetailsQuery: CachedGraphQLOperation {
    static let operationName = "TeamDetails"
    static let document = """
    query TeamDetails($id: ID!) {
      team(id: $id) {
        id name playerCount
        icon { id url(width: 192, height: 192) thumbhash }
        abbreviation { display authored }
        colors { primary { values } homeJersey { values } awayJersey { values } }
        viewerMember { id role participant { id } }
        viewerCaptainOf { id name activity { id name } }
        members {
          id role status
          participant { id name avatar { id url thumbhash } }
          availability { status reason note expectedReturn since }
        }
        divisions {
          id name
          \(standingsEntrySelection)
          activity { id name startDate endDate business { id handle } \(standingsTableSelection) }
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let id: ID
    }

    struct Data: Decodable, Sendable {
        struct Team: Decodable, Sendable {
            struct Member: Decodable, Sendable {
                struct Participant: Decodable, Sendable {
                    struct Avatar: Decodable, Sendable {
                        let url: String?
                        let thumbhash: String?
                    }

                    let id: ID
                    let name: String
                    let avatar: PhotoData?
                }

                let id: ID
                let role: String
                let status: String?
                let participant: Participant
                let availability: AvailabilityData?
            }

            struct ViewerMember: Decodable, Sendable {
                struct Participant: Decodable, Sendable { let id: ID }
                let id: ID
                let role: String
                let participant: Participant?
            }

            struct DivisionRef: Decodable, Sendable {
                struct Activity: Decodable, Sendable {
                    let id: ID
                    let name: String
                }

                let id: ID
                let name: String
                let activity: Activity?
            }

            struct Abbreviation: Decodable, Sendable {
                let display: String
                let authored: String?
            }

            struct ColorSet: Decodable, Sendable { let values: [String] }

            struct Colors: Decodable, Sendable {
                let primary: ColorSet
                let homeJersey: ColorSet
                let awayJersey: ColorSet
            }

            struct Division: Decodable, Sendable {
                struct Activity: Decodable, Sendable {
                    struct Business: Decodable, Sendable {
                        let id: ID
                        let handle: String
                    }

                    let id: ID
                    let name: String
                    let startDate: String?
                    let endDate: String?
                    let business: Business?
                    let standingsTable: StandingsTableData?
                }

                let id: ID
                let name: String
                let standings: [StandingsEntryData]
                let activity: Activity?
            }

            let id: ID
            let name: String
            let playerCount: Int
            let icon: PhotoData?
            let abbreviation: Abbreviation?
            let colors: Colors?
            let viewerMember: ViewerMember?
            let viewerCaptainOf: [DivisionRef]
            let members: [Member]
            let divisions: [Division]
        }

        let team: Team?
    }

    let variables: Variables
}

// MARK: - Mutations

/// Drafts a team for a team sign-up. The web creates the team before checkout
/// for the same reason: `LeagueEntryInput.team` names an existing team.
struct CreateTeamMutation: GraphQLOperation {
    static let operationName = "CreateTeam"
    static let document = """
    mutation CreateTeam($name: String!, $icon: EntityRef) {
      createTeam(name: $name, icon: $icon) {
        team { id name playerCount }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let name: String
        /// An uploaded icon for the new team; omitted when none was picked.
        var icon: EntityRef? = nil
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

        let createTeam: Payload
    }

    let variables: Variables
}

/// Enters a team or a free agent into a division. The name is the web's
/// `LeagueEntryCheckout`, which is in `CHECKOUT_OPERATION_NAMES`.
struct LeagueEntryCheckoutMutation: GraphQLOperation {
    static let operationName = "LeagueEntryCheckout"
    static let document = """
    mutation LeagueEntryCheckout(
      $items: [CheckoutItemInput!]!
      $formData: [RegistrationDataInput!]
      $discountCode: String
      $giftCardCode: String
      $tipAmount: Int
      $taxCalculationId: ID
      $attribution: AttributionInput
    ) {
      checkout(
        items: $items
        formData: $formData
        discountCode: $discountCode
        giftCardCode: $giftCardCode
        tipAmount: $tipAmount
        taxCalculationId: $taxCalculationId
        attribution: $attribution
      ) {
        purchase { id status bookings { id status division { id name } } }
        checkoutSession { clientSecret paymentId stripeAccountId }
        errors { field message formattedMessage }
      }
    }
    """

    /// The checkout's top-level arguments: `CheckoutInput` encodes exactly the
    /// variables the document declares.
    typealias Variables = CheckoutInput

    struct Data: Decodable, Sendable {
        let checkout: LeagueCheckoutPayload
    }

    let variables: Variables
}

/// Fulfils a paid league entry once Stripe confirms the payment. Named for the
/// web's `CompleteLeagueEntryPurchase`, which is in `CHECKOUT_OPERATION_NAMES`.
struct CompleteLeagueEntryPurchaseMutation: GraphQLOperation {
    static let operationName = "CompleteLeagueEntryPurchase"
    static let document = """
    mutation CompleteLeagueEntryPurchase($purchase: ID!) {
      completePurchase(purchase: $purchase) {
        purchase { id status bookings { id status division { id name } } }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let purchase: ID
    }

    struct Data: Decodable, Sendable {
        let completePurchase: LeagueCompletionPayload
    }

    let variables: Variables
}

struct LeaguePurchaseData: Decodable, Sendable {
    struct Booking: Decodable, Sendable {
        struct Division: Decodable, Sendable {
            let id: ID
            let name: String
        }

        let id: ID
        let status: String
        let division: Division?
    }

    let id: ID
    let status: String
    let bookings: [Booking]
}

struct LeagueCheckoutPayload: CheckoutPayload {
    struct Session: Decodable, Sendable {
        let clientSecret: String
        let stripeAccountId: String?
    }

    let purchase: LeaguePurchaseData?
    let checkoutSession: Session?
    let errors: [OperationErrorData]

    var purchaseId: ID? { purchase?.id }
    var clientSecret: String? { checkoutSession?.clientSecret }
    var stripeAccountId: String? { checkoutSession?.stripeAccountId }
}

struct LeagueCompletionPayload: CompletionPayload {
    let purchase: LeaguePurchaseData?
    let errors: [OperationErrorData]

    var purchaseId: ID? { purchase?.id }
}

/// A shareable invite link for a team: no email, so anyone with the link joins.
struct CreateTeamInviteMutation: GraphQLOperation {
    static let operationName = "CreateTeamInvite"
    static let document = """
    mutation CreateTeamInvite($team: EntityRef!) {
      createTeamInvite(team: $team) {
        teamInvite { id token }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let team: EntityRef
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Invite: Decodable, Sendable {
                let id: ID
                let token: String
            }

            let teamInvite: Invite?
            let errors: [OperationErrorData]
        }

        let createTeamInvite: Payload
    }

    let variables: Variables
}

/// Grants the viewer's email-marketing consent after an entry that showed the
/// opt-in — `CheckoutInput` carries no consent field.
struct SetMyEmailMarketingConsentMutation: GraphQLOperation {
    static let operationName = "SetMyEmailMarketingConsent"
    static let document = """
    mutation SetMyEmailMarketingConsent($business: EntityRef!) {
      setMyEmailMarketingConsent(business: $business, action: grant) {
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let business: EntityRef
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let errors: [OperationErrorData]
        }

        let setMyEmailMarketingConsent: Payload
    }

    let variables: Variables
}

struct MatchMutationPayload: Decodable, Sendable {
    let errors: [OperationErrorData]
}

/// A captain's score for a played fixture.
struct ReportMatchScoreMutation: GraphQLOperation {
    static let operationName = "ReportMatchScore"
    static let document = """
    mutation ReportMatchScore($session: EntityRef!, $winner: MatchTeam, $drawn: Boolean, $sets: [MatchSetInput!]!) {
      reportMatchScore(session: $session, winner: $winner, drawn: $drawn, sets: $sets) {
        session { id match { id winner reviewStatus } }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let session: EntityRef
        /// Nil for a played-out draw.
        let winner: String?
        let drawn: Bool
        let sets: [MatchSetInput]
    }

    struct Data: Decodable, Sendable {
        let reportMatchScore: MatchMutationPayload
    }

    let variables: Variables
}

struct ReportMatchForfeitMutation: GraphQLOperation {
    static let operationName = "ReportMatchForfeit"
    static let document = """
    mutation ReportMatchForfeit($session: EntityRef!, $forfeitedBy: MatchForfeitSide!) {
      reportMatchForfeit(session: $session, forfeitedBy: $forfeitedBy) {
        session { id match { id winner forfeitedBy reviewStatus } }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let session: EntityRef
        let forfeitedBy: String
    }

    struct Data: Decodable, Sendable {
        let reportMatchForfeit: MatchMutationPayload
    }

    let variables: Variables
}

struct ReportMatchPostponedMutation: GraphQLOperation {
    static let operationName = "ReportMatchPostponed"
    static let document = """
    mutation ReportMatchPostponed($session: EntityRef!, $postponed: Boolean!) {
      reportMatchPostponed(session: $session, postponed: $postponed) {
        session { id match { id postponedAt } }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let session: EntityRef
        let postponed: Bool
    }

    struct Data: Decodable, Sendable {
        let reportMatchPostponed: MatchMutationPayload
    }

    let variables: Variables
}

/// `MatchSetInput`: one row of the score sheet. A typed-in scoreline has no
/// rally timing, so every set and game shares one timestamp — as on the web.
struct MatchSetInput: Encodable, Sendable, Equatable {
    struct Game: Encodable, Sendable, Equatable {
        let startedAt: DateTime
        let scoreUs: Int
        let scoreThem: Int
        let winner: String?
    }

    let startedAt: DateTime
    let winner: String?
    let games: [Game]
}

#if canImport(UIKit)
import Foundation
import SessionsGraphQL
import SessionsModels
import SessionsVerticals

/// Account payload from the public Go API root endpoint. The model filters
/// bookings, entitlements, and challenge registrations down to the currently
/// selected white-label business handle.
///
/// `Me.entitlements` is the commerce-model successor to `Me.purchases`: what the
/// viewer owns and can spend, rather than the order that sold it. It defaults to
/// live ones only, so `includeInactive` is what keeps a spent pass or a
/// cancelled membership on the list the way the legacy field left them.
struct BlueprintAccountQuery: CachedGraphQLOperation {
    // Wire name predates the Blueprint rename; Sessions Go on Android sends it too.
    static let operationName = "WhiteLabelAccount"
    static let document = """
    query WhiteLabelAccount {
      me {
        user {
          id
          name { full }
          email
          avatar { url(width: 168) thumbhash }
        }
        entitlements(includeInactive: true) {
          id
          status
          createdAt
          creditsRemaining
          guestCreditsRemaining
          balanceRemaining
          expiresAt
          currentPeriodEnd
          giftCardCode
          redeemedBy { id }
          hold { from until }
          subscription {
            cancelsAt
            billingIssue
            card { brand last4 }
          }
          product {
            __typename
            name
            price
            featuredImage { url(width: 600) }
            ... on Pass { sessionCount }
            ... on Membership {
              sessionCount
              billingCycle { interval count }
            }
          }
          owner {
            business { handle }
          }
          purchaseItem {
            id
            gift { id recipientName recipientEmail message scheduledSendAt sentAt claimedAt keptByBuyer awaitingClaim }
            purchase { balanceDue }
          }
        }
        upcomingBookings: bookings(first: 50, time: upcoming) {
          nodes { ...AccountBooking }
        }
        previousBookings: bookings(first: 50, time: past) {
          nodes { ...AccountBooking }
        }
        challengeRegistrations(first: 50) {
          nodes {
            id
            challenge {
              id
              name
              description
              startAt
              endAt
              sessionCount
              active
              registrationCount
              business { handle }
            }
            progress {
              completedSessionCount
              remainingSessionCount
              percentComplete
              completed
            }
          }
        }
      }
    }

    fragment AccountBooking on Booking {
      id
      status
      session {
        id
        name
        startAt
        endAt
        activity {
          id
          name
          business {
            id
            handle
            name
            brand { icon { url thumbhash } }
          }
        }
        location { id name }
        staff {
          staffMember {
            id
            name { full }
            profileImage { url(width: 96) thumbhash }
          }
        }
        match {
          homeCompetitor { id name abbreviation colors { values textColors on } }
          awayCompetitor { id name abbreviation colors { values textColors on } }
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {}

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            struct User: Decodable, Sendable {
                struct Avatar: Decodable, Sendable {
                    let url: String?
                    let thumbhash: String?
                }

                let id: ID
                let name: PersonNameData
                let email: String?
                let avatar: Avatar?
            }

            struct Entitlement: Decodable, Sendable {
                struct Product: Decodable, Sendable {
                    struct BillingCycle: Decodable, Sendable {
                        let interval: String
                        let count: Int
                    }
                    struct Image: Decodable, Sendable { let url: String? }
                    let __typename: String
                    let name: String?
                    let price: Int
                    /// The product's art, its card's face. Optional so a
                    /// cache written before it was asked still decodes.
                    let featuredImage: Image?
                    /// Credits the pass or membership opens with. Null on a
                    /// membership means unlimited; a gift card has none at all.
                    let sessionCount: Int?
                    let billingCycle: BillingCycle?
                }
                struct Owner: Decodable, Sendable {
                    struct Business: Decodable, Sendable {
                        let handle: String
                    }
                    let business: Business
                }
                /// Recurring billing. Null for passes and gift cards.
                struct Subscription: Decodable, Sendable {
                    let cancelsAt: DateTime?
                    let billingIssue: String?
                    let card: SubscriptionCard?
                }

                let id: ID
                let status: String
                /// When it was bought: the list's date when it has no end date.
                let createdAt: DateTime?
                let creditsRemaining: Int?
                let guestCreditsRemaining: Int?
                let balanceRemaining: Int?
                let expiresAt: DateTime?
                let currentPeriodEnd: DateTime?
                let giftCardCode: String?
                /// Someone added this gift card to their account. Optional
                /// so a cache written before it was asked still decodes.
                let redeemedBy: RedeemedBy?
                struct RedeemedBy: Decodable, Sendable { let id: ID }
                /// A membership's hold, running or still to come.
                let hold: EntitlementHoldPeriod?
                let subscription: Subscription?
                let product: Product
                let owner: Owner
                /// Carries the gift when the viewer bought it for somebody else.
                let purchaseItem: PurchaseItem?

                struct PurchaseItem: Decodable, Sendable {
                    struct Purchase: Decodable, Sendable { let balanceDue: Int }
                    let id: ID
                    let gift: PurchaseGift?
                    /// What its order still owes. Nil from a cache written before it was asked.
                    let purchase: Purchase?
                }
            }

            struct Booking: Decodable, Sendable {
                struct Session: Decodable, Sendable {
                    struct Activity: Decodable, Sendable {
                        struct Business: Decodable, Sendable {
                            struct Brand: Decodable, Sendable {
                                struct Icon: Decodable, Sendable {
                                    let url: String?
                                    let thumbhash: String?
                                }
                                let icon: Icon?
                            }
                            let id: ID
                            let handle: String
                            /// Its mark rides the row's staff photos.
                            var name: String? = nil
                            var brand: Brand? = nil
                        }
                        let id: ID
                        let name: String
                        /// My schedule's page selects these (and
                        /// `Location.address`) so a row opens its session on
                        /// them; the account hub's doesn't.
                        var description: String? = nil
                        var isRecurring: Bool? = nil
                        /// The cover art the schedule's rows lead with.
                        var coverImage: CoverImage? = nil
                        struct CoverImage: Decodable, Sendable {
                            let url: String
                            let thumbhash: String?
                        }
                        let business: Business?
                    }
                    struct Location: Decodable, Sendable {
                        let id: ID
                        let name: String
                        var address: String? = nil
                    }
                    struct StaffAssignment: Decodable, Sendable {
                        struct StaffMember: Decodable, Sendable {
                            struct ProfileImage: Decodable, Sendable {
                                let url: String?
                                let thumbhash: String?
                            }
                            let id: ID
                            let name: PersonNameData
                            let profileImage: ProfileImage?
                        }
                        let staffMember: StaffMember
                    }
                    let id: ID
                    let name: String?
                    let startAt: DateTime?
                    let endAt: DateTime?
                    let activity: Activity?
                    let location: Location?
                    var staff: [StaffAssignment]? = nil
                    /// A league fixture's sides: its row reads "Home vs Away".
                    let match: BookingMatchData?
                }
                let id: ID
                let status: String
                /// When the door checked them in. My schedule's query selects
                /// it; the account hub's doesn't, so it decodes absent as nil.
                var checkedInAt: DateTime? = nil
                /// Null for a booking held at the activity rather than a
                /// session — a league entry. Optional so one of those decodes
                /// instead of crashing the whole account page.
                let session: Session?
            }

            struct ChallengeRegistration: Decodable, Sendable {
                let id: ID
                let challenge: ChallengeNodeWithBusiness
                let progress: ChallengeProgressData
            }

            let user: User
            let entitlements: [Entitlement]
            let upcomingBookings: GraphQLConnection<Booking>
            let previousBookings: GraphQLConnection<Booking>
            let challengeRegistrations: GraphQLConnection<ChallengeRegistration>
        }

        let me: Me?
    }

    let variables = Variables()
}

/// `Challenge` node carrying its owning business handle, used to scope account
/// challenge registrations to the selected business.
struct ChallengeNodeWithBusiness: Decodable, Sendable {
    struct Business: Decodable, Sendable {
        let handle: String
    }
    let id: ID
    let name: String
    let description: String?
    let startAt: DateTime
    let endAt: DateTime
    let sessionCount: Int
    let active: Bool
    let registrationCount: Int
    let business: Business
}
#endif

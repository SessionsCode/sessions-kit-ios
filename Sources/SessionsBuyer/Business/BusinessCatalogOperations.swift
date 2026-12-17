#if canImport(UIKit)
import Foundation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels
import SessionsVerticals

/// The business's header, products and locations for Blueprint's products
/// page. This runs against the root `https://go.sessions.*/api/graphql`
/// endpoint, the public Go API the web's public business pages use.
///
/// It shares its operation name with the document Android's buyer apps send
/// (the server registers each by hash); it still selects the first schedule
/// page, which the Schedule screen reads through its own `BusinessSchedule`,
/// so this one leaves those rows undecoded.
struct BlueprintBusinessQuery: CachedGraphQLOperation {
    // Wire name predates the Blueprint rename; Sessions Go on Android sends it too.
    static let operationName = "WhiteLabelBusiness"
    static let document = """
    query WhiteLabelBusiness($handle: String!) {
      services { botChallenge { siteKey } }
      business(handle: $handle) {
        id
        handle
        name
        guestCheckoutEnabled
        taxAddedAtCheckout
        hasDiscounts
        hasGiftCards
        localization {
          timezone
          currency
        }
        url {
          go
        }
        calendar {
          url
          googleUrl
        }
        brand {
          colorScheme
          theming {
            name
            value
          }
          icon {
            url
          }
        }
        scheduledSessions(starting: { upcoming: true }, sort: startAsc, first: 30) {
          nodes {
            ...WhiteLabelScheduleSession
          }
          pageInfo { endCursor hasNextPage }
        }
        # Every product, intro offers too: one the viewer can no longer buy is
        # still listed, marked for first-time visitors.
        viewerEligibleForIntroOffers
        # The price list's section headings sit on these, and look like the
        # home products block's headings, as the web's board does.
        shopSectionImages { url thumbhash }
        shopHeadingStyle
        products(first: 50, availability: all) {
          nodes {
            __typename
            id
            name
            price
            effectivePrice
            visibility
            description
            stripePublishableKey
            featuredImage { url(width: 600) }
            media { url(width: 800) }
            purchasePageBlocks { id kind order required config }
            purchaseRules { gifting introOffer }
            sale { endsAt }
            ... on Pass {
              sessionCount
              expiration {
                after {
                  value
                  unit
                }
                at
              }
              clockStart
              coveredActivities { id name }
              challenges { id name sessionCount endAt url { go } leaderboardEnabled leaderboardNameDisplay }
              memberPrices { id name amountMode amount }
            }
            ... on Membership {
              sessionCount
              billingCycle {
                interval
                count
              }
              minimumBillingIntervals
              sessionsAccumulate
              expiration { at }
              coveredActivities { id name }
              challenges { id name sessionCount endAt url { go } leaderboardEnabled leaderboardNameDisplay }
              memberPrices { id name amountMode amount }
            }
            ... on PhysicalProduct {
              inventory
              allowOverselling
              soldOut
              fulfillmentInstructions
            }
          }
        }
        locations(first: 50) {
          nodes {
            id
            name
            address
            addressStreet
            addressLine2
            addressCity
            addressRegion
            addressPostalCode
            addressCountry
          }
        }
      }
    }

    fragment WhiteLabelScheduleSession on Session {
      id
      name
      startAt
      endAt
      cost: price
      activity { id name description structure isRecurring coverImage { url(width: 320) thumbhash } }
      registration { status restrictions { individuals { allowed } } waitlist { enabled } }
      # How full the room is (never a count): the row's Few left / Full tag.
      availability
      location { id name address }
      staff {
        staffMember {
          id
          name { full }
          initials
          profileImage { url(width: 96) thumbhash }
        }
      }
      myBooking { id status checkedInAt }
      myWaitlistBooking { id status waitlistPosition }
    }
    """

    struct Variables: Encodable, Sendable {
        let handle: String
    }

    struct Data: Decodable, Sendable {
        struct Business: Decodable, Sendable {
            struct Localization: Decodable, Sendable {
                let timezone: String
                let currency: String
            }

            struct URLFields: Decodable, Sendable {
                let go: URL?
            }

            struct Calendar: Decodable, Sendable {
                let url: URL?
                let googleUrl: URL?
            }

            struct Brand: Decodable, Sendable {
                struct Icon: Decodable, Sendable {
                    let url: URL?
                }

                let colorScheme: BrandTheme.ColorScheme
                let theming: [BrandTheme.Token]
                let icon: Icon?
            }

            /// The shared storefront product node (`SessionsVerticals`).
            typealias Product = ProductOfferNode

            struct Location: Decodable, Sendable {
                let id: ID
                let name: String
                let address: String?
                let addressStreet: String?
                let addressLine2: String?
                let addressCity: String?
                let addressRegion: String?
                let addressPostalCode: String?
                let addressCountry: String?
            }

            let id: ID
            let handle: String
            let guestCheckoutEnabled: Bool
            /// Optional so a kept answer from before the field still decodes.
            let taxAddedAtCheckout: Bool?
            /// Optional so a kept answer from before the field still decodes.
            let hasDiscounts: Bool?
            /// Optional so a kept answer from before the field still decodes.
            let hasGiftCards: Bool?
            let name: String
            let localization: Localization
            let url: URLFields
            let calendar: Calendar
            let brand: Brand
            let products: GraphQLConnection<Product>
            /// Whether the viewer can still buy intro offers here; optional so
            /// a kept answer from before the field still decodes.
            let viewerEligibleForIntroOffers: Bool?
            let locations: GraphQLConnection<Location>
            /// Optional, so a kept answer from before these fields still decodes.
            let shopSectionImages: [SectionImage]?
            let shopHeadingStyle: String?

            struct SectionImage: Decodable, Sendable {
                let url: String
                let thumbhash: String?
            }
        }

        let services: BotChallengeServices?
        let business: Business?
    }

    let variables: Variables
}
#endif

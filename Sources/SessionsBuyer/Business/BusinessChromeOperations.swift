#if canImport(UIKit)
import Foundation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsHomeBlocks
import SessionsModels

/// The visitor's rough place (edge geo-IP), to mark the businesses and
/// studios near them. Asked on its own, apart from the page it marks: the
/// server answers it per request, so a page query that selected it could not
/// be served from the shared result cache (#4848) — as the web's
/// `BusinessPublicPageViewer` query keeps it apart from `BusinessPublicPage`.
public struct ViewerInferredLocationQuery: GraphQLOperation {
    public static let operationName = "ViewerInferredLocation"
    public static let document = """
    query ViewerInferredLocation {
      inferredLocation { country region }
    }
    """

    public struct Data: Decodable, Sendable {
        public struct InferredLocation: Decodable, Sendable, Hashable {
            public let country: String?
            public let region: String?
        }
        public let inferredLocation: InferredLocation?
    }

    public let variables = EmptyVariables()

    public init() {}
}

/// Business-level chrome shared across tabs: brand identity, calendar links,
/// the platform Stripe publishable key (root `services`), and lightweight
/// capability probes (`products`/`challenges` first node) used to decide which
/// tabs to surface without paying for the full feature queries up front, and
/// the locations behind the place switcher on per-location pages, which Home
/// and Schedule both follow.
struct BusinessChromeQuery: CachedGraphQLOperation {
    static let operationName = "BusinessChrome"
    static let document = """
    query BusinessChrome($handle: String!) {
      services {
        stripe { publishableKey: platformPublishableKey }
      }
      business(handle: $handle) {
        id
        handle
        name
        structures
        activityTypes
        localization { timezone }
        url { go }
        calendar { url googleUrl }
        brand {
          colorScheme
          theming { name value }
          icon { url }
        }
        products(first: 1) { nodes { id } }
        challenges(first: 1) { nodes { id } }
        hasGiftCards
        organization {
          name handle
          businesses {
            id name handle
            brand { icon { url } }
            locations(first: 10) {
              totalCount
              edges { node { addressCity addressRegion addressRegionName addressCountry } }
            }
          }
        }
        channels { public { locationPages } }
        locations(first: 50) {
          nodes {
            id name slug isPrimary address addressStreet addressCity
            latitude longitude description
            hours { day ranges { open close } }
          }
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let handle: String
    }

    struct Data: Decodable, Sendable {
        struct Services: Decodable, Sendable {
            struct Stripe: Decodable, Sendable {
                let publishableKey: String
            }
            let stripe: Stripe
        }

        struct Business: Decodable, Sendable {
            struct Localization: Decodable, Sendable {
                let timezone: String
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
            struct NodeRef: Decodable, Sendable {
                let id: ID
            }
            /// The brand this business is a franchise of, and its businesses:
            /// the business nav menu's last section.
            struct Organization: Decodable, Sendable {
                struct Business: Decodable, Sendable {
                    struct Brand: Decodable, Sendable {
                        struct Icon: Decodable, Sendable { let url: URL? }
                        let icon: Icon?
                    }
                    struct Locations: Decodable, Sendable {
                        struct Edge: Decodable, Sendable {
                            struct Node: Decodable, Sendable {
                                let addressCity: String?
                                let addressRegion: String?
                                let addressRegionName: String?
                                let addressCountry: String?
                            }
                            let node: Node
                        }
                        let totalCount: Int?
                        let edges: [Edge]
                    }
                    let id: ID
                    let name: String
                    let handle: String
                    let brand: Brand?
                    let locations: Locations

                    var place: OrganizationPlaceBusiness {
                        OrganizationPlaceBusiness(
                            id: id,
                            name: name,
                            handle: handle,
                            iconURL: brand?.icon?.url,
                            locations: locations.edges.map {
                                .init(
                                    city: $0.node.addressCity,
                                    regionCode: $0.node.addressRegion,
                                    regionName: $0.node.addressRegionName,
                                    country: $0.node.addressCountry
                                )
                            },
                            locationCount: locations.totalCount
                        )
                    }
                }
                let name: String
                let handle: String
                let businesses: [Business]
            }
            struct Channels: Decodable, Sendable {
                struct Public: Decodable, Sendable { let locationPages: Bool }
                let `public`: Public?
            }
            struct LocationNode: Decodable, Sendable {
                let id: ID
                let name: String
                let slug: String
                let isPrimary: Bool
                let address: String
                let addressStreet: String?
                let addressCity: String?
                let latitude: Double?
                let longitude: Double?
                let description: String?
                let hours: [WeeklyHoursDay]?

                /// The place as the switcher and a following location block read it.
                var publicLocation: PublicLocation {
                    PublicLocation(
                        id: id,
                        name: name,
                        slug: slug,
                        isPrimary: isPrimary,
                        detail: [addressCity, addressStreet].compactMap { $0 }.first { !$0.isEmpty },
                        block: HomeBlockLocation(
                            id: id,
                            name: name,
                            address: address,
                            latitude: latitude,
                            longitude: longitude,
                            description: description,
                            hours: hours
                        )
                    )
                }
            }

            let id: ID
            let handle: String
            let name: String
            /// The vocabulary hints (`ActivityStructure`, `ActivityType`).
            let structures: [String]
            let activityTypes: [String]
            let localization: Localization
            let url: URLFields
            let calendar: Calendar
            let brand: Brand
            let products: GraphQLConnection<NodeRef>?
            let challenges: GraphQLConnection<NodeRef>?
            /// Optional so a kept answer from before the field still decodes.
            let hasGiftCards: Bool?
            /// Optional so a kept answer from before the field still decodes.
            let organization: Organization?
            let channels: Channels?
            let locations: GraphQLConnection<LocationNode>?
        }

        let services: Services?
        let business: Business?
    }

    let variables: Variables
}
#endif

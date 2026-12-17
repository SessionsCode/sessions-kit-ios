import Foundation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

// The documents Sessions Go's Discover reads from the root
// `go.sessions.*/api/graphql`: the same selections as the web discovery page's
// `Discovery*Query` documents, trimmed to what
// the native cards draw. Android Go sends byte-for-byte the same selections
// (`GoRepository.kt`), so keep the two in step.

/// Who is viewing and where the edge thinks they are.
struct GoDiscoveryPageQuery: CachedGraphQLOperation {
    static let operationName = "GoDiscoveryPage"
    static let document = """
    query GoDiscoveryPage {
      me { user { id } }
      inferredLocation { country region city latitude longitude }
    }
    """

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            struct User: Decodable, Sendable { let id: ID }
            let user: User?
        }
        struct InferredLocation: Decodable, Sendable {
            let country: String?
            let region: String?
            let city: String?
            let latitude: Double?
            let longitude: Double?
        }
        let me: Me?
        let inferredLocation: InferredLocation?
    }

    let variables = EmptyVariables()
}

/// The nearby feed: every visible business's activities, nearest first, with
/// each one's next upcoming session and how many are left.
struct GoDiscoveryNearbyQuery: CachedGraphQLOperation {
    static let operationName = "GoDiscoveryNearby"
    static let document = """
    query GoDiscoveryNearby($near: GeoPointInput) {
      activities(near: $near) {
        id
        name
        type
        structure
        registration { status }
        sessions(starting: {upcoming: true}, first: 1) {
          totalCount
          nodes { id startAt endAt }
        }
        availableLocations { id name addressCity }
        business {
          id
          name
          handle
          kind
          structures
          highlights
          localization { timezone }
          nextBookingAvailability
          channels { public { homePageBlocks { kind visible hero { background { kind image { url thumbhash } } } } } }
          brand { icon { url thumbhash } colorScheme theming { name value } }
          locations(first: 1) { nodes { id addressCity addressRegion } }
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        struct Near: Encodable, Sendable {
            let latitude: Double
            let longitude: Double
            let country: String?
        }
        let near: Near?
    }

    struct Data: Decodable, Sendable {
        let activities: [DiscoveryActivityNode]
    }

    let variables: Variables
}

/// Businesses matching a search term anywhere on the platform, with their
/// activities in the nearby feed's shape.
struct GoDiscoverySearchQuery: GraphQLOperation {
    static let operationName = "GoDiscoverySearch"
    static let document = """
    query GoDiscoverySearch($query: String!) {
      search(query: $query, first: 12) {
        businesses {
          id
          name
          handle
          kind
          structures
          highlights
          localization { timezone }
          nextBookingAvailability
          channels { public { homePageBlocks { kind visible hero { background { kind image { url thumbhash } } } } } }
          brand { icon { url thumbhash } colorScheme theming { name value } }
          locations(first: 1) { nodes { id addressCity addressRegion } }
          activities(first: 25) {
            nodes {
              id
              name
              type
              structure
              registration { status }
              sessions(starting: {upcoming: true}, first: 1) {
                totalCount
                nodes { id startAt endAt }
              }
              availableLocations { id name addressCity }
            }
          }
        }
      }
    }
    """

    struct Variables: Encodable, Sendable { let query: String }

    struct Data: Decodable, Sendable {
        struct Search: Decodable, Sendable { let businesses: [DiscoveryBusiness] }
        let search: Search
    }

    let variables: Variables
}

/// The viewer's favorite businesses, each with its next few sessions, plus
/// their own upcoming and past bookings, which order the cards and fill them.
struct GoDiscoveryFavoritesQuery: CachedGraphQLOperation {
    static let operationName = "GoDiscoveryFavorites"
    static let document = """
    query GoDiscoveryFavorites {
      me {
        user {
          id
          favoriteBusinesses {
            id
            name
            handle
            kind
            structures
            localization { timezone }
            nextBookingAvailability
            channels { public { homePageBlocks { kind visible hero { background { kind image { url thumbhash } } } } } }
            brand { icon { url thumbhash } colorScheme theming { name value } }
            sessions(starting: {upcoming: true}, first: 5) {
              id
              name
              startAt
              endAt
              status
              staff { role staffMember { id name { full } profileImage { url thumbhash } } }
              activity { id name registration { status } }
            }
          }
        }
        upcomingBookings: bookings(first: 50, time: upcoming) {
          nodes {
            id
            status
            session {
              id
              name
              startAt
              endAt
              staff { role staffMember { id name { full } profileImage { url thumbhash } } }
              activity { id name business { id } }
            }
          }
        }
        previousBookings: bookings(first: 50, time: past) {
          nodes { id session { id startAt activity { id business { id } } } }
        }
      }
    }
    """

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            struct User: Decodable, Sendable {
                let id: ID
                let favoriteBusinesses: [DiscoveryBusiness]
            }
            struct Bookings: Decodable, Sendable { let nodes: [Booking] }
            struct Booking: Decodable, Sendable {
                struct Session: Decodable, Sendable {
                    struct Activity: Decodable, Sendable {
                        struct Business: Decodable, Sendable { let id: ID }
                        let id: ID
                        let name: String?
                        let business: Business?
                    }
                    let id: ID
                    let name: String?
                    let startAt: DateTime?
                    let endAt: DateTime?
                    let staff: [DiscoveryStaffAssignment]?
                    let activity: Activity?
                }
                let id: ID
                let status: String?
                let session: Session?
            }
            let user: User?
            let upcomingBookings: Bookings?
            let previousBookings: Bookings?
        }
        let me: Me?
    }

    let variables = EmptyVariables()
}

/// Places matching what's typed in the location sheet.
struct GoDiscoveryGeocodeQuery: GraphQLOperation {
    static let operationName = "GoDiscoveryGeocode"
    static let document = """
    query GoDiscoveryGeocode($query: String!) {
      geocode(query: $query) {
        address addressCity addressRegion addressCountry addressPostalCode kind latitude longitude
      }
    }
    """

    struct Variables: Encodable, Sendable { let query: String }

    struct Data: Decodable, Sendable { let geocode: [DiscoveryGeocodeSuggestion] }

    let variables: Variables
}

/// The place a device fix falls in, to label it.
struct GoDiscoveryReverseGeocodeQuery: GraphQLOperation {
    static let operationName = "GoDiscoveryReverseGeocode"
    static let document = """
    query GoDiscoveryReverseGeocode($latitude: Float!, $longitude: Float!) {
      reverseGeocode(latitude: $latitude, longitude: $longitude) {
        address addressCity addressRegion addressCountry latitude longitude
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let latitude: Double
        let longitude: Double
    }

    struct Data: Decodable, Sendable { let reverseGeocode: DiscoveryGeocodeSuggestion? }

    let variables: Variables
}

// MARK: - Shared shapes

/// One activity of the nearby feed or of a search result's business.
/// `business` is set on the feed and attached by the model for search.
struct DiscoveryActivityNode: Decodable, Sendable, Hashable, Identifiable {
    struct Registration: Decodable, Sendable, Hashable { let status: String? }
    struct Sessions: Decodable, Sendable, Hashable {
        struct Node: Decodable, Sendable, Hashable {
            let id: ID
            let startAt: DateTime?
            let endAt: DateTime?
        }
        let totalCount: Int?
        let nodes: [Node]
    }
    struct Location: Decodable, Sendable, Hashable {
        let id: ID
        let name: String?
        let addressCity: String?
    }

    let id: ID
    let name: String
    let type: String?
    let structure: String?
    let registration: Registration?
    let sessions: Sessions?
    let availableLocations: [Location]?
    var business: DiscoveryBusiness?
}

/// A business as every Discover document selects it; the fields only one
/// document reads (`highlights`, `sessions`, `activities`) are optional.
struct DiscoveryBusiness: Decodable, Sendable, Hashable, Identifiable {
    struct Localization: Decodable, Sendable, Hashable { let timezone: String? }
    struct Channels: Decodable, Sendable, Hashable {
        struct Public: Decodable, Sendable, Hashable {
            let homePageBlocks: [HomePageBlock]?
        }
        let `public`: Public?
    }
    struct HomePageBlock: Decodable, Sendable, Hashable {
        struct Hero: Decodable, Sendable, Hashable {
            struct Background: Decodable, Sendable, Hashable {
                let kind: String?
                let image: DiscoveryImage?
            }
            let background: Background?
        }
        let kind: String
        let visible: Bool?
        let hero: Hero?
    }
    struct Brand: Decodable, Sendable, Hashable {
        let icon: DiscoveryImage?
        let colorScheme: BrandTheme.ColorScheme?
        let theming: [BrandTheme.Token]?
    }
    struct Locations: Decodable, Sendable, Hashable {
        struct Node: Decodable, Sendable, Hashable {
            let id: ID
            let addressCity: String?
            let addressRegion: String?
        }
        let nodes: [Node]
    }
    /// A favorite's upcoming session (`GoDiscoveryFavorites` only).
    struct Session: Decodable, Sendable, Hashable, Identifiable {
        struct Activity: Decodable, Sendable, Hashable {
            let id: ID
            let name: String?
            let registration: DiscoveryActivityNode.Registration?
        }
        let id: ID
        let name: String?
        let startAt: DateTime?
        let endAt: DateTime?
        let status: String?
        let staff: [DiscoveryStaffAssignment]?
        let activity: Activity?
    }
    struct Activities: Decodable, Sendable, Hashable { let nodes: [DiscoveryActivityNode] }

    let id: ID
    let name: String
    let handle: String
    /// `showcase` for an example business, whose card says so in its corner.
    let kind: String?
    let structures: [String]?
    let highlights: [String]?
    let localization: Localization?
    let nextBookingAvailability: DateTime?
    let channels: Channels?
    let brand: Brand?
    let locations: Locations?
    let sessions: [Session]?
    let activities: Activities?
}

/// An image the server serves, with its ThumbHash placeholder.
struct DiscoveryImage: Decodable, Sendable, Hashable {
    let url: String?
    let thumbhash: String?
}

/// A staff member on a session, with the role they hold on it.
struct DiscoveryStaffAssignment: Decodable, Sendable, Hashable {
    struct Member: Decodable, Sendable, Hashable {
        struct Name: Decodable, Sendable, Hashable { let full: String? }
        let id: ID
        let name: Name?
        let profileImage: DiscoveryImage?
    }
    let role: String?
    let staffMember: Member?
}

/// A geocoder hit, forward or reverse.
struct DiscoveryGeocodeSuggestion: Decodable, Sendable, Hashable {
    let address: String?
    let addressCity: String?
    let addressRegion: String?
    let addressCountry: String?
    let addressPostalCode: String?
    let kind: String?
    let latitude: Double
    let longitude: Double
}

import Foundation
import SessionsGraphQL
import SessionsModels

// The showtimes home block, read from the web's `BusinessPublicPage`. A
// showtime is booked through `SessionBookingView`.

/// The business's showtimes blocks: productions split into now playing and
/// coming soon, each with its upcoming showtimes.
struct BusinessShowtimesQuery: CachedGraphQLOperation {
    static let operationName = "BusinessShowtimes"
    static let document = """
    query BusinessShowtimes($handle: String!) {
      business(handle: $handle) {
        id
        # The production page's mark, riding over its band's foot.
        name
        brand { icon { url(width: 160) thumbhash } }
        localization { currency timezone }
        channels {
          public {
            homePageBlocks {
              id
              kind
              visible
              showtimes {
                title
                showComingSoon
                nowPlaying { ...NativeShowtimesProduction }
                comingSoon { ...NativeShowtimesProduction }
              }
            }
          }
        }
      }
    }

    fragment NativeShowtimesProduction on HomeBlockProduction {
      id
      name
      type
      synopsis
      poster { url thumbhash aspectRatio }
      coverImage { url thumbhash }
      runStartDate
      runEndDate
      venueName
      metadata { name values }
      lineup { presentation sets { id headliner artists { id name image { url thumbhash } metadata { name values } } } }
      minPriceCents
      maxPriceCents
      minPriceSetSize
      upcomingShowtimeCount
      showtimes { id startAt endAt spotsRemaining availability soldOut sellsTickets metadata { name values } }
    }
    """

    struct Variables: Encodable, Sendable {
        let handle: String
    }

    struct Data: Decodable, Sendable {
        struct Business: Decodable, Sendable {
            struct Channels: Decodable, Sendable {
                struct Public: Decodable, Sendable {
                    let homePageBlocks: [Block]
                }
                let `public`: Public?
            }
            struct Localization: Decodable, Sendable {
                let currency: String
                let timezone: String
            }
            struct Brand: Decodable, Sendable {
                struct Icon: Decodable, Sendable {
                    let url: String?
                    let thumbhash: String?
                }
                let icon: Icon?
            }
            let id: ID
            /// Optional so a cached answer that predates them still decodes.
            var name: String? = nil
            var brand: Brand? = nil
            let localization: Localization?
            let channels: Channels
        }

        struct Block: Decodable, Sendable {
            struct Showtimes: Decodable, Sendable {
                let title: String?
                let showComingSoon: Bool
                let nowPlaying: [ProductionData]
                let comingSoon: [ProductionData]
            }
            let id: ID
            let kind: String
            let visible: Bool
            let showtimes: Showtimes?
        }

        let business: Business?
    }

    let variables: Variables
}

struct MetadataEntryData: Decodable, Sendable, Hashable {
    let name: String
    let values: [String]
}

struct ProductionData: Decodable, Sendable {
    struct Poster: Decodable, Sendable {
        let url: String
        let thumbhash: String?
        /// Optional: the cover's selection leaves it out.
        var aspectRatio: Double? = nil
    }
    struct Showtime: Decodable, Sendable {
        let id: ID
        let startAt: DateTime
        let endAt: DateTime?
        let spotsRemaining: Int?
        /// `SessionAvailability` (`open`, `fewLeft`, `lastSpot`, `soldOut`).
        /// Optional so a selection that predates it still decodes.
        let availability: String?
        let soldOut: Bool
        /// Optional so a selection that predates it still decodes; a
        /// showtime sells tickets unless it says otherwise.
        let sellsTickets: Bool?
        let metadata: [MetadataEntryData]
    }

    let id: ID
    let name: String
    let lineup: Lineup?
    let type: String?
    let synopsis: String?
    let poster: Poster?
    /// The production photo; the same image as `poster` when the show has
    /// no key art. Optional so a selection that predates it still decodes.
    var coverImage: Poster? = nil
    let runStartDate: String?
    let runEndDate: String?
    let venueName: String?
    let metadata: [MetadataEntryData]
    let minPriceCents: Int?
    let maxPriceCents: Int?
    /// Optional so a selection that predates it still decodes.
    let minPriceSetSize: Int?
    /// Optional so a selection that predates it still decodes.
    let upcomingShowtimeCount: Int?
    let showtimes: [Showtime]
}

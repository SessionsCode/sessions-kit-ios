import SwiftUI
import Observation
import SessionsDesignSystem
import SessionsGraphQL

/// The viewer's calendar feed. Sent to a business's `/@handle/api/graphql`,
/// the server answers with a feed of their bookings at that business alone
/// (its id signed into the link); an embed credential gets empty strings.
struct ScheduleCalendarFeedQuery: GraphQLOperation {
    static let operationName = "NativeScheduleCalendarFeed"
    static let document = """
    query NativeScheduleCalendarFeed {
      me {
        calendar { url googleUrl }
      }
    }
    """

    struct Variables: Encodable, Sendable {}

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            struct Calendar: Decodable, Sendable {
                let url: String
                let googleUrl: String
            }
            let calendar: Calendar?
        }
        let me: Me?
    }

    let variables = Variables()
}

/// The links behind a schedule's Add to calendar: the feed to subscribe to in
/// the system Calendar and in Google Calendar. Both nil until loaded, and
/// whenever the server offers no feed.
@MainActor
@Observable
public final class ScheduleCalendarFeed {
    public private(set) var url: URL?
    public private(set) var googleURL: URL?
    /// The business whose feed this is: a screen whose business changes
    /// makes a new one rather than showing the last one's links.
    public let handle: String

    private let client: GraphQLClient

    /// `client` is the business's own (`VerticalsHost.businessClient`), so
    /// the feed is this business's bookings, never the account-wide one.
    public init(handle: String, client: GraphQLClient) {
        self.handle = handle
        self.client = client
    }

    public func load() async {
        guard let calendar = try? await client.run(ScheduleCalendarFeedQuery()).me?.calendar else { return }
        url = calendar.url.isEmpty ? nil : URL(string: calendar.url)
        googleURL = calendar.googleUrl.isEmpty ? nil : URL(string: calendar.googleUrl)
    }

    /// The feed as a `webcal:` link, which the system Calendar subscribes to.
    static func webcal(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        components.scheme = "webcal"
        return components.url ?? url
    }
}

/// Add to calendar, for a schedule's toolbar: subscribe to the viewer's
/// feed in Google Calendar or in the system Calendar. Draws nothing when
/// there's no feed to offer.
public struct ScheduleCalendarMenu: View {
    @Environment(\.openURL) private var openURL
    private let feed: ScheduleCalendarFeed

    public init(feed: ScheduleCalendarFeed) {
        self.feed = feed
    }

    public var body: some View {
        if feed.url != nil || feed.googleURL != nil {
            Menu {
                if let google = feed.googleURL {
                    Button {
                        openURL(google)
                    } label: {
                        Label(L10n.string("schedule.calendar.google", table: .schedule), systemImage: "arrow.up.forward.square")
                    }
                }
                if let url = feed.url {
                    Button {
                        openURL(ScheduleCalendarFeed.webcal(url))
                    } label: {
                        Label(L10n.string("schedule.calendar.subscribe", table: .schedule), systemImage: "calendar")
                    }
                }
            } label: {
                Label(L10n.string("schedule.calendar.add", table: .schedule), systemImage: "calendar.badge.plus")
            }
        }
    }
}

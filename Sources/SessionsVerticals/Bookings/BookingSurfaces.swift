import Foundation
import SessionsModels
import SessionsDesignSystem
import SessionsLiveSurfaces
import SessionsGraphQL

/// What the apps tell the booking Live Activity and the next-booking widget,
/// in the apps' own terms — so Go and Blueprint call one place and neither
/// links `SessionsLiveSurfaces` itself.
@MainActor
public enum BookingSurfaces {
    /// One upcoming confirmed booking, as a schedule row knows it.
    public struct Upcoming: Sendable {
        public let sessionId: ID
        public let title: String
        public let businessName: String
        public let placeName: String?
        public let address: String?
        public let startAt: Date
        public let endAt: Date?

        public init(sessionId: ID, title: String, businessName: String, placeName: String?, address: String? = nil, startAt: Date, endAt: Date?) {
            self.sessionId = sessionId
            self.title = title
            self.businessName = businessName
            self.placeName = placeName
            self.address = address
            self.startAt = startAt
            self.endAt = endAt
        }
    }

    /// The account's upcoming bookings were read: the widgets follow them.
    public static func upcoming(_ bookings: [Upcoming]) {
        #if os(iOS)
        BookingLiveActivity.upcoming(bookings.map {
            NextBooking(
                sessionId: $0.sessionId.rawValue,
                title: $0.title,
                businessName: $0.businessName,
                placeName: $0.placeName,
                address: $0.address,
                startAt: $0.startAt,
                endAt: $0.endAt
            )
        })
        #endif
    }

    /// A tap on the Lock Screen's booking, as the app hands it back: the
    /// session's page, with its check-in code up for the QR button.
    public struct LockScreenLink: Hashable, Sendable {
        public let sessionId: ID
        public let handle: String
        public let title: String
        public let showsCheckIn: Bool

        /// Nil for any other link.
        public init?(_ url: URL) {
            guard let link = NextBookingLink(url) else { return nil }
            sessionId = ID(link.sessionId)
            handle = link.businessHandle
            title = link.title
            showsCheckIn = link.showsCheckIn
        }
    }

    /// Whether Live Activities are on in the app's own Settings.
    public static var liveActivitiesEnabled: Bool {
        #if os(iOS)
        BookingLiveActivity.isEnabled
        #else
        false
        #endif
    }

    /// The app opened: a booking whose class is already over comes off the
    /// Lock Screen, whichever screen the buyer opens to.
    public static func endFinished() {
        #if os(iOS)
        BookingLiveActivity.endFinished()
        #endif
    }

    #if os(iOS)
    /// A booking just landed (or changed): on the widgets and the Lock Screen
    /// in the business's own gradient, and with its icon once that's fetched
    /// — a widget can't load a remote image itself.
    static func booked(_ booking: NextBooking, brand: BrandTheme, iconURL: URL?) {
        var booking = booking
        booking.accentHex = brand.accentHex
        booking.accentOnHex = brand.accentOnHex
        booking.gradient = gradient(brand)
        BookingLiveActivity.booked(booking)
        guard let iconURL else { return }
        Task {
            guard let icon = await LiveSurfaceIcon.fetch(iconURL) else { return }
            booking.iconData = icon
            BookingLiveActivity.booked(booking)
        }
    }

    /// The brand's monogram fill — its gradient, angle and the ink that
    /// clears 4.5:1 across it — or the accent alone for a theme with no
    /// gradient; nil for a neutral theme.
    static func gradient(_ brand: BrandTheme) -> LiveSurfaceGradient? {
        if let monogram = brand.monogram {
            return LiveSurfaceGradient(
                stops: monogram.stops.map { LiveSurfaceGradient.Stop(hex: $0.hex, offset: $0.offset) },
                angle: monogram.angle,
                inkHex: monogram.ink
            )
        }
        guard let accent = brand.accentHex, let monogram = BrandMonogram(fromHex: accent) else { return nil }
        return LiveSurfaceGradient(
            stops: monogram.stops.map { LiveSurfaceGradient.Stop(hex: $0.hex, offset: $0.offset) },
            angle: monogram.angle,
            inkHex: brand.accentOnHex ?? monogram.ink
        )
    }
    #endif

    /// A white-label app's business, as its chrome loaded: what its widgets
    /// wear with nothing booked, and on a booking read off the schedule,
    /// which carries no brand of its own. Sessions Go, which spans
    /// businesses, never calls it. The icon is fetched first, so the widgets
    /// redraw once, in the icon, rather than in the initials and then again.
    public static func appBrand(name: String, handle: String, brand: BrandTheme, iconURL: URL?) {
        #if os(iOS)
        Task {
            let fetched: Data? = if let iconURL { await LiveSurfaceIcon.fetch(iconURL) } else { nil }
            // Offline, the icon kept last time stands in for the same business's.
            let kept = NextBookingStore.brand()
            let icon = fetched ?? (iconURL != nil && kept?.handle == handle ? kept?.iconData : nil)
            BookingLiveActivity.appBrand(LiveSurfaceBrand(
                name: name,
                handle: handle,
                accentHex: brand.accentHex,
                accentOnHex: brand.accentOnHex,
                gradient: gradient(brand),
                iconData: icon
            ))
        }
        #endif
    }

    /// Sends each booking Live Activity's push token to the server, which
    /// ends the activity once its class is over even if the app is never
    /// opened. A white-label app answers its business's handle, as its push
    /// registration names it; Sessions Go, which spans businesses, answers
    /// nil. Call once, at launch.
    public static func watchLiveActivityTokens(
        client: GraphQLClient,
        businessHandle: @escaping @Sendable () async -> String? = { nil }
    ) {
        #if os(iOS)
        let appBundleId = Bundle.main.bundleIdentifier ?? ""
        #if DEBUG
        let environment = "sandbox"
        #else
        let environment = "production"
        #endif
        BookingLiveActivity.watchPushTokens { activityId, sessionId, token in
            _ = try? await client.run(RegisterBookingLiveActivityMutation(variables: .init(
                sessionId: sessionId,
                liveActivityId: activityId,
                token: token,
                environment: environment,
                appBundleId: appBundleId,
                businessHandle: await businessHandle()
            )))
        }
        #endif
    }

    /// A booking was cancelled: off the Lock Screen and the widgets.
    public static func cancelled(sessionId: ID) {
        #if os(iOS)
        BookingLiveActivity.cancelled(sessionId: sessionId.rawValue)
        #endif
    }
    /// The buyer signed out: nothing of theirs stays on the Lock Screen or
    /// the widgets — no class, address or confirmation code.
    public static func signedOut() {
        #if os(iOS)
        BookingLiveActivity.signedOut()
        #endif
    }
}

/// Hands the server a booking Live Activity's push token, so it can end the
/// activity when the session is over.
struct RegisterBookingLiveActivityMutation: GraphQLOperation {
    static let operationName = "RegisterBookingLiveActivity"
    static let document = """
    mutation RegisterBookingLiveActivity(
      $sessionId: ID!
      $liveActivityId: String!
      $token: String!
      $environment: PushEnvironment!
      $appBundleId: String!
      $businessHandle: String
    ) {
      registerBookingLiveActivity(
        sessionId: $sessionId
        liveActivityId: $liveActivityId
        token: $token
        environment: $environment
        appBundleId: $appBundleId
        businessHandle: $businessHandle
      )
    }
    """

    struct Variables: Encodable, Sendable {
        let sessionId: String
        let liveActivityId: String
        let token: String
        let environment: String
        let appBundleId: String
        let businessHandle: String?
    }

    struct Data: Decodable, Sendable { let registerBookingLiveActivity: Bool }

    let variables: Variables
}

#if DEBUG
extension BookingSurfaces {
    /// `-SessionsDebugLiveSurfaces 1`: books a sample class starting in 25
    /// minutes onto the Lock Screen and the widgets, so both surfaces can be
    /// seen and shot without making a booking. Debug builds only.
    public static func debugSampleIfAsked() {
        guard UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["SessionsDebugLiveSurfaces"] != nil else { return }
        #if os(iOS)
        let start = Date.now.addingTimeInterval(25 * 60)
        BookingLiveActivity.booked(NextBooking(
            sessionId: "debug-sample",
            title: "Sunrise Flow",
            businessName: "Harbour Yoga Downtown",
            businessHandle: "harbour-yoga",
            placeName: "Harbour Street",
            address: "100 Harbour St, Ottawa",
            startAt: start,
            endAt: start.addingTimeInterval(50 * 60),
            spots: ["5", "6"],
            places: 2,
            confirmationCode: "75CR-YCXB",
            accentHex: "#E4402F",
            accentOnHex: "#FFFFFF",
            bookedAt: .now.addingTimeInterval(-35 * 60),
            // A brand gradient, so the sample wears one as a real booking does.
            gradient: BrandMonogram(fromHex: "#A6001C", toHex: "#E4402F", angle: 135).map {
                LiveSurfaceGradient(stops: $0.stops.map { LiveSurfaceGradient.Stop(hex: $0.hex, offset: $0.offset) }, angle: $0.angle, inkHex: $0.ink)
            }
        ))
        #endif
    }
}
#endif

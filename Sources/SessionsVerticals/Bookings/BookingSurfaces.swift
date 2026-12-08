import Foundation
import SessionsModels
import SessionsLiveSurfaces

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
            placeName: "Harbour Street",
            address: "100 Harbour St, Ottawa",
            startAt: start,
            endAt: start.addingTimeInterval(50 * 60),
            spots: ["5", "6"],
            places: 2,
            confirmationCode: "75CR-YCXB",
            accentHex: "#E4402F",
            accentOnHex: "#FFFFFF",
            bookedAt: .now.addingTimeInterval(-35 * 60)
        ))
        #endif
    }
}
#endif

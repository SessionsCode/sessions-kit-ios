#if os(iOS)
import ActivityKit
import Foundation
import SwiftUI
import WidgetKit

/// A booked session on the Lock Screen and in the Dynamic Island, from the
/// moment it is booked until the session starts: the class, the time left,
/// where to go and the party's spot — the booked view's check-in step,
/// where the buyer looks on the way there.
public struct BookingActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        /// "Spot 5", "Spots 3, 4 and 9"; nil with no map. A spot change
        /// updates the activity.
        public var spotsLabel: String?
        public var places: Int

        public init(spotsLabel: String?, places: Int) {
            self.spotsLabel = spotsLabel
            self.places = places
        }
    }

    public var sessionId: String
    public var title: String
    public var businessName: String
    public var placeName: String?
    public var address: String?
    public var startAt: Date
    public var endAt: Date?
    public var confirmationCode: String?
    public var accentHex: String?
    public var accentOnHex: String?
    /// The bar's start: the moment it was booked.
    public var bookedAt: Date

    public init(_ booking: NextBooking) {
        sessionId = booking.sessionId
        title = booking.title
        businessName = booking.businessName
        placeName = booking.placeName
        address = booking.address
        startAt = booking.startAt
        endAt = booking.endAt
        confirmationCode = booking.confirmationCode
        accentHex = booking.accentHex
        accentOnHex = booking.accentOnHex
        bookedAt = min(booking.bookedAt ?? .now, booking.startAt)
    }
}

/// Starts, updates and ends the booking Live Activity, and keeps the widgets'
/// next booking in step. The app calls it where a booking lands, changes or
/// is cancelled; every call is safe when Live Activities are off.
@MainActor
public enum BookingLiveActivity {
    /// How long before the start the activity is worth offering: a class
    /// booked a week out shows on the widget, not as a week-long activity.
    /// (iOS ends an activity after eight hours on its own.)
    public static let window: TimeInterval = 8 * 60 * 60

    /// A booking just landed (or changed): put it on the widgets, and on the
    /// Lock Screen when it starts within ``window``.
    public static func booked(_ booking: NextBooking, now: Date = .now) {
        NextBookingStore.upsert(booking)
        WidgetCenter.shared.reloadAllTimelines()

        let state = BookingActivityAttributes.ContentState(spotsLabel: booking.spotsLabel, places: booking.places)
        let content = ActivityContent(state: state, staleDate: booking.over)
        let sessionId = booking.sessionId
        if Activity<BookingActivityAttributes>.activities.contains(where: { $0.attributes.sessionId == sessionId }) {
            Task.detached {
                for activity in Activity<BookingActivityAttributes>.activities where activity.attributes.sessionId == sessionId {
                    await activity.update(content)
                }
            }
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled,
              booking.startAt > now,
              booking.startAt.timeIntervalSince(now) <= window
        else { return }
        _ = try? Activity.request(attributes: BookingActivityAttributes(booking), content: content, pushType: nil)
    }

    /// The booking was cancelled: off the Lock Screen and the widgets.
    public static func cancelled(sessionId: String) {
        NextBookingStore.remove(sessionId: sessionId)
        WidgetCenter.shared.reloadAllTimelines()
        end(dismissal: .immediate) { $0.sessionId == sessionId }
    }

    /// The buyer signed out: the widgets empty and every activity ends.
    public static func signedOut() {
        NextBookingStore.write([])
        WidgetCenter.shared.reloadAllTimelines()
        end(dismissal: .immediate) { _ in true }
    }

    /// The account's upcoming bookings were read (My sessions): the widgets
    /// follow them, and any activity whose session is over or gone ends.
    public static func upcoming(_ bookings: [NextBooking], now: Date = .now) {
        // A schedule row doesn't know the spots or the code: keep what the
        // booking itself left for the same session.
        let known = Dictionary(NextBookingStore.read(now: now).map { ($0.sessionId, $0) }, uniquingKeysWith: { first, _ in first })
        let merged = bookings.map { booking -> NextBooking in
            guard let earlier = known[booking.sessionId] else { return booking }
            var booking = booking
            if booking.spots.isEmpty { booking.spots = earlier.spots }
            if booking.confirmationCode == nil { booking.confirmationCode = earlier.confirmationCode }
            if booking.address == nil { booking.address = earlier.address }
            if booking.accentHex == nil { booking.accentHex = earlier.accentHex; booking.accentOnHex = earlier.accentOnHex }
            if booking.bookedAt == nil { booking.bookedAt = earlier.bookedAt }
            if booking.businessName.isEmpty { booking.businessName = earlier.businessName }
            if booking.placeName == nil { booking.placeName = earlier.placeName }
            booking.places = max(booking.places, earlier.places)
            return booking
        }
        NextBookingStore.write(merged)
        WidgetCenter.shared.reloadAllTimelines()
        let live = Set(bookings.map(\.sessionId))
        end(dismissal: .default) { !live.contains($0.sessionId) || $0.startAt.addingTimeInterval(60 * 60) < now }
    }

    /// Ends every activity whose booking matches, each fetched and ended in
    /// one task so no activity handle crosses actors.
    private static func end(
        dismissal: ActivityUIDismissalPolicy,
        where matches: @escaping @Sendable (BookingActivityAttributes) -> Bool
    ) {
        Task.detached {
            for activity in Activity<BookingActivityAttributes>.activities where matches(activity.attributes) {
                await activity.end(nil, dismissalPolicy: dismissal)
            }
        }
    }
}
#endif

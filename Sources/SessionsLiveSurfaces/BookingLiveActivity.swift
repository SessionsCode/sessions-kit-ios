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
    /// The server's end push sends a state of its own (`FINAL_CONTENT_STATE`
    /// in sessions-tempo's `end-booking-live-activities.ts`), and iOS drops a
    /// push whose state doesn't decode: a new required field here needs a
    /// value there too.
    public struct ContentState: Codable, Hashable, Sendable {
        /// "Spot 5", "Spots 3, 4 and 9"; nil with no map. A spot change
        /// updates the activity.
        public var spotsLabel: String?
        public var places: Int
        /// How many spots or seats the label names: a count that only
        /// repeats them ("3 seats, 3 people") is left off.
        public var spotCount: Int?

        public init(spotsLabel: String?, places: Int, spotCount: Int? = nil) {
            self.spotsLabel = spotsLabel
            self.places = places
            self.spotCount = spotCount
        }
    }

    public var sessionId: String
    public var title: String
    public var businessName: String
    public var businessHandle: String?
    public var placeName: String?
    public var address: String?
    public var startAt: Date
    public var endAt: Date?
    public var confirmationCode: String?
    public var accentHex: String?
    public var accentOnHex: String?
    /// The business's brand gradient, filling the card. The icon isn't
    /// here — attributes are capped at 4 KB — but in the stored booking.
    public var gradient: LiveSurfaceGradient?
    /// A ticketed show: its places read as tickets.
    public var ticketed: Bool?
    /// The spots are a seated show's seats.
    public var seats: Bool?
    /// The bar's start: the moment it was booked.
    public var bookedAt: Date

    /// When the class is over: the end, or an hour after a start with no
    /// end — ``NextBooking/over``. The activity goes stale, then ends, here.
    public var over: Date { endAt ?? startAt.addingTimeInterval(60 * 60) }

    /// The session's page in the app, or that page with its check-in code
    /// up; nil without the business's handle to find it by.
    func link(showsCheckIn: Bool) -> URL? {
        guard let businessHandle else { return nil }
        return NextBookingLink(sessionId: sessionId, businessHandle: businessHandle, title: title, showsCheckIn: showsCheckIn).url
    }

    public init(_ booking: NextBooking) {
        sessionId = booking.sessionId
        title = booking.title
        businessName = booking.businessName
        businessHandle = booking.businessHandle
        placeName = booking.placeName
        address = booking.address
        startAt = booking.startAt
        endAt = booking.endAt
        confirmationCode = booking.confirmationCode
        accentHex = booking.accentHex
        accentOnHex = booking.accentOnHex
        gradient = booking.gradient
        ticketed = booking.ticketed
        seats = booking.seats
        bookedAt = min(booking.bookedAt ?? .now, booking.startAt)
    }
}

/// The activities whose push tokens are already being watched, so one met
/// both among the running ones and as an update is watched once.
private actor SeenActivities {
    private var ids: Set<String> = []
    func insert(_ id: String) -> Bool { ids.insert(id).inserted }
}

/// Starts, updates and ends the booking Live Activity, and keeps the widgets'
/// next booking in step. The app calls it where a booking lands, changes or
/// is cancelled; every call is safe when Live Activities are off.
@MainActor
public enum BookingLiveActivity {
    /// How long before the start the activity is worth offering: a class
    /// booked a week out shows on the widget, not as a week-long activity.
    /// (iOS ends an activity after eight hours on its own.)
    public nonisolated static let window: TimeInterval = 8 * 60 * 60

    /// The app's own switch for Live Activities (Settings → Live
    /// Activities), on until turned off. iOS's per-app switch still applies
    /// on top of it.
    public static let enabledKey = "sessions.liveActivities.enabled"

    public static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    /// Whether iOS lets this app show Live Activities at all.
    public static var systemAllows: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    /// The switch was flipped. Off ends every activity at once (the widgets
    /// keep the booking); on puts the next booking back on the Lock Screen
    /// when it starts within ``window``.
    public static func setEnabled(_ enabled: Bool, now: Date = .now) {
        UserDefaults.standard.set(enabled, forKey: enabledKey)
        if enabled {
            if let next = NextBookingStore.read(now: now).first(where: { $0.startAt > now }) {
                booked(next, now: now)
            }
        } else {
            end(dismissal: .immediate) { _ in true }
        }
    }

    /// A booking just landed (or changed): put it on the widgets, and on the
    /// Lock Screen when it starts within ``window``.
    public static func booked(_ booking: NextBooking, now: Date = .now) {
        endFinished(now: now)
        NextBookingStore.upsert(booking)
        WidgetCenter.shared.reloadAllTimelines()
        guard isEnabled else {
            end(dismissal: .immediate) { _ in true }
            return
        }

        let state = BookingActivityAttributes.ContentState(spotsLabel: booking.spotsLabel, places: booking.places, spotCount: booking.spots.count)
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
        let attributes = BookingActivityAttributes(booking)
        // With a push token, so the server can end it when the class is over
        // (``watchPushTokens(_:)``); a build without push falls back to none.
        if (try? Activity.request(attributes: attributes, content: content, pushType: .token)) == nil {
            _ = try? Activity.request(attributes: attributes, content: content, pushType: nil)
        }
    }

    /// Where a push token goes: the activity's id, its session and the
    /// token. The app sends it to the server, which ends the activity with
    /// a push once its class is over — iOS only redraws an activity at its
    /// stale date when it chooses to, and keeps it up to eight hours, so
    /// without that push a finished class can read "Now" all morning unless
    /// the app is opened.
    public typealias PushTokenRegistration = @Sendable (_ activityId: String, _ sessionId: String, _ token: String) async -> Void

    /// Hands every booking activity's push token to `register`: the running
    /// ones', and each new one's as iOS issues or rotates it. Called once,
    /// at launch; later calls do nothing.
    public static func watchPushTokens(_ register: @escaping PushTokenRegistration) {
        guard pushTokenRegistration == nil else { return }
        pushTokenRegistration = register
        Task.detached {
            let seen = SeenActivities()
            await withTaskGroup(of: Void.self) { group in
                // Each activity is found again by id inside its own task, so
                // no activity handle crosses into it.
                let watch: @Sendable (String) async -> Void = { id in
                    guard let activity = Activity<BookingActivityAttributes>.activities.first(where: { $0.id == id }),
                          await seen.insert(id)
                    else { return }
                    let sessionId = activity.attributes.sessionId
                    for await token in activity.pushTokenUpdates {
                        await register(id, sessionId, hex(token))
                    }
                }
                for id in Activity<BookingActivityAttributes>.activities.map(\.id) {
                    group.addTask { await watch(id) }
                }
                for await activity in Activity<BookingActivityAttributes>.activityUpdates {
                    let id = activity.id
                    group.addTask { await watch(id) }
                }
            }
        }
    }

    /// Sends every running activity's current token again. A token goes out
    /// once as iOS hands it over, and that send can be lost — signed out
    /// for a moment, offline — so the app repeats it whenever it reads the
    /// account's bookings; the server takes the same token twice as once.
    public static func resendPushTokens() {
        guard let register = pushTokenRegistration else { return }
        Task.detached {
            for activity in Activity<BookingActivityAttributes>.activities {
                guard let token = activity.pushToken else { continue }
                await register(activity.id, activity.attributes.sessionId, hex(token))
            }
        }
    }

    private static var pushTokenRegistration: PushTokenRegistration?

    private nonisolated static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    /// A white-label app's business, as its chrome loaded: the widgets wear
    /// it with nothing booked, and on any booking that carries no brand of
    /// its own. Redraws them only when it changed.
    public static func appBrand(_ brand: LiveSurfaceBrand?) {
        guard NextBookingStore.writeBrand(brand) else { return }
        WidgetCenter.shared.reloadAllTimelines()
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
        let merged = bookings.map { booking in
            known[booking.sessionId].map { booking.filled(from: $0) } ?? booking
        }
        NextBookingStore.write(merged)
        WidgetCenter.shared.reloadAllTimelines()
        // Signed in and online: any token whose first send was lost goes now.
        resendPushTokens()
        let live = Set(bookings.map(\.sessionId))
        end(dismissal: .default) { !live.contains($0.sessionId) || $0.over.isAtOrBefore(now) }
    }

    /// The app opened: any activity whose class is already over comes off
    /// the Lock Screen. The server's end push (``watchPushTokens(_:)``)
    /// normally got there first; this covers an activity it couldn't reach,
    /// which otherwise outlives its class until iOS's eight-hour limit.
    public static func endFinished(now: Date = .now) {
        end(dismissal: .immediate) { $0.over.isAtOrBefore(now) }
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

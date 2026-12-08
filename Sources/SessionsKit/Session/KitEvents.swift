import Foundation

/// What happened in the kit, for the host's `.onSessionsSignIn`,
/// `.onSessionsBooked` and `.onSessionsPurchased` — the web embeds'
/// `sessions:*` events. Each business's account keeps its own latest, so a
/// callback hears only the business of the `.sessions(…)` it sits in.
enum KitEvent: Hashable, Sendable {
    case signedIn(SessionsUser)
    case booked(SessionsBooking)
    case purchased(SessionsPurchase)
}

/// One event as posted: its own identity, so the same event twice is two.
struct KitPostedEvent: Hashable, Sendable {
    let id = UUID()
    let event: KitEvent
}

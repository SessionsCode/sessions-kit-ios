import Foundation

/// Whether a buyer-facing surface may say how many places are left — the
/// mirror of the web's `showsRemainingCount`,
/// with the same cases pinned in `RemainingCountTests`.
///
/// Only a small, meaningful count is shown: at most ``threshold``, and when
/// the room's size is known, no more than its "a few left" share (three, or a
/// fifth of the room) — so a class of twelve says "3 left" but not "8 left",
/// and a 120-place show never says "118 more can join". Zero is `false` too:
/// sold out and "no room for more" are their own copy, which every surface
/// keeps. Staff screens show their own numbers and never ask.
public enum RemainingCount {
    /// The most places a buyer line ever counts out loud.
    public static let threshold = 10

    /// The "a few left" share of a room: three, or a fifth of it.
    public static func fewSpotsThreshold(capacity: Int) -> Int {
        max(3, Int((Double(capacity) * 0.2).rounded(.up)))
    }

    public static func isShown(_ remaining: Int?, capacity: Int? = nil) -> Bool {
        guard let remaining, remaining > 0 else { return false }
        let limit: Int
        if let capacity, capacity > 0 {
            limit = min(threshold, fewSpotsThreshold(capacity: capacity))
        } else {
            limit = threshold
        }
        return remaining <= limit
    }
}

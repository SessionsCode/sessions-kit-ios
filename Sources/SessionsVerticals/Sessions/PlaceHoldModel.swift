import Foundation
import Observation
import SessionsDesignSystem
import SessionsModels

/// How a hold that ran out while the buyer was still checking out was settled.
public enum PlaceHoldEnding: Equatable, Sendable {
    /// Held again for another window.
    case renewed
    /// The places went to somebody else meanwhile. Pay can't help.
    case soldOut
    /// Fewer are left than the hold had — `refusedPlacesLeft` says how many.
    /// Pay can't help; a smaller order can.
    case fewerLeft
    /// No more renewals; Pay re-checks before charging.
    case spent
    /// An assigned-seat hold ran out; Pay re-checks before charging.
    case seatsSpent
}

/// The countdown beside Pay.
public struct PlaceHoldNotice: Equatable, Sendable {
    /// What is held, for the line in the order summary: "2 tickets held for you".
    public let heldText: String
    /// What a sighted buyer reads beside the ring: "9 min left", "0:45 left".
    public let text: String
    /// The time alone, for the bar's quiet line beside the ring: "9 min",
    /// "0:45" in the last minute.
    public let time: String
    /// What VoiceOver reads instead — a fixed time, not a ticking one.
    public let accessibleText: String
    /// Caution in the last minute.
    public let urgent: Bool
    /// When the hold lapses, on this device's clock.
    public let expiresAt: Date
    /// The whole window the ring drains across, so it can say how much is left.
    public let window: TimeInterval

    /// The share of the hold left at `date`, 0–1.
    public func left(at date: Date) -> Double {
        min(1, max(0, expiresAt.timeIntervalSince(date) / max(1, window)))
    }
}

/// What `holdSessionPlaces` answered, in this model's terms.
struct PlaceHoldAnswer: Sendable {
    struct Hold: Sendable {
        let places: Int
        let expiresAt: Date
        let scarce: Bool
    }

    let hold: Hold?
    /// `FULL`, `RENEWAL_SPENT` or `BUSY`.
    let refusal: String?
    let placesLeft: Int?
    let serverTime: Date
    /// The server answered with errors and no hold: treated as no answer.
    let failed: Bool
}

/// The general-admission hold a checkout takes as the buyer continues to pay,
/// and the countdown it shows — the web's `PlaceHoldModel`.
///
/// The hold itself is taken on every capped checkout and is cheap; the notice
/// shows only when the server says places are scarce, decided once as the
/// hold is taken, so an ordinary class never shows a sales-tactic timer and a
/// notice never appears halfway through checkout. Assigned seats are always
/// scarce: those particular seats are the buyer's only while they are held.
///
/// When the hold runs out with the screen still open it is taken again once —
/// the server caps one hold at twenty minutes — and how that went is `ending`.
@MainActor
@Observable
public final class PlaceHoldModel {
    /// How long Continue waits on the hold before letting the buyer through
    /// anyway. A hold that doesn't answer is not a refusal — `checkout` holds
    /// again before it charges — and a slow connection shouldn't stop a buyer
    /// at the door. The web's figure: a cold Worker took 4.3 s.
    static let holdTimeout: Duration = .seconds(6)

    /// From here the countdown says seconds, and the notice turns caution.
    static let lastMinute: TimeInterval = 60

    struct Hold: Equatable {
        let places: Int
        /// When it lapses, on this device's clock.
        let expiresAt: Date
        let scarce: Bool
        /// How long the server held it for, start to lapse.
        var window: TimeInterval = 600
    }

    /// Continue is waiting on the hold.
    public private(set) var holding = false
    /// The most the buyer could have, when Continue was refused — 0 when
    /// none. Cleared as soon as they change the order or try again.
    public private(set) var refusedPlacesLeft: Int?
    public private(set) var ending: PlaceHoldEnding?
    /// When the assigned seats this checkout holds lapse, and how many.
    /// `window` is the map's hold length, for the ring.
    var seatHold: (expiresAt: Date, count: Int, window: TimeInterval)? {
        didSet {
            guard seatHold?.expiresAt != oldValue?.expiresAt || seatHold?.count != oldValue?.count else { return }
            // Seats held afresh: the last seat hold's ending no longer applies.
            if ending == .seatsSpent, let seatHold, seatHold.expiresAt > clock() { ending = nil }
            tick()
        }
    }
    /// How long the renewal gave, fixed as it landed, so what is said about
    /// it never ticks.
    private var renewedFor: TimeInterval = 0

    private(set) var hold: Hold? {
        didSet { if hold != oldValue { tick() } }
    }
    private(set) var now: Date
    private var settled = false

    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var renewed = false
    /// Bumped whenever an answer still in flight stops mattering: Continue
    /// gave up waiting on it, or the screen let go of the places. An answer
    /// from an older generation is dropped rather than starting a countdown
    /// mid-payment or holding places for a buyer who has left.
    @ObservationIgnored private var generation = 0
    /// The generation `release` last ended, to let go of a late hold.
    @ObservationIgnored private var releasedGeneration = -1
    /// Whether the notice shows, decided by the first hold and kept: a notice
    /// that appears halfway through checkout — or vanishes on a renewal —
    /// reads as alarm rather than information.
    @ObservationIgnored private var scarce: Bool?

    @ObservationIgnored private let request: @MainActor (_ places: Int) async -> PlaceHoldAnswer?
    @ObservationIgnored private let sendRelease: @MainActor () async -> Void
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private let sleep: (Duration) async throws -> Void
    /// A count in the session's own noun — "4 tickets", "2 spots".
    @ObservationIgnored var places: (Int) -> String
    /// The same count as what the hold keeps — "2 tickets", "2 spots" —
    /// never "2 people", which reads as if the people were held. Defaults
    /// to `places`.
    @ObservationIgnored var heldPlaces: ((Int) -> String)?
    /// Whether the session, once sold out, takes a waitlist — so a sold-out
    /// ending says the buyer can join it instead.
    @ObservationIgnored var waitlistOpen: () -> Bool = { false }

    init(
        request: @escaping @MainActor (_ places: Int) async -> PlaceHoldAnswer?,
        release: @escaping @MainActor () async -> Void,
        places: @escaping (Int) -> String,
        clock: @escaping () -> Date = Date.init,
        sleep: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.request = request
        self.sendRelease = release
        self.places = places
        self.clock = clock
        self.sleep = sleep
        now = clock()
    }

    // MARK: Taking and letting go

    public enum TakeResult: Equatable, Sendable {
        /// Held, or nothing to hold.
        case held
        /// Fewer left than asked: `refusedPlacesLeft` says how many.
        case refused
        /// No answer in time — let through, since checkout holds again.
        case unknown
    }

    /// Hold `places` before the buyer moves on to pay.
    func take(_ places: Int) async -> TakeResult {
        guard places >= 1 else { return .unknown }
        holding = true
        refusedPlacesLeft = nil
        // A fresh hold supersedes how the last one ended.
        ending = nil
        settled = false
        defer { holding = false }
        let answer = await withTimeout(Self.holdTimeout) { await self.hold(places) }
        guard let answer else {
            // Too late to matter: a hold that lands now is the order's to
            // attach at checkout, not a countdown to start under the form.
            generation += 1
            return .unknown
        }
        switch answer {
        case .stale, .answered(nil):
            return .unknown
        case .answered(let answer?):
            if answer.refusal == "FULL" {
                refusedPlacesLeft = answer.placesLeft ?? 0
                return .refused
            }
            return .held
        }
    }

    /// Forget a refusal the buyer has moved on from.
    func clearRefusal() {
        refusedPlacesLeft = nil
    }

    /// Let go of the places — the buyer left. Best-effort.
    func release() {
        reset()
        generation += 1
        releasedGeneration = generation
        let send = sendRelease
        Task { await send() }
    }

    /// Pay was refused because the places went to somebody else — the hold
    /// lapsed first, or a rival's order outran it. Nothing was charged: the
    /// order was turned away before any card was asked for. It ends the way
    /// a refused renewal does, so the checkout says so and Pay stands down.
    /// `placesLeft` is the most the buyer could have instead.
    func refusedAtPay(placesLeft: Int) {
        timer?.cancel()
        // A hold or renewal still on its way answers a question this closed.
        generation += 1
        hold = nil
        // No countdown under a lost order, seats' included.
        settled = true
        let left = max(0, placesLeft)
        refusedPlacesLeft = left > 0 ? left : nil
        ending = left > 0 ? .fewerLeft : .soldOut
    }

    /// The order has been minted and the buyer is paying: the server gave
    /// its hold a full payment window as it took the order, so the countdown
    /// stops here rather than running out (and renewing) under a payment.
    func settle() {
        timer?.cancel()
        settled = true
    }

    // MARK: What the buyer sees

    /// The notice beside Pay, or nil when there is nothing worth saying.
    public var notice: PlaceHoldNotice? {
        guard let target = countdownTarget else { return nil }
        let remaining = target.expiresAt.timeIntervalSince(now)
        guard remaining > 0 else { return nil }
        let count = (heldPlaces ?? places)(target.count)
        return PlaceHoldNotice(
            heldText: String(format: L10n.string("placeHold.heldForYou %@"), count),
            // Above the last minute the count rounds up, so it is never under
            // 2: "Quedan 2 min", never "Quedan 1 min".
            text: String(format: L10n.string("placeHold.timeLeft %@"), timeLeft(remaining, short: true)),
            time: timeLeft(remaining, short: true),
            accessibleText: String(
                format: L10n.string("placeHold.payUntil %@ %@"),
                SessionsDateFormat.time(target.expiresAt),
                count
            ),
            urgent: remaining <= Self.lastMinute,
            expiresAt: target.expiresAt,
            window: target.window
        )
    }

    /// Said once to VoiceOver: the last minute, then how the hold ended.
    /// Never the ticking time.
    public var announcement: String? {
        if let ending, ending != .renewed {
            let heading = endingMessage(ending)
            return endingDetail(ending).map { "\(heading). \($0)" } ?? heading
        }
        // A renewal is said once, until the renewed hold's own last minute —
        // the one where it really ends.
        if let target = countdownTarget {
            let remaining = target.expiresAt.timeIntervalSince(now)
            if remaining > 0, remaining <= Self.lastMinute { return L10n.string("placeHold.oneMinuteLeft") }
        }
        return ending == .renewed ? endingMessage(.renewed) : nil
    }

    /// What the buyer is told when a hold ended under them: the heading.
    public func endingMessage(_ ending: PlaceHoldEnding) -> String {
        switch ending {
        case .renewed:
            return String(format: L10n.string("placeHold.renewed %@"), timeLeft(renewedFor))
        case .soldOut: return L10n.string("placeHold.soldOutWhileCheckingOut")
        case .fewerLeft: return String(format: L10n.string("placeHold.onlyLeft %@"), places(refusedPlacesLeft ?? 0))
        case .spent, .seatsSpent: return L10n.string("placeHold.holdEnded")
        }
    }

    /// The sentence under `endingMessage`: what it means for the buyer and
    /// what to do. Nil when the heading says it all (a renewal).
    public func endingDetail(_ ending: PlaceHoldEnding) -> String? {
        switch ending {
        case .renewed: nil
        case .soldOut where waitlistOpen(): L10n.string("placeHold.notChargedJoinWaitlist")
        case .soldOut, .fewerLeft: L10n.string("placeHold.notCharged")
        case .spent, .seatsSpent: L10n.string("placeHold.holdEndedBody")
        }
    }

    /// The hold was lost to the choices under it: nothing on the checkout
    /// can be completed.
    public var lost: Bool {
        ending == .soldOut || ending == .fewerLeft
    }

    /// "9 minutes" ("9 min" when `short`), or "0:45" in the last minute —
    /// never "0:60".
    func timeLeft(_ remaining: TimeInterval, short: Bool = false) -> String {
        if remaining > Self.lastMinute {
            let minutes = Int((remaining / 60).rounded(.up))
            return short
                ? String(format: L10n.string("placeHold.minutesShort %lld"), minutes)
                : String(format: L10n.string("placeHold.minutes %lld"), minutes)
        }
        let seconds = max(0, Int(remaining.rounded(.up)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private enum Kind { case tickets, seats }

    /// The hold the countdown follows: places this model took, or seats.
    private var countdownTarget: (kind: Kind, count: Int, expiresAt: Date, window: TimeInterval)? {
        if settled { return nil }
        if let hold {
            return hold.scarce ? (.tickets, hold.places, hold.expiresAt, hold.window) : nil
        }
        guard let seatHold, seatHold.count > 0 else { return nil }
        return (.seats, seatHold.count, seatHold.expiresAt, seatHold.window)
    }

    // MARK: Ticking

    /// Keep the countdown honest: tick once a minute, every second in the
    /// last minute. Call again when the app comes back to the foreground —
    /// a suspended app's timers don't run.
    func tick() {
        timer?.cancel()
        now = clock()
        guard let target = countdownTarget else { return }
        let remaining = target.expiresAt.timeIntervalSince(now)
        if remaining <= 0 {
            // Not `timer`: the renewal's own hold ticks, and must not cancel
            // the request it is waiting on.
            timer = nil
            let kind = target.kind
            Task { await self.expired(kind) }
            return
        }
        let wait: TimeInterval = remaining > Self.lastMinute
            // The next time the minute count changes, or the last-minute line.
            ? min(remaining - Self.lastMinute, (remaining - 0.001).truncatingRemainder(dividingBy: 60) + 0.001)
            : (remaining - 0.001).truncatingRemainder(dividingBy: 1) + 0.001
        let sleep = self.sleep
        timer = Task {
            do { try await sleep(.milliseconds(Int((wait * 1000).rounded(.up)))) } catch { return }
            guard !Task.isCancelled else { return }
            self.tick()
        }
    }

    private func expired(_ kind: Kind) async {
        if kind == .seats {
            ending = .seatsSpent
            return
        }
        guard let previous = hold else { return }
        hold = nil
        if renewed {
            ending = .spent
            return
        }
        // Once, while the buyer is still here.
        renewed = true
        switch await self.hold(previous.places) {
        case .stale:
            return
        case .answered(let answer):
            if let renewed = hold {
                renewedFor = renewed.expiresAt.timeIntervalSince(clock())
                ending = .renewed
            } else if answer?.refusal == "FULL" {
                // Some may still be left, just fewer than the hold had: say
                // how many, and the way back lowers the order to them. None
                // left is said too, so the tickets screen still says it sold
                // out after "Change your order".
                let left = answer?.placesLeft ?? 0
                refusedPlacesLeft = left
                ending = left > 0 ? .fewerLeft : .soldOut
            } else {
                ending = .spent
            }
        }
    }

    // MARK: Requests

    private enum Outcome {
        /// The screen let go (or Continue gave up) while it was on its way.
        case stale
        /// Nil when the server didn't answer or answered with errors.
        case answered(PlaceHoldAnswer?)
    }

    private func hold(_ places: Int) async -> Outcome {
        let generation = self.generation
        let sentAt = clock()
        let answer = await request(places)
        if generation != self.generation {
            // The screen let go while this hold was on its way, and nothing
            // has held since: the release may have reached the server first,
            // so let go of what this answer took.
            if answer?.hold != nil, releasedGeneration == self.generation {
                let send = sendRelease
                Task { await send() }
            }
            return .stale
        }
        guard let answer, !answer.failed else { return .answered(nil) }
        if let held = answer.hold {
            // Count down on this device's clock, corrected by how far it is
            // from the server's — a phone's clock drifts, the server's is the
            // hold's.
            let receivedAt = clock()
            let midpoint = sentAt.addingTimeInterval(receivedAt.timeIntervalSince(sentAt) / 2)
            let offset = answer.serverTime.timeIntervalSince(midpoint)
            let scarce = self.scarce ?? held.scarce
            self.scarce = scarce
            hold = Hold(
                places: held.places,
                expiresAt: held.expiresAt.addingTimeInterval(-offset),
                scarce: scarce,
                window: held.expiresAt.timeIntervalSince(answer.serverTime)
            )
            ending = nil
        }
        return .answered(answer)
    }

    private func reset() {
        timer?.cancel()
        hold = nil
        ending = nil
        refusedPlacesLeft = nil
        renewed = false
        scarce = nil
        settled = false
    }

    /// The first of `operation` and `timeout`; nil when the timeout wins.
    /// The operation keeps running either way — its answer is judged by
    /// `generation` when it lands.
    private func withTimeout<T: Sendable>(
        _ timeout: Duration,
        _ operation: @escaping @MainActor () async -> T
    ) async -> T? {
        let sleep = self.sleep
        return await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
            let race = Race()
            Task { @MainActor in
                let value = await operation()
                if race.finish() { continuation.resume(returning: value) }
            }
            Task { @MainActor in
                try? await sleep(timeout)
                if race.finish() { continuation.resume(returning: nil) }
            }
        }
    }
}

/// Which side of a race finished first.
@MainActor
private final class Race {
    private var done = false

    /// True for the first caller only.
    func finish() -> Bool {
        defer { done = true }
        return !done
    }
}

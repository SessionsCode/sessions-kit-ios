import SwiftUI
import SessionsDesignSystem

// MARK: - The moment a booking lands

/// The moment's one clock, the web's `bookingLanding` and Android's
/// `BookingLanding`: the pressed button becomes the check disc, then the
/// booked page assembles under the sheet's hero — the head first, then each
/// step dropping in after it. About 1.2s end to end, and nothing waits on it:
/// the booked page takes taps as soon as it is there.
public enum BookingLanding {
    /// How long the pressed button plays its check before the booked page
    /// takes the sheet.
    public static let disc: Duration = .milliseconds(480)
    /// Each step's own entrance.
    static let stepDuration: Double = 0.34

    /// When the piece at `order` starts, after the booked page is in: the
    /// hero at once, the head a beat later, then each step 70ms after the
    /// one above it.
    static func delay(_ order: Int) -> Double {
        switch order {
        case ..<1: return 0
        case 1: return 0.08
        default: return min(0.6, 0.2 + 0.07 * Double(order - 2))
        }
    }
}

extension EnvironmentValues {
    /// The booked page under it is assembling: each piece marked with
    /// ``SwiftUI/View/bookingAssemblyStep(_:settles:)`` arrives in turn
    /// rather than being there. Only on the transition the buyer just
    /// watched — a booked page opened later is simply there.
    @Entry var bookingAssemblyPlays = false
}

extension View {
    /// One piece of a just-booked page arriving in its turn (`order`: 0 the
    /// hero, 1 the head, then each step): the hero settles into place from a
    /// touch larger (`settles`), the rest drop in from just above. Under
    /// Reduce Motion every piece fades in together, nothing moving.
    func bookingAssemblyStep(_ order: Int, settles: Bool = false) -> some View {
        modifier(BookingAssemblyStep(order: order, settles: settles))
    }
}

private struct BookingAssemblyStep: ViewModifier {
    let order: Int
    let settles: Bool

    @Environment(\.bookingAssemblyPlays) private var plays
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrived = false

    func body(content: Content) -> some View {
        let waiting = plays && !arrived
        let moves = waiting && !reduceMotion
        content
            .opacity(waiting ? 0 : 1)
            .scaleEffect(moves && settles ? 1.05 : 1, anchor: .bottom)
            .offset(y: moves && !settles ? -10 : 0)
            .onAppear {
                guard plays, !arrived else { return }
                let animation: Animation = reduceMotion
                    ? .easeInOut(duration: 0.25)
                    : .smooth(duration: BookingLanding.stepDuration).delay(BookingLanding.delay(order))
                withAnimation(animation) { arrived = true }
            }
    }
}

/// The pressed button, once the booking has landed: it closes in on its own
/// centre into a large accent disc, the check pops in, a short burst of the
/// brand's colours goes up from it, and the phone taps once. Under Reduce
/// Motion the button crossfades to the disc and its check, with no burst.
/// Drawn over the button it replaces, which it hides.
struct BookingSuccessDisc: View {
    /// The disc's size, a step larger than the button's height.
    static let size: CGFloat = 60

    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var closed = false
    @State private var checked = false

    var body: some View {
        GeometryReader { proxy in
            let full = proxy.size
            let side = Self.size
            ZStack {
                if checked && !reduceMotion {
                    CelebrationBurst()
                        .frame(width: 280, height: 220)
                        .allowsHitTesting(false)
                }
                RoundedRectangle(cornerRadius: closed ? side / 2 : brand.radii.button, style: .continuous)
                    .fill(brand.accentColor)
                    .frame(width: closed ? side : full.width, height: closed ? side : full.height)
                    .overlay {
                        Image(systemName: "checkmark")
                            .font(.system(.title2, weight: .bold))
                            .foregroundStyle(brand.accentOnColor)
                            .scaleEffect(checked || reduceMotion ? 1 : 0.4)
                            .opacity(checked ? 1 : 0)
                    }
            }
            .frame(width: full.width, height: full.height)
        }
        .accessibilityHidden(true)
        .sensoryFeedback(.success, trigger: checked) { _, now in now }
        .onAppear {
            if reduceMotion {
                closed = true
                withAnimation(.easeInOut(duration: 0.2)) { checked = true }
            } else {
                withAnimation(.smooth(duration: 0.28)) { closed = true }
                withAnimation(.spring(duration: 0.32, bounce: 0.45).delay(0.16)) { checked = true }
            }
        }
    }
}

/// A one-beat burst of brand-tinted confetti around a point: the loudest
/// thing in a calm sheet for under a second, then gone — the web's
/// `CelebrationBurst`. Never loops; not drawn under Reduce Motion.
struct CelebrationBurst: View {
    private static let count = 26
    private static let duration: Double = 0.9

    @Environment(\.brandTheme) private var brand
    @State private var start = Date()
    /// Thrown once: a parent redrawing mid-burst keeps the same particles.
    @State private var particles: [Particle] = (0..<count).map { Particle(index: $0) }

    var body: some View {
        TimelineView(.animation(paused: false)) { context in
            let elapsed = context.date.timeIntervalSince(start)
            Canvas { canvas, size in
                let t = min(1, elapsed / Self.duration)
                guard t < 1 else { return }
                let eased = 1 - pow(1 - t, 3)
                let alpha = t < 0.6 ? 1 : 1 - (t - 0.6) / 0.4
                let origin = CGPoint(x: size.width / 2, y: size.height / 2)
                let tints = [brand.accentColor, brand.accentTextColor, brand.accentColor.opacity(0.55)]
                for particle in particles {
                    let x = origin.x + particle.vx * eased
                    let y = origin.y + particle.vy * eased + 110 * t * t
                    var layer = canvas
                    layer.opacity = alpha
                    layer.translateBy(x: x, y: y)
                    layer.rotate(by: .radians(particle.spin * t))
                    let rect = CGRect(x: -particle.size / 2, y: -particle.size / 4, width: particle.size, height: particle.size / 2)
                    layer.fill(Path(rect), with: .color(tints[particle.index % tints.count]))
                }
            }
        }
        .onAppear { start = Date() }
        .accessibilityHidden(true)
    }

    private struct Particle {
        let index: Int
        let vx: CGFloat
        let vy: CGFloat
        let size: CGFloat
        let spin: Double

        init(index: Int) {
            self.index = index
            // Mostly upward, fanned either side of straight up.
            let angle = -Double.pi / 2 + (Double.random(in: 0...1) - 0.5) * Double.pi * 1.5
            let speed = CGFloat.random(in: 70...130)
            vx = cos(angle) * speed
            vy = sin(angle) * speed
            size = CGFloat.random(in: 5...9)
            spin = Double.random(in: -8...8)
        }
    }
}

// MARK: - Reminders before class

/// Whether this device will get a push before the booked session: what the
/// app's host says of the system's notification permission. The step offers
/// reminders while it is `.notDetermined`, and says they're on once `.granted`.
public enum PushReminderStatus: Sendable, Equatable {
    case notDetermined
    case granted
    case declined
}

/// What the app gives the shared booking screens to offer reminders: how the
/// system's notification permission stands, and the one way to ask for it —
/// which also registers the device for push once it is granted. An app that
/// sends no push (Sessions Kit's host) gives none, and the step never shows.
public struct PushReminders: Sendable {
    public let status: @MainActor @Sendable () async -> PushReminderStatus
    public let request: @MainActor @Sendable () async -> PushReminderStatus

    public init(
        status: @escaping @MainActor @Sendable () async -> PushReminderStatus,
        request: @escaping @MainActor @Sendable () async -> PushReminderStatus
    ) {
        self.status = status
        self.request = request
    }
}

/// The reminder step's state on one booked page: offered, until the buyer
/// answers the system's prompt; then on (they allowed it) or gone.
public enum ReminderStep: Sendable, Hashable {
    /// "Remind me before class", with Turn on.
    case offered
    /// "Reminders on for this class", a done step.
    case on

    /// The step a booked page opens with, from how the app's notification
    /// permission stands: offered while the system can still ask, on when the
    /// app already may notify (Go and Blueprint draw the same row either
    /// way), none when the buyer declined or the app can't say.
    public init?(_ status: PushReminderStatus?) {
        switch status {
        case .notDetermined: self = .offered
        case .granted: self = .on
        case .declined, nil: return nil
        }
    }
}

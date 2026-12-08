import SwiftUI

/// The shared motion vocabulary — the native counterpart of the web's
/// `CollapseTransition`. Conditional content animates in and out with
/// ``AnyTransition/sessionsCollapse``, a removed row waits ``leaveDuration``
/// before the refetch, and every animation passes through
/// ``animation(_:reduceMotion:)`` so Reduce Motion keeps the end state and
/// drops the movement.
public enum SessionsMotion {
    /// Skeleton → content → error swaps.
    public static let swap = Animation.easeInOut(duration: 0.2)
    /// A banner, error line or card appearing or leaving.
    public static let reveal = Animation.spring(response: 0.32, dampingFraction: 0.9)
    /// A row collapsing out after a confirmed removal.
    public static let leave = Animation.easeInOut(duration: 0.28)
    /// How long to hold a refetch so a removed row can finish leaving —
    /// refetching sooner unmounts it mid-collapse.
    public static let leaveDuration: Duration = .milliseconds(320)

    /// `animation`, or a plain fade when Reduce Motion is on.
    public static func animation(_ animation: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.15) : animation
    }
}

public extension AnyTransition {
    /// Fade + collapse + a slight scale from the top edge: the default for an
    /// element whose presence is conditional. Pair it with an animation on
    /// the container (`.animation(SessionsMotion.reveal, value:)`) so the
    /// space it leaves folds with it.
    static var sessionsCollapse: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.98, anchor: .top)),
            removal: .opacity.combined(with: .scale(scale: 0.96, anchor: .top))
        )
    }
}

public extension AnyTransition {
    /// One sign-in step handing over to the next: the new one comes up from
    /// the trailing side as the old one leaves, a few points at most.
    static var signInStep: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(x: 24)),
            removal: .opacity.combined(with: .offset(x: -24))
        )
    }
}

public extension View {
    /// Animates changes to `value` with `animation`, falling back to a short
    /// fade under Reduce Motion.
    func sessionsAnimation<V: Equatable>(_ animation: Animation = SessionsMotion.reveal, value: V) -> some View {
        modifier(SessionsAnimationModifier(animation: animation, value: value))
    }
}

private struct SessionsAnimationModifier<V: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let animation: Animation
    let value: V

    func body(content: Content) -> some View {
        content.animation(SessionsMotion.animation(animation, reduceMotion: reduceMotion), value: value)
    }
}

/// An inline error line in the critical token with a leading icon. It
/// carries its own `.sessionsCollapse` transition: show it with
/// `if let error { SessionsInlineError(error) }` and put
/// `.sessionsAnimation(value: error)` on the container, so the line and the
/// gap it takes fold in and out together instead of popping.
public struct SessionsInlineError: View {
    private let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var body: some View {
        Label {
            Text(message)
        } icon: {
            Image(systemName: "exclamationmark.circle.fill")
        }
        .font(SessionsTypography.rowSubtitle)
        .foregroundStyle(Color.sessionsCriticalText)
        .frame(maxWidth: .infinity, alignment: .leading)
        .transition(.sessionsCollapse)
    }
}

public extension SessionsMotion {
    /// A slight pop: past full size and settling, for an action that arrives
    /// once a screen has loaded (never in its skeleton).
    static let popIn = Animation.spring(response: 0.38, dampingFraction: 0.62)
}

public extension View {
    /// Pops the view in when it first appears — from a touch smaller, past
    /// full size, settling — with a fade: an action that wasn't in the
    /// skeleton arriving with the loaded screen. Reduce Motion just shows it.
    func sessionsPopIn() -> some View {
        modifier(SessionsPopIn())
    }
}

private struct SessionsPopIn: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(shown || reduceMotion ? 1 : 0.92)
            .opacity(shown || reduceMotion ? 1 : 0)
            .onAppear {
                guard !shown, !reduceMotion else { return }
                withAnimation(SessionsMotion.popIn) { shown = true }
            }
    }
}

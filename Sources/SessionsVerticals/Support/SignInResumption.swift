/// Carries what a viewer pressed before they were asked to sign in — "Book",
/// "Sign up" — across the sign-in sheet, and runs it once they have, so they
/// land in that checkout rather than back where they started.
///
/// Two things have to be true first, and they finish in either order: the
/// sign-in has resolved (the app has loaded the user), and the sheet has
/// finished dismissing — SwiftUI can't present the next sheet while this one
/// is still leaving. A sheet dismissed without a sign-in drops the action.
///
/// Owned by each app's `AppSession`: `begin` when it raises the sheet,
/// `signInStarted` / `signInResolved` around `handleSignIn`, and
/// `sheetDismissed` from the sheet's `onDismiss`.
@MainActor
public final class SignInResumption {
    private var action: (@MainActor () -> Void)?
    private var started = false
    private var resolved: Bool?
    private var dismissed = false

    public init() {}

    /// The sheet is being raised for `action` (nil: nothing to resume).
    public func begin(_ action: (@MainActor () -> Void)?) {
        self.action = action
        started = false
        resolved = nil
        dismissed = false
    }

    /// A sign-in went through and the app is loading the user; the sheet is
    /// about to dismiss, and that dismissal is not a cancel.
    public func signInStarted() {
        started = true
    }

    /// The app finished loading the user — `signedIn` false if that failed.
    public func signInResolved(signedIn: Bool) {
        resolved = signedIn
        resumeIfReady()
    }

    /// The sheet finished dismissing.
    public func sheetDismissed() {
        guard started else {
            action = nil
            return
        }
        dismissed = true
        resumeIfReady()
    }

    private func resumeIfReady() {
        guard dismissed, let signedIn = resolved else { return }
        let action = self.action
        self.action = nil
        started = false
        if signedIn { action?() }
    }
}

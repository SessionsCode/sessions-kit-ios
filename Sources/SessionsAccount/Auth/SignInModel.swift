// The buyer apps' shared screens are iPhone-only (UIKit, Stripe, passkeys);
// the package still builds on macOS for its tests, so they compile away there.
#if canImport(UIKit)
import Foundation
import SessionsDesignSystem
import Observation
import SessionsAuth

/// Runs the platform's passkey sheets for the model, so the model's choices
/// can be tested without `ASAuthorization`. `PasskeyCoordinator` in the app.
@MainActor
protocol SignInPasskeyCeremonies: AnyObject {
    func signIn(optionsJSON: String) async throws -> String
    func autoFill(optionsJSON: String) async throws -> String
    func cancelAutoFill()
    func register(optionsJSON: String) async throws -> String
    func isCancellation(_ error: Error) -> Bool
    func isAlreadyRegistered(_ error: Error) -> Bool
    /// The server said this passkey is on no account: have the password
    /// manager forget it (`PasskeyCoordinator.reportUnknownPasskey`).
    func reportUnknownPasskey(credentialJSON: String)
}

@MainActor
@Observable
final class SignInModel {
    enum Step: Sendable, Equatable {
        case email
        /// Name and email, for an address with no account.
        case createAccount
        case code(email: String)
        /// Signed in with a code because the account has no passkey: one
        /// offer to add one before the hand-off.
        case offerPasskey
    }

    var email: String = "" {
        // A passkey failure is about the passkey, and "enter a valid email"
        // about the address before this edit: once it changes, both are stale.
        didSet {
            if email != oldValue {
                passkeyProblem = nil
                error = nil
            }
        }
    }
    var name: String = "" {
        didSet { if name != oldValue { nameError = nil } }
    }
    var code: String = "" {
        // Typing the code is the answer to a failed sign-up passkey: it goes
        // ahead without one.
        didSet { if !code.isEmpty { signUpPasskeyProblem = nil } }
    }
    var step: Step = .email
    var error: String?
    var nameError: String?
    /// Why a passkey didn't sign in; drawn as a callout under the passkey button.
    var passkeyProblem: SignInProblem?
    var isSending: Bool = false
    /// A passkey sheet (sign-in, sign-up or offer) is up, so its button spins.
    var isPasskeyBusy: Bool = false
    /// The passkey made from the code step's card, sealed by the server and
    /// waiting for the code that makes it the account's.
    private(set) var signUpPasskeyToken: String?
    /// Why the code step's passkey couldn't be saved; drawn in its card.
    var signUpPasskeyProblem: SignInProblem?

    /// Whether the code being entered creates an account (resend asks for
    /// another create-account code, not a sign-in one).
    private(set) var creatingAccount = false
    /// The address `startCreatingAccount` was handed: a guest's checkout may
    /// not have asked for a name, and the account doesn't need one. It holds
    /// while that is still the address, so a refused code can be retried from
    /// the form without a name the guest was never asked for; an address typed
    /// by hand asks for one as usual. The web's `#nameOptionalFor`.
    private var nameOptionalFor: String?
    private let auth: AuthClient
    private let ceremonies: SignInPasskeyCeremonies?
    private let onSignedIn: @MainActor () async -> Void
    private var autoFillTask: Task<Void, Never>?

    init(
        auth: AuthClient,
        ceremonies: SignInPasskeyCeremonies? = nil,
        onSignedIn: @escaping @MainActor () async -> Void
    ) {
        self.auth = auth
        self.ceremonies = ceremonies
        self.onSignedIn = onSignedIn
    }

    var canSubmitEmail: Bool {
        !isSending && email.contains("@") && email.contains(".")
    }

    var canSubmitCode: Bool {
        !isSending && code.count >= 6
    }

    /// The code step offers a passkey: creating an account, with a sheet to
    /// run it on (a build without passkeys goes to the code alone).
    var offersSignUpPasskey: Bool {
        creatingAccount && ceremonies != nil
    }

    /// A full code waits for "Create" instead of submitting itself: while the
    /// sign-up's passkey card is on offer and no passkey is made yet, so the
    /// passkey can come first. Everywhere else — signing in, a build with no
    /// card, a passkey already made — the code submits itself.
    var holdsCompleteCode: Bool {
        offersSignUpPasskey && signUpPasskeyToken == nil
    }

    // MARK: Sign in

    func sendMagicCode() async {
        guard !isSending else { return }
        // The button stays live (a greyed primary reads as broken); an address
        // that can't be one is explained instead.
        guard canSubmitEmail else {
            error = SignInCopy.invalidEmail
            return
        }
        isSending = true
        defer { isSending = false }
        error = nil
        passkeyProblem = nil
        do {
            let errors = creatingAccount
                ? try await auth.createAccount(email: email, name: name.trimmingCharacters(in: .whitespaces))
                : try await auth.requestMagicCode(email: email)
            if let first = errors.first {
                error = first.message
                return
            }
            stopAutoFill()
            step = .code(email: email)
        } catch {
            self.error = error.sessionsFriendlyMessage
        }
    }

    func redeemCode() async {
        guard canSubmitCode else { return }
        guard case .code(let email) = step else { return }
        isSending = true
        defer { isSending = false }
        error = nil
        do {
            let signIn = try await auth.redeemCode(email: email, code: code, passkey: signUpPasskeyToken)
            signUpPasskeyToken = nil
            // A returning account that took a code because it has no passkey
            // is asked once — unless it said no lately. A new account was
            // asked on the step before its code.
            if !creatingAccount, signIn.hasPasskey == false, ceremonies != nil,
               !SignInPasskeyOffer.declinedRecently {
                step = .offerPasskey
                return
            }
            await onSignedIn()
        } catch {
            self.error = error.sessionsFriendlyMessage
        }
    }

    // MARK: Passkey sign-in

    /// Arms the email field's passkey autofill. Silent: a failure here just
    /// means the QuickType bar offers nothing.
    func startAutoFill() {
        guard let ceremonies, autoFillTask == nil, step == .email else { return }
        autoFillTask = Task { [weak self] in
            guard let self else { return }
            defer { self.autoFillTask = nil }
            guard let options = try? await self.auth.startPasskeySignIn(email: nil) else { return }
            guard !Task.isCancelled else { return }
            guard let credential = try? await ceremonies.autoFill(optionsJSON: options) else { return }
            await self.completePasskeySignIn(credential: credential)
        }
    }

    func stopAutoFill() {
        autoFillTask?.cancel()
        autoFillTask = nil
        ceremonies?.cancelAutoFill()
    }

    /// The "Use passkey" button: stands the autofill down (one request at a
    /// time, and the server keeps only the newest challenge), then runs the
    /// modal sheet.
    func signInWithPasskey() async {
        guard let ceremonies else { return }
        stopAutoFill()
        isPasskeyBusy = true
        defer { isPasskeyBusy = false }
        guard let options = await beginPasskeySignIn() else { return }
        do {
            let credential = try await ceremonies.signIn(optionsJSON: options)
            await completePasskeySignIn(credential: credential)
        } catch {
            // Closing the sheet — or having no passkey to pick — is "no
            // passkey used", not a broken one: the same callout the web shows
            // for `NotAllowedError`, with a try-again and the code.
            passkeyProblem = ceremonies.isCancellation(error)
                ? SignInProblem(.passkeyNone)
                : SignInProblem(.passkeyFailed)
        }
    }

    func beginPasskeySignIn() async -> String? {
        isSending = true
        defer { isSending = false }
        error = nil
        passkeyProblem = nil
        do {
            return try await auth.startPasskeySignIn(email: email.isEmpty ? nil : email)
        } catch {
            passkeyProblem = SignInProblem(.passkeyFailed, message: error.sessionsFriendlyMessage)
            return nil
        }
    }

    func completePasskeySignIn(credential: String) async {
        isSending = true
        defer { isSending = false }
        error = nil
        passkeyProblem = nil
        do {
            _ = try await auth.finishPasskeySignIn(credential: credential)
            stopAutoFill()
            await onSignedIn()
        } catch {
            // On no account any more: the password manager should stop
            // offering it, as the web and Android tell theirs.
            if (error as? AuthError)?.isUnknownPasskey == true {
                ceremonies?.reportUnknownPasskey(credentialJSON: credential)
            }
            passkeyProblem = SignInProblem(.passkeyFailed, message: error.sessionsFriendlyMessage)
        }
    }

    /// The system passkey sheet failed (not dismissed — that says nothing).
    func passkeyCeremonyFailed() {
        passkeyProblem = SignInProblem(.passkeyFailed)
    }

    // MARK: Create an account

    func showCreateAccount() {
        stopAutoFill()
        error = nil
        nameError = nil
        passkeyProblem = nil
        step = .createAccount
    }

    func showSignIn() {
        error = nil
        nameError = nil
        creatingAccount = false
        nameOptionalFor = nil
        step = .email
        startAutoFill()
    }

    /// Asks for the create-account code; its step offers a passkey on top.
    func createAccount() async {
        guard !isSending else { return }
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        let nameOptional = nameOptionalFor != nil
            && nameOptionalFor == email.trimmingCharacters(in: .whitespaces)
        guard !trimmedName.isEmpty || nameOptional else {
            nameError = SignInCopy.nameRequired
            return
        }
        guard canSubmitEmail else {
            error = SignInCopy.invalidEmail
            return
        }
        isSending = true
        defer { isSending = false }
        error = nil
        do {
            let errors = try await auth.createAccount(email: email, name: trimmedName)
            if let first = errors.first {
                error = first.message
                return
            }
            creatingAccount = true
            signUpPasskeyToken = nil
            signUpPasskeyProblem = nil
            code = ""
            step = .code(email: email)
        } catch {
            self.error = error.sessionsFriendlyMessage
        }
    }

    /// The code step's passkey: made against no account, sealed by the
    /// server, attached by the code.
    func createSignUpPasskey() async {
        guard let ceremonies, creatingAccount, case .code(let email) = step,
              signUpPasskeyToken == nil, !isPasskeyBusy else { return }
        isPasskeyBusy = true
        defer { isPasskeyBusy = false }
        signUpPasskeyProblem = nil
        do {
            let ceremony = try await auth.startSignUpPasskey(
                email: email,
                name: name.trimmingCharacters(in: .whitespaces)
            )
            let credential = try await ceremonies.register(optionsJSON: ceremony.optionsJSON)
            signUpPasskeyToken = try await auth.finishSignUpPasskey(token: ceremony.token, credential: credential)
        } catch {
            // Dismissed: nothing to say, the card stays. Failed: the card says
            // so, with a try-again; the code works either way.
            if ceremonies.isCancellation(error) { return }
            signUpPasskeyProblem = SignInProblem(
                .passkeyCreateFailed,
                message: (error as? AuthError)?.userFacingMessage
            )
        }
    }

    /// Opens on an account a confirmation already asked for: a guest who has
    /// just paid with `email` tapped "Create account", and the app sent the
    /// code before raising the sheet (`SignInAccountStart`). Sent, the sheet
    /// lands on the code step, in create-account mode, rather than a form
    /// asking again for what the guest typed a minute ago. Refused (`error`),
    /// it lands on the create-account form with the reason, to fix or retry
    /// from there. An address that already has an account got a sign-in code
    /// instead; the step is the same either way.
    func startCreatingAccount(email: String, name: String?, error: String?) {
        stopAutoFill()
        let trimmed = email.trimmingCharacters(in: .whitespaces)
        self.email = trimmed
        self.name = name?.trimmingCharacters(in: .whitespaces) ?? ""
        nameOptionalFor = trimmed
        creatingAccount = true
        signUpPasskeyToken = nil
        signUpPasskeyProblem = nil
        passkeyProblem = nil
        nameError = nil
        code = ""
        if let error {
            step = .createAccount
            self.error = error
        } else {
            step = .code(email: trimmed)
            self.error = nil
        }
    }

    // MARK: The offer after a code sign-in

    func addOfferedPasskey() async {
        guard let ceremonies, step == .offerPasskey, !isPasskeyBusy else { return }
        isPasskeyBusy = true
        defer { isPasskeyBusy = false }
        error = nil
        do {
            let options = try await auth.startPasskeyCreate()
            let credential = try await ceremonies.register(optionsJSON: options)
            try await auth.finishPasskeyCreate(credential: credential)
        } catch {
            if ceremonies.isCancellation(error) { return }
            // Already on this device: what was asked for is true.
            if !ceremonies.isAlreadyRegistered(error) {
                self.error = (error as? AuthError)?.userFacingMessage ?? SignInCopy.passkeyCreateFailed
                return
            }
        }
        await onSignedIn()
    }

    func declineOfferedPasskey() async {
        guard step == .offerPasskey else { return }
        SignInPasskeyOffer.rememberDeclined()
        await onSignedIn()
    }

    func backToEmail() {
        step = creatingAccount ? .createAccount : .email
        code = ""
        error = nil
        passkeyProblem = nil
        signUpPasskeyProblem = nil
        // A passkey made for the address being changed can't be claimed by
        // another address's code.
        signUpPasskeyToken = nil
        if step == .email { startAutoFill() }
    }
}

/// Sign-in's own errors (`signIn { errors { message } }`) are written for
/// people, so the form shows them; anything else gets the standard line.
extension AuthError: UserFacingMessage {
    public var userFacingMessage: String? {
        switch self {
        case .operation(let errors): return errors.first?.message
        }
    }
}

#endif

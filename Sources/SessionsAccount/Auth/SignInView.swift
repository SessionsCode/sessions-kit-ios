// The buyer apps' shared screens are iPhone-only (UIKit, Stripe, passkeys);
// the package still builds on macOS for its tests, so they compile away there.
#if canImport(UIKit)
import SwiftUI
import SessionsAuth
import SessionsDesignSystem
import SessionsVerticals

/// The buyer apps' sign-in sheet: email code or passkey. Each app passes its
/// own auth client, passkey domain and what to do once signed in or cancelled.
/// With no passkey domain (Sessions Kit, inside a business's own app, which
/// can't hold Sessions' `webcredentials`) it signs in with the code alone.
public struct SignInView: View {
    /// Why the sheet was raised — its title and prompt say so ("Sign in to
    /// book", and what for), since the button that raised it keeps its own
    /// label. Nil for a plain sign-in.
    var purpose: SignInPurpose?
    /// Who the sign-in is for: a white-label app names its business.
    private let identity: SignInIdentity
    private let authClient: AuthClient
    private let webcredentialsDomain: String?
    private let onSignedIn: @MainActor () async -> Void
    private let onCancel: @MainActor () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var model: SignInModel?
    @State private var passkeyCoordinator = PasskeyCoordinator()

    public init(
        purpose: SignInPurpose? = nil,
        identity: SignInIdentity = .sessions,
        authClient: AuthClient,
        webcredentialsDomain: String?,
        onSignedIn: @escaping @MainActor () async -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        self.purpose = purpose
        self.identity = identity
        self.authClient = authClient
        self.webcredentialsDomain = webcredentialsDomain
        self.onSignedIn = onSignedIn
        self.onCancel = onCancel
    }

    public var body: some View {
        NavigationStack {
            Group {
                if let model {
                    content(model)
                } else {
                    SignInBackdrop().ignoresSafeArea()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                SessionsCloseToolbarItem {
                    // On the offer the account is already signed in, so
                    // closing is "not now", not a cancelled sign-in: it
                    // still hands off.
                    if let model, model.step == .offerPasskey {
                        Task { await model.declineOfferedPasskey() }
                        return
                    }
                    onCancel()
                    dismiss()
                }
            }
        }
        // As tall as the step it shows, not the whole screen.
        .signInSheetSizing()
        .task {
            let model = SignInModel(
                auth: authClient,
                ceremonies: webcredentialsDomain.map {
                    CoordinatorCeremonies(coordinator: passkeyCoordinator, relyingParty: $0)
                }
            ) {
                await onSignedIn()
                dismiss()
            }
            self.model = model
            if let start = purpose?.accountStart {
                // A confirmation's "Create account" already sent the code:
                // straight to it, in create-account mode.
                model.startCreatingAccount(email: start.email, name: start.name, error: start.error)
            } else {
                // The QuickType bar offers this site's passkeys on the email field.
                model.startAutoFill()
            }
        }
        .onDisappear { model?.stopAutoFill() }
        // On the offer the account is already signed in: a swipe away would
        // skip the hand-off. Continue (or adding the passkey) is the way out.
        .interactiveDismissDisabled(model?.step == .offerPasskey)
    }

    private func content(_ model: SignInModel) -> some View {
        @Bindable var model = model
        return SignInScaffold(identity: identity) {
            switch model.step {
            case .email:
                SignInEmailStep(
                    title: purpose?.heading,
                    message: purpose?.reason
                        ?? (webcredentialsDomain == nil ? L10n.string("signIn.prompt.code") : L10n.string("signIn.prompt")),
                    email: $model.email,
                    error: model.error,
                    isBusy: model.isSending,
                    onSend: { Task { await model.sendMagicCode() } },
                    onPasskey: webcredentialsDomain == nil ? nil : { Task { await model.signInWithPasskey() } },
                    isPasskeyBusy: model.isPasskeyBusy,
                    passkeyProblem: model.passkeyProblem,
                    onDismissProblem: { model.passkeyProblem = nil },
                    onCreateAccount: { model.showCreateAccount() }
                )
                .transition(.signInStep)
            case .createAccount:
                SignInCreateAccountStep(
                    // Opened from a confirmation's offer: "Create a Sessions
                    // account to continue with Harbour Yoga."
                    message: purpose?.accountStart != nil ? purpose?.reason : nil,
                    name: $model.name,
                    email: $model.email,
                    error: model.error,
                    nameError: model.nameError,
                    isBusy: model.isSending,
                    onCreate: { Task { await model.createAccount() } },
                    onSignIn: { model.showSignIn() }
                )
                .transition(.signInStep)
            case .code(let email):
                SignInCodeStep(
                    email: email,
                    code: $model.code,
                    error: model.error,
                    isBusy: model.isSending,
                    onVerify: { Task { await model.redeemCode() } },
                    onResend: { Task { await model.sendMagicCode() } },
                    onChangeEmail: { model.backToEmail() },
                    signUpPasskey: model.offersSignUpPasskey
                        ? SignInSignUpPasskey(
                            isSaved: model.signUpPasskeyToken != nil,
                            isBusy: model.isPasskeyBusy,
                            problem: model.signUpPasskeyProblem,
                            onCreate: { Task { await model.createSignUpPasskey() } },
                            onDismissProblem: { model.signUpPasskeyProblem = nil }
                        )
                        : nil,
                    creatingAccount: model.creatingAccount,
                    holdsCompleteCode: model.holdsCompleteCode
                )
                .transition(.signInStep)
            case .offerPasskey:
                SignInOfferPasskeyStep(
                    error: model.error,
                    isBusy: model.isPasskeyBusy,
                    onAdd: { Task { await model.addOfferedPasskey() } },
                    onContinue: { Task { await model.declineOfferedPasskey() } }
                )
                .transition(.signInStep)
            }
        }
        .sessionsAnimation(value: model.step)
    }
}

/// `PasskeyCoordinator`, as the model's ceremony runner.
@MainActor
final class CoordinatorCeremonies: SignInPasskeyCeremonies {
    private let coordinator: PasskeyCoordinator
    private let relyingParty: String

    init(coordinator: PasskeyCoordinator, relyingParty: String) {
        self.coordinator = coordinator
        self.relyingParty = relyingParty
    }

    func signIn(optionsJSON: String) async throws -> String {
        try await coordinator.signIn(optionsJSON: optionsJSON, relyingPartyIdentifier: relyingParty)
    }

    func autoFill(optionsJSON: String) async throws -> String {
        try await coordinator.autoFillSignIn(optionsJSON: optionsJSON, relyingPartyIdentifier: relyingParty)
    }

    func cancelAutoFill() { coordinator.cancelAutoFill() }

    func register(optionsJSON: String) async throws -> String {
        try await coordinator.register(optionsJSON: optionsJSON, relyingPartyIdentifier: relyingParty)
    }

    func isCancellation(_ error: Error) -> Bool { PasskeyCoordinator.isCancellation(error) }

    func isAlreadyRegistered(_ error: Error) -> Bool { PasskeyCoordinator.isAlreadyRegistered(error) }
    func reportUnknownPasskey(credentialJSON: String) {
        PasskeyCoordinator.reportUnknownPasskey(credentialJSON: credentialJSON, relyingPartyIdentifier: relyingParty)
    }
}
#endif

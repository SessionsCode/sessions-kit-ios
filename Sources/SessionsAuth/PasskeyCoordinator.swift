// Passkey sign-in for every iPhone app — both buyer apps and Business. The
// package still builds on macOS for its tests, so it compiles away there.
#if canImport(UIKit)
import AuthenticationServices
import Foundation
import UIKit

/// Runs one passkey assertion ceremony and returns the credential JSON the
/// server's `passkey/verify` step takes.
@MainActor
public final class PasskeyCoordinator: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    public override init() { super.init() }

    private var continuation: CheckedContinuation<String, Error>?
    /// The modal request in flight, so its answer isn't mistaken for the
    /// autofill one's.
    private var modalController: ASAuthorizationController?
    /// The autofill-assisted request armed on the email field, and the
    /// caller waiting on it.
    private var autoFillController: ASAuthorizationController?
    private var autoFillContinuation: CheckedContinuation<String, Error>?

    /// The server refused this passkey because it is on no account any more
    /// (deleted here or elsewhere, or a sign-up that was never finished): tell
    /// the password manager, so it stops offering it — iOS's counterpart of
    /// the web's `signalUnknownCredential` and Android's
    /// `SignalUnknownCredentialRequest`. `credentialJSON` is the assertion the
    /// sheet returned; its `id` names the passkey. Best-effort and silent.
    public static func reportUnknownPasskey(credentialJSON: String, relyingPartyIdentifier: String) {
        guard let data = credentialJSON.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = root["id"] as? String,
              let credentialID = Data(base64URLEncoded: id) else { return }
        Task {
            try? await ASCredentialUpdater().reportUnknownPublicKeyCredential(
                relyingPartyIdentifier: relyingPartyIdentifier,
                credentialID: credentialID
            )
        }
    }

    /// Whether an error from `signIn` is the person dismissing the system
    /// sheet — said nothing about — rather than a ceremony that failed.
    public static func isCancellation(_ error: Error) -> Bool {
        (error as? ASAuthorizationError)?.code == .canceled || error is CancellationError
    }

    /// Whether a registration was refused because this device already holds
    /// a passkey for the account (`excludeCredentials` named it) — the thing
    /// asked for is already true.
    public static func isAlreadyRegistered(_ error: Error) -> Bool {
        (error as? ASAuthorizationError)?.code == .matchedExcludedCredential
    }

    /// Arms passkey sign-in on the email field: while it waits, iOS offers
    /// this site's passkeys in the QuickType bar above the keyboard (the field
    /// must have `.textContentType(.username)`), the way Safari does for the
    /// web's `autocomplete="username webauthn"`. Returns the assertion when
    /// one is picked; throws a cancellation when `cancelAutoFill()` stands it
    /// down for a modal ceremony or the screen goes away.
    public func autoFillSignIn(optionsJSON: String, relyingPartyIdentifier: String) async throws -> String {
        cancelAutoFill()
        let options = try PasskeyRequestOptions(jsonString: optionsJSON)
        let provider = ASAuthorizationPlatformPublicKeyCredentialProvider(
            relyingPartyIdentifier: options.relyingPartyId ?? relyingPartyIdentifier
        )
        // Discoverable: nothing typed yet, so any of this site's passkeys.
        let request = provider.createCredentialAssertionRequest(challenge: options.challenge)
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        autoFillController = controller
        return try await withCheckedThrowingContinuation { cont in
            self.autoFillContinuation = cont
            controller.performAutoFillAssistedRequests()
        }
    }

    /// Stands the autofill request down — before a modal ceremony (only one
    /// can run), or when the email step leaves.
    public func cancelAutoFill() {
        guard let controller = autoFillController else { return }
        autoFillController = nil
        controller.cancel()
        autoFillContinuation?.resume(throwing: CancellationError())
        autoFillContinuation = nil
    }

    /// Runs a registration ceremony for the server's creation options and
    /// returns the `RegistrationResponseJSON` its finish step takes — the
    /// sign-up passkey before the code, and the offer after a code sign-in.
    public func register(optionsJSON: String, relyingPartyIdentifier: String) async throws -> String {
        cancelAutoFill()
        let options = try PasskeyCreationOptions(jsonString: optionsJSON)
        let provider = ASAuthorizationPlatformPublicKeyCredentialProvider(
            relyingPartyIdentifier: options.relyingPartyId ?? relyingPartyIdentifier
        )
        let request = provider.createCredentialRegistrationRequest(
            challenge: options.challenge,
            name: options.userName,
            userID: options.userId
        )
        request.excludedCredentials = options.excludeCredentials.map {
            ASAuthorizationPlatformPublicKeyCredentialDescriptor(credentialID: $0)
        }
        request.userVerificationPreference = .required
        return try await performModal(request)
    }

    public func signIn(optionsJSON: String, relyingPartyIdentifier: String) async throws -> String {
        #if DEBUG
        // `-SessionsDebugPasskeyFailure YES` fails the ceremony so the failure
        // callout and its motion can be seen on a simulator, where the system
        // sheet only ever offers another device.
        if UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["SessionsDebugPasskeyFailure"] != nil {
            try await Task.sleep(for: .milliseconds(600))
            throw PasskeyError.unexpectedCredentialType
        }
        #endif
        let options = try PasskeyRequestOptions(jsonString: optionsJSON)
        // The relying party the server named (its root domain, where the web
        // makes passkeys too) wins over the app's own webcredentials host: the
        // server verifies the assertion against it, and iOS then reports
        // `https://<relying party>` as the origin, which the server accepts.
        let provider = ASAuthorizationPlatformPublicKeyCredentialProvider(
            relyingPartyIdentifier: options.relyingPartyId ?? relyingPartyIdentifier
        )
        let request = provider.createCredentialAssertionRequest(challenge: options.challenge)
        request.allowedCredentials = options.allowCredentials.map {
            ASAuthorizationPlatformPublicKeyCredentialDescriptor(credentialID: $0)
        }
        // The explicit button and the field's autofill can't both be waiting.
        cancelAutoFill()
        return try await performModal(request)
    }

    private func performModal(_ request: ASAuthorizationRequest) async throws -> String {
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        modalController = controller
        return try await withCheckedThrowingContinuation { cont in
            self.continuation = cont
            controller.performRequests()
        }
    }

    /// Hands a result to whichever caller the controller belongs to.
    /// A controller already stood down (`cancelAutoFill`) still reports its
    /// cancellation, possibly after a modal one has started — so the answer
    /// goes only to the caller that controller belongs to, never by elimination.
    private func resolve(_ controller: ASAuthorizationController, with result: Result<String, Error>) {
        if controller === autoFillController {
            autoFillController = nil
            autoFillContinuation?.resume(with: result)
            autoFillContinuation = nil
        } else if controller === modalController {
            modalController = nil
            continuation?.resume(with: result)
            continuation = nil
        }
    }

    public func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        if let registration = authorization.credential as? ASAuthorizationPlatformPublicKeyCredentialRegistration {
            resolve(controller, with: Result { try Self.registrationJSON(registration) })
            return
        }
        guard let credential = authorization.credential as? ASAuthorizationPlatformPublicKeyCredentialAssertion else {
            resolve(controller, with: .failure(PasskeyError.unexpectedCredentialType))
            return
        }
        let payload: [String: Any] = [
            "id": credential.credentialID.base64URLEncodedString(),
            "rawId": credential.credentialID.base64URLEncodedString(),
            "type": "public-key",
            "response": [
                "clientDataJSON": credential.rawClientDataJSON.base64URLEncodedString(),
                "authenticatorData": credential.rawAuthenticatorData.base64URLEncodedString(),
                "signature": credential.signature.base64URLEncodedString(),
                "userHandle": credential.userID.base64URLEncodedString(),
            ],
        ]
        resolve(controller, with: Result {
            String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
        })
    }

    public func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        resolve(controller, with: .failure(error))
    }

    private static func registrationJSON(_ credential: ASAuthorizationPlatformPublicKeyCredentialRegistration) throws -> String {
        guard let attestation = credential.rawAttestationObject else {
            throw PasskeyError.unexpectedCredentialType
        }
        let id = credential.credentialID.base64URLEncodedString()
        let payload: [String: Any] = [
            "id": id,
            "rawId": id,
            "type": "public-key",
            "authenticatorAttachment": "platform",
            "response": [
                "clientDataJSON": credential.rawClientDataJSON.base64URLEncodedString(),
                "attestationObject": attestation.base64URLEncodedString(),
                // iOS doesn't report transports; an iCloud Keychain passkey
                // is on this device and reachable from others by QR.
                "transports": ["internal", "hybrid"],
            ],
            "clientExtensionResults": [String: Any](),
        ]
        return String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
    }

    public func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) { return window }
        // No key window yet: anchor a fresh one to the first scene, as
        // `PasskeyRegistrar` does. A sign-in is on screen, so there is one.
        guard let scene = scenes.first else { preconditionFailure("No window scene for the passkey sheet") }
        return ASPresentationAnchor(windowScene: scene)
    }
}

public enum PasskeyError: Error {
    case invalidOptionsJSON
    case unexpectedCredentialType
}

private struct PasskeyRequestOptions {
    let challenge: Data
    /// `rpId` from the server's options.
    let relyingPartyId: String?
    let allowCredentials: [Data]

    init(jsonString: String) throws {
        guard let data = jsonString.data(using: .utf8),
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let challengeString = root["challenge"] as? String,
              let challenge = Data(base64URLEncoded: challengeString) else {
            throw PasskeyError.invalidOptionsJSON
        }
        self.challenge = challenge
        self.relyingPartyId = (root["rpId"] as? String).flatMap { $0.isEmpty ? nil : $0 }

        let allowList = root["allowCredentials"] as? [[String: Any]] ?? []
        self.allowCredentials = allowList.compactMap { entry in
            guard let idString = entry["id"] as? String else { return nil }
            return Data(base64URLEncoded: idString)
        }
    }
}

/// The parts of `PublicKeyCredentialCreationOptionsJSON` the platform's
/// registration request takes.
private struct PasskeyCreationOptions {
    let challenge: Data
    let relyingPartyId: String?
    let userId: Data
    let userName: String
    let excludeCredentials: [Data]

    init(jsonString: String) throws {
        guard let root = try JSONSerialization.jsonObject(with: Data(jsonString.utf8)) as? [String: Any],
              let challenge = (root["challenge"] as? String).flatMap(Data.init(base64URLEncoded:)),
              let user = root["user"] as? [String: Any],
              let userId = (user["id"] as? String).flatMap(Data.init(base64URLEncoded:)) else {
            throw PasskeyError.invalidOptionsJSON
        }
        self.challenge = challenge
        self.relyingPartyId = ((root["rp"] as? [String: Any])?["id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        self.userId = userId
        self.userName = (user["name"] as? String) ?? (user["displayName"] as? String) ?? ""
        self.excludeCredentials = ((root["excludeCredentials"] as? [[String: Any]]) ?? []).compactMap {
            ($0["id"] as? String).flatMap(Data.init(base64URLEncoded:))
        }
    }
}

private extension Data {
    init?(base64URLEncoded string: String) {
        var s = string.replacingOccurrences(of: "-", with: "+")
                       .replacingOccurrences(of: "_", with: "/")
        let padding = 4 - (s.count % 4)
        if padding < 4 { s.append(String(repeating: "=", count: padding)) }
        self.init(base64Encoded: s)
    }

    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
#endif

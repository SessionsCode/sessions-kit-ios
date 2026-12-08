import AuthenticationServices
import Foundation
import SessionsGraphQL
import SessionsModels
#if canImport(UIKit)
import UIKit
#endif

/// Creates a passkey on the signed-in account: `startPasskeyCreate` for the
/// WebAuthn options, the platform's registration sheet, then
/// `finishPasskeyCreate` with the attestation — the web's
/// `PasskeyCreationModel`, with `ASAuthorization` in place of
/// `navigator.credentials.create`.
///
/// The server keeps the challenge in a short-lived cookie it sets on the start
/// response and reads back on finish. The apps' client is cookieless by design
/// (see `GraphQLClient.cookielessSession`), so the two calls go through
/// `GraphQLClient.passkeyCeremonyClient()` — the app's own endpoint, preview
/// routing and session renewal, with an ephemeral session that holds that one
/// cookie for the length of the ceremony and is then thrown away.
///
/// The relying party is the one the server names in the options (its root
/// domain, `sessions.website`), so the passkey is the same one the web signs in
/// with. iOS then writes `https://<relying party>` as the ceremony's origin,
/// which the server accepts (`server/passkeys/origins.ts`).
@MainActor
final class PasskeyRegistrar: NSObject {
    enum Failure: Error {
        case cancelled
        case alreadyRegistered
        case invalidOptions
        case server(String)
    }

    /// A credential the platform created, waiting on its name before it is
    /// registered.
    struct Ceremony {
        let credentialJSON: String
        let client: GraphQLClient

        func finish(name: String) async throws -> PasskeyData {
            let result = try await client.run(
                FinishPasskeyCreateMutation(variables: .init(credential: credentialJSON, name: name))
            )
            if let message = result.finishPasskeyCreate.errors.first?.message {
                throw Failure.server(message)
            }
            guard let passkey = result.finishPasskeyCreate.passkey else {
                throw Failure.server(L10n.string("passkeys.createFailed", table: .account))
            }
            return passkey
        }
    }

    private let host: AccountHost
    private var continuation: CheckedContinuation<ASAuthorization, Error>?

    init(host: AccountHost) {
        self.host = host
    }

    func begin() async throws -> Ceremony {
        let client = host.client.passkeyCeremonyClient()

        let start = try await client.run(StartPasskeyCreateMutation())
        if let message = start.startPasskeyCreate.errors.first?.message {
            throw Failure.server(message)
        }
        guard let optionsJSON = start.startPasskeyCreate.options else { throw Failure.invalidOptions }
        let options = try CreationOptions(json: optionsJSON)

        let provider = ASAuthorizationPlatformPublicKeyCredentialProvider(
            relyingPartyIdentifier: options.relyingPartyId ?? self.host.relyingPartyIdentifier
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

        let authorization: ASAuthorization
        do {
            authorization = try await perform(request)
        } catch let error as ASAuthorizationError {
            switch error.code {
            case .canceled: throw Failure.cancelled
            case .matchedExcludedCredential: throw Failure.alreadyRegistered
            default: throw error
            }
        }
        guard let credential = authorization.credential
            as? ASAuthorizationPlatformPublicKeyCredentialRegistration,
            let attestation = credential.rawAttestationObject else {
            throw Failure.invalidOptions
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
                "transports": ["internal", "hybrid"],
            ],
            "clientExtensionResults": [String: Any](),
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        return Ceremony(credentialJSON: String(decoding: data, as: UTF8.self), client: client)
    }

    private func perform(_ request: ASAuthorizationRequest) async throws -> ASAuthorization {
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        #if canImport(UIKit)
        controller.presentationContextProvider = self
        #endif
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            controller.performRequests()
        }
    }
}

extension PasskeyRegistrar: ASAuthorizationControllerDelegate {
    nonisolated func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        MainActor.assumeIsolated {
            continuation?.resume(returning: authorization)
            continuation = nil
        }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        MainActor.assumeIsolated {
            continuation?.resume(throwing: error)
            continuation = nil
        }
    }
}

#if canImport(UIKit)
extension PasskeyRegistrar: ASAuthorizationControllerPresentationContextProviding {
    nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            if let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) { return window }
            // No key window yet: anchor a fresh one to the first scene. The
            // settings page that started the ceremony is on screen, so there
            // always is one.
            guard let scene = scenes.first else { preconditionFailure("No window scene for the passkey sheet") }
            return ASPresentationAnchor(windowScene: scene)
        }
    }
}
#endif

/// The parts of `PublicKeyCredentialCreationOptionsJSON` the platform request
/// takes.
private struct CreationOptions {
    let challenge: Data
    let relyingPartyId: String?
    let userId: Data
    let userName: String
    let excludeCredentials: [Data]

    init(json: String) throws {
        guard let root = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let challenge = (root["challenge"] as? String).flatMap(Data.init(base64URLEncoded:)),
              let user = root["user"] as? [String: Any],
              let userId = (user["id"] as? String).flatMap(Data.init(base64URLEncoded:)) else {
            throw PasskeyRegistrar.Failure.invalidOptions
        }
        self.challenge = challenge
        self.relyingPartyId = (root["rp"] as? [String: Any])?["id"] as? String
        self.userId = userId
        self.userName = (user["name"] as? String) ?? (user["displayName"] as? String) ?? ""
        self.excludeCredentials = ((root["excludeCredentials"] as? [[String: Any]]) ?? []).compactMap {
            ($0["id"] as? String).flatMap(Data.init(base64URLEncoded:))
        }
    }
}

private extension Data {
    init?(base64URLEncoded string: String) {
        var base64 = string.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let padding = (4 - base64.count % 4) % 4
        base64.append(String(repeating: "=", count: padding))
        self.init(base64Encoded: base64)
    }

    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

import Foundation
import SessionsGraphQL
import SessionsModels

public actor AuthClient {
    private let graphQL: GraphQLClient
    private let tokens: any SessionStore
    private let renewal: SessionRenewal?
    /// The client the passkey sign-in in progress runs through, from its start
    /// call to its finish: the server's challenge cookie lives only in it (see
    /// `GraphQLClient.passkeyCeremonyClient()`). One at a time: a second
    /// start replaces the first, whose finish then fails closed.
    private var passkeyCeremony: GraphQLClient?

    /// - Parameter renewal: the app's shared `SessionRenewal`, which
    ///   `signOut()` ends the session through. Without one, sign-out only
    ///   forgets the token on this device.
    public init(graphQL: GraphQLClient, tokens: any SessionStore, renewal: SessionRenewal? = nil) {
        self.graphQL = graphQL
        self.tokens = tokens
        self.renewal = renewal
    }

    public func requestMagicCode(email: String) async throws -> [OperationError] {
        let result = try await graphQL.run(RequestAuthCode(variables: .init(email: email)))
        return result.signIn.errors
    }

    public func redeemMagicCode(email: String, code: String) async throws -> AuthSession {
        try await redeemCode(email: email, code: code, passkey: nil).session
    }

    /// Asks for a code to create an account at `email`. The server answers the
    /// same whether or not the address already has one (it then sends a
    /// sign-in code), so the app can't — and needn't — tell the difference.
    public func createAccount(email: String, name: String) async throws -> [OperationError] {
        let result = try await graphQL.run(
            CreateAccountForCode(variables: .init(email: email, name: name.isEmpty ? nil : name))
        )
        return result.createAccount.errors
    }

    /// Redeems a code. `passkey` is the token `finishSignUpPasskey` returned:
    /// the passkey made on the sign-up step, which the code attaches to the
    /// account. `hasPasskey` says whether the account now has one, so an app
    /// can offer to add one to an account that signed in with a code.
    public func redeemCode(email: String, code: String, passkey: String?) async throws -> CodeSignIn {
        let result = try await graphQL.run(
            RedeemAuthCode(variables: .init(email: email, code: code, passkey: passkey))
        )
        let payload = result.redeemAuthCode
        if !payload.errors.isEmpty {
            throw AuthError.operation(payload.errors)
        }
        guard let token = payload.token, let userId = payload.user?.id else {
            throw GraphQLClientError.missingData
        }
        let session = AuthSession(token: token, userId: userId, businessId: nil)
        try await tokens.save(session)
        return CodeSignIn(session: session, hasPasskey: payload.hasPasskey)
    }

    /// Begins the passkey asked for on the sign-up step, before the code:
    /// registration options for `email`, and the ceremony token
    /// `finishSignUpPasskey` checks the response against. No account and no
    /// cookie — the challenge travels in the token.
    public func startSignUpPasskey(email: String, name: String) async throws -> SignUpPasskeyCeremony {
        let result = try await graphQL.run(
            StartSignUpPasskey(variables: .init(email: email, name: name.isEmpty ? nil : name))
        )
        let payload = result.startSignUpPasskey
        if !payload.errors.isEmpty {
            throw AuthError.operation(payload.errors)
        }
        guard let options = payload.options, let token = payload.token else {
            throw GraphQLClientError.missingData
        }
        return SignUpPasskeyCeremony(optionsJSON: options, token: token)
    }

    /// Verifies the sign-up passkey and returns it sealed, for
    /// `redeemCode(passkey:)`. Attached to nothing until then.
    public func finishSignUpPasskey(token: String, credential: String) async throws -> String {
        let result = try await graphQL.run(
            FinishSignUpPasskey(variables: .init(token: token, credential: credential))
        )
        let payload = result.finishSignUpPasskey
        if !payload.errors.isEmpty {
            throw AuthError.operation(payload.errors)
        }
        guard let sealed = payload.token else { throw GraphQLClientError.missingData }
        return sealed
    }

    /// Begins a passkey on the signed-in account (the offer after a code
    /// sign-in): registration options, on a ceremony client that holds the
    /// server's challenge cookie until `finishPasskeyCreate`.
    public func startPasskeyCreate() async throws -> String {
        let ceremony = graphQL.passkeyCeremonyClient()
        passkeyCeremony = ceremony
        let result = try await ceremony.run(StartPasskeyCreateForOffer())
        if !result.startPasskeyCreate.errors.isEmpty {
            throw AuthError.operation(result.startPasskeyCreate.errors)
        }
        guard let options = result.startPasskeyCreate.options else {
            throw GraphQLClientError.missingData
        }
        return options
    }

    /// Registers the passkey `startPasskeyCreate` began, on the same client.
    public func finishPasskeyCreate(credential: String) async throws {
        let ceremony = passkeyCeremony ?? graphQL.passkeyCeremonyClient()
        passkeyCeremony = nil
        let result = try await ceremony.run(
            FinishPasskeyCreateForOffer(variables: .init(credential: credential))
        )
        if !result.finishPasskeyCreate.errors.isEmpty {
            throw AuthError.operation(result.finishPasskeyCreate.errors)
        }
    }

    /// Starts a passkey sign-in; returns the server's WebAuthn request options
    /// JSON. Its `rpId` is the relying party to ask the platform for.
    public func startPasskeySignIn(email: String?) async throws -> String {
        let ceremony = graphQL.passkeyCeremonyClient()
        passkeyCeremony = ceremony
        let result = try await ceremony.run(
            StartPasskeySignIn(variables: .init(email: email))
        )
        if !result.startPasskeySignIn.errors.isEmpty {
            throw AuthError.operation(result.startPasskeySignIn.errors)
        }
        guard let options = result.startPasskeySignIn.options else {
            throw GraphQLClientError.missingData
        }
        return options
    }

    /// Finishes the passkey sign-in `startPasskeySignIn` began, on the same
    /// client, so the server reads back the challenge it issued.
    public func finishPasskeySignIn(credential: String) async throws -> AuthSession {
        let ceremony = passkeyCeremony ?? graphQL.passkeyCeremonyClient()
        passkeyCeremony = nil
        let result = try await ceremony.run(
            FinishPasskeySignIn(variables: .init(credential: credential))
        )
        let payload = result.finishPasskeySignIn
        if !payload.errors.isEmpty {
            throw AuthError.operation(payload.errors)
        }
        guard let token = payload.token, let userId = payload.user?.id else {
            throw GraphQLClientError.missingData
        }
        let session = AuthSession(token: token, userId: userId, businessId: nil)
        try await tokens.save(session)
        return session
    }

    /// Ends the session on the server and forgets it here (see
    /// `SessionRenewal.signOut()`).
    public func signOut() async throws {
        // Nothing kept for this account outlives it, whatever the server says.
        defer { GraphQLResponseCache.shared.removeAll() }
        if let renewal {
            try await renewal.signOut()
        } else {
            try await tokens.clear()
        }
    }

    /// Ends on the server any sign-out that was made offline (see
    /// `SessionRenewal.settleOwedSignOuts()`). Call it at launch.
    public func settleOwedSignOuts() async {
        await renewal?.settleOwedSignOuts()
    }
}

public struct OperationError: Decodable, Hashable, Sendable {
    public let field: [String]?
    public let message: String
}

extension OperationError {
    private enum CodingKeys: String, CodingKey { case field, message }

    /// `field` is the schema's `JSONPath` string, read as its segments.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            field: try container.decodeJSONPathIfPresent(forKey: .field),
            message: try container.decode(String.self, forKey: .message))
    }
}

public enum AuthError: Error, Sendable {
    case operation([OperationError])
}

/// A code redeemed: the session, and whether the account has a passkey.
public struct CodeSignIn: Sendable {
    public let session: AuthSession
    /// `false` when the account signed in with a code because it has no
    /// passkey; nil when the server didn't say.
    public let hasPasskey: Bool?
}

/// A sign-up passkey ceremony in progress: the options for the platform
/// sheet, and the token that carries its challenge.
public struct SignUpPasskeyCeremony: Sendable {
    public let optionsJSON: String
    public let token: String
}

extension AuthError {
    /// `finishPasskeySignIn` refused a passkey that is on no account any more
    /// (deleted, or its account was).
    public var isUnknownPasskey: Bool {
        guard case .operation(let errors) = self else { return false }
        return errors.contains { $0.field == ["credential", "id"] }
    }
}

// MARK: - Operations

struct RequestAuthCode: GraphQLOperation {
    static let operationName = "RequestAuthCode"
    static let document = """
    mutation RequestAuthCode($email: String!) {
      signIn(email: $email) {
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let email: String
    }

    struct Data: Decodable, Sendable {
        struct SignIn: Decodable, Sendable {
            let errors: [OperationError]
        }
        let signIn: SignIn
    }

    let variables: Variables
}

struct RedeemAuthCode: GraphQLOperation {
    static let operationName = "RedeemAuthCode"
    static let document = """
    mutation RedeemAuthCode($email: String!, $code: String!, $passkey: String) {
      redeemAuthCode(email: $email, code: $code, passkey: $passkey) {
        token
        hasPasskey
        user { id }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let email: String
        let code: String
        let passkey: String?
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct User: Decodable, Sendable { let id: ID }
            let token: String?
            let hasPasskey: Bool?
            let user: User?
            let errors: [OperationError]
        }
        let redeemAuthCode: Payload
    }

    let variables: Variables
}

struct CreateAccountForCode: GraphQLOperation {
    static let operationName = "NativeCreateAccount"
    static let document = """
    mutation NativeCreateAccount($email: String!, $name: String) {
      createAccount(email: $email, name: $name) {
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let email: String
        let name: String?
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let errors: [OperationError]
        }
        let createAccount: Payload
    }

    let variables: Variables
}

struct StartSignUpPasskey: GraphQLOperation {
    static let operationName = "NativeStartSignUpPasskey"
    static let document = """
    mutation NativeStartSignUpPasskey($email: String!, $name: String) {
      startSignUpPasskey(email: $email, name: $name) {
        options
        token
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let email: String
        let name: String?
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let options: String?
            let token: String?
            let errors: [OperationError]
        }
        let startSignUpPasskey: Payload
    }

    let variables: Variables
}

struct FinishSignUpPasskey: GraphQLOperation {
    static let operationName = "NativeFinishSignUpPasskey"
    static let document = """
    mutation NativeFinishSignUpPasskey($token: String!, $credential: String!) {
      finishSignUpPasskey(token: $token, credential: $credential) {
        token
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let token: String
        let credential: String
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let token: String?
            let errors: [OperationError]
        }
        let finishSignUpPasskey: Payload
    }

    let variables: Variables
}

struct StartPasskeyCreateForOffer: GraphQLOperation {
    static let operationName = "NativeStartPasskeyOffer"
    static let document = """
    mutation NativeStartPasskeyOffer {
      startPasskeyCreate {
        options
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {}

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let options: String?
            let errors: [OperationError]
        }
        let startPasskeyCreate: Payload
    }

    let variables = Variables()
}

struct FinishPasskeyCreateForOffer: GraphQLOperation {
    static let operationName = "NativeFinishPasskeyOffer"
    static let document = """
    mutation NativeFinishPasskeyOffer($credential: String!) {
      finishPasskeyCreate(credential: $credential) {
        passkey { id }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let credential: String
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let errors: [OperationError]
        }
        let finishPasskeyCreate: Payload
    }

    let variables: Variables
}

struct StartPasskeySignIn: GraphQLOperation {
    static let operationName = "StartPasskeySignIn"
    static let document = """
    mutation StartPasskeySignIn($email: String) {
      startPasskeySignIn(email: $email) {
        options
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let email: String?
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let options: String?
            let errors: [OperationError]
        }
        let startPasskeySignIn: Payload
    }

    let variables: Variables
}

struct FinishPasskeySignIn: GraphQLOperation {
    static let operationName = "FinishPasskeySignIn"
    static let document = """
    mutation FinishPasskeySignIn($credential: String!) {
      finishPasskeySignIn(credential: $credential) {
        token
        user { id }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let credential: String
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct User: Decodable, Sendable { let id: ID }
            let token: String?
            let user: User?
            let errors: [OperationError]
        }
        let finishPasskeySignIn: Payload
    }

    let variables: Variables
}

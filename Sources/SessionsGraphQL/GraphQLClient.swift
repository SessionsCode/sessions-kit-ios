import Foundation

/// GraphQL over HTTP to one endpoint, with an optional bearer token fetched
/// fresh for every request.
///
/// A session token is only accepted for 15 minutes. When the server answers
/// 401 to a request that carried one, `tokenRefresher` exchanges it for a
/// fresh token (see `SessionRenewal`) and the request is sent once more with
/// that. A 401 is returned before anything runs, so resending a mutation can't
/// apply it twice. A refresher that returns `nil` means the session is over,
/// and the request fails `.unauthorized`.
public actor GraphQLClient {
    public typealias TokenProvider = @Sendable () async -> String?
    /// Renews `rejected`; `nil` when the session can't be renewed.
    public typealias TokenRefresher = @Sendable (_ rejected: String) async throws -> String?
    /// Who a request is answered for, as ``GraphQLResponseCache`` files it:
    /// the signed-in user's id, or ``GraphQLResponseCache/signedOutScope``.
    /// `nil` keeps nothing — a client that isn't the app's own session.
    public typealias CacheScopeProvider = @Sendable () async -> String?

    /// Which `Authorization` a request carries.
    public enum Credential: Sendable, Equatable {
        /// The provider's token, renewed through `tokenRefresher` on a 401.
        case session
        /// No `Authorization` header — how the renewal itself is sent, since
        /// the server refuses an expired Bearer before it reaches any resolver.
        case none
        /// This exact token, and no renewal on a 401.
        case token(String)
    }

    private let endpoint: URL
    /// Extra headers on every request, e.g. a kiosk's app version.
    private let headers: [String: String]
    private let tokenProvider: TokenProvider
    private let tokenRefresher: TokenRefresher?
    private let session: URLSession
    /// Whether this client made `session` for itself, and so ends it when it
    /// goes (a ceremony client's); a session handed in is the caller's.
    private let ownsSession: Bool
    private let cacheScope: CacheScopeProvider
    private let cache: GraphQLResponseCache?

    /// A session that neither sends nor stores cookies.
    ///
    /// Native apps authenticate with a bearer token. The server also sets an
    /// `auth` cookie when it mints a session, and `URLSession.shared` would
    /// replay it: a retried `redeemAuthCode` then reads as "already signed in",
    /// the server reuses that cookie session and answers `token: null`, and the
    /// app can never sign in again until it is reinstalled.
    public static let cookielessSession = URLSession(configuration: cookielessConfiguration())

    public static func cookielessConfiguration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.default
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpCookieStorage = nil
        return configuration
    }

    public init(
        endpoint: URL,
        headers: [String: String] = [:],
        tokenProvider: @escaping TokenProvider = { nil },
        tokenRefresher: TokenRefresher? = nil,
        session: URLSession = GraphQLClient.cookielessSession,
        cacheScope: @escaping CacheScopeProvider = { nil },
        cache: GraphQLResponseCache? = .shared
    ) {
        self.endpoint = endpoint
        self.headers = headers
        self.tokenProvider = tokenProvider
        self.tokenRefresher = tokenRefresher
        self.session = session
        self.ownsSession = false
        self.cacheScope = cacheScope
        self.cache = cache
    }

    private init(
        endpoint: URL,
        headers: [String: String],
        tokenProvider: @escaping TokenProvider,
        tokenRefresher: TokenRefresher?,
        ownedSession: URLSession
    ) {
        self.endpoint = endpoint
        self.headers = headers
        self.tokenProvider = tokenProvider
        self.tokenRefresher = tokenRefresher
        self.session = ownedSession
        self.ownsSession = true
        // A ceremony's answers are never worth keeping.
        self.cacheScope = { nil }
        self.cache = nil
    }

    deinit {
        // A URLSession lives until it is invalidated; one made for a single
        // ceremony would otherwise outlast it, cookies and all.
        if ownsSession { session.finishTasksAndInvalidate() }
    }

    /// A client to the same endpoint (a preview build's `?debug=` routing
    /// included), with the same token and renewal, for one passkey ceremony.
    ///
    /// The server keeps a ceremony's challenge in a short-lived `pkc` cookie it
    /// sets on the start call and reads back on finish, which the cookieless
    /// session drops. This one keeps cookies in ephemeral storage of its own,
    /// so they last only as long as the client: make a fresh one per ceremony
    /// and let it go after the finish call (which may also set an `auth`
    /// cookie that must never reach the app's shared client). The Kotlin
    /// counterpart is `GraphQlClient.passkeyCeremonyClient()`.
    public nonisolated func passkeyCeremonyClient() -> GraphQLClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .always
        configuration.httpShouldSetCookies = true
        return GraphQLClient(
            endpoint: endpoint,
            headers: headers,
            tokenProvider: tokenProvider,
            tokenRefresher: tokenRefresher,
            ownedSession: URLSession(configuration: configuration)
        )
    }

    /// The kept answer to `operation` for the current viewer, if one is fresh
    /// enough (``CachedGraphQLOperation/cacheMaxAge``) — synchronous, so a
    /// model can open on it before its first frame. `run` keeps the answer
    /// whenever it succeeds.
    public nonisolated func cached<Op: CachedGraphQLOperation>(_ operation: Op) -> Op.Data? {
        cache?.value(operation, endpoint: endpoint)
    }

    /// Resolves who is signed in for the cache, so ``cached(_:)`` can answer.
    /// Call once at launch, after the session is restored and before the
    /// first screen reads the cache; a sign-in or a switch of account is
    /// picked up by the next `run`.
    public func primeCacheScope() async {
        guard let cache, let scope = await cacheScope() else { return }
        cache.setScope(scope)
    }

    private func cacheKey<Op: GraphQLOperation>(for operation: Op, credential: Credential) async -> (key: String, scope: String)? {
        guard operation is any CachedGraphQLOperation, credential == .session,
              let cache, let scope = await cacheScope() else { return nil }
        cache.setScope(scope)
        return GraphQLResponseCache.key(
            endpoint: endpoint, scope: scope, operationName: Op.operationName, variables: operation.variables)
            .map { ($0, scope) }
    }

    public func run<Op: GraphQLOperation>(
        _ operation: Op,
        credential: Credential = .session
    ) async throws -> Op.Data {
        try await execute(operation, credential: credential, allowingPartialData: false)
    }

    /// `run`, except that a response carrying both `data` and `errors` hands
    /// back the data rather than throwing: the web's reading of a 200 whose
    /// root field resolved while a nested path failed. Model the fields that
    /// can null out as optionals; a response with no `data` (or a root the
    /// `Data` type can't decode) still throws, `errors` included.
    public func runAllowingPartialData<Op: GraphQLOperation>(
        _ operation: Op,
        credential: Credential = .session
    ) async throws -> Op.Data {
        try await execute(operation, credential: credential, allowingPartialData: true)
    }

    private func execute<Op: GraphQLOperation>(
        _ operation: Op,
        credential: Credential,
        allowingPartialData: Bool
    ) async throws -> Op.Data {
        let token: String? = switch credential {
        case .session: await tokenProvider()
        case .none: nil
        case .token(let value): value
        }
        // Only the app's own session's answers are kept, filed under the
        // viewer they were asked for.
        let cacheKey = await cacheKey(for: operation, credential: credential)

        var (data, http) = try await send(operation, token: token)
        if http.statusCode == 401, credential == .session, let token, let tokenRefresher {
            guard let renewed = try await tokenRefresher(token) else {
                throw GraphQLClientError.unauthorized
            }
            (data, http) = try await send(operation, token: renewed)
        }

        if http.statusCode == 401 {
            throw GraphQLClientError.unauthorized
        }

        guard (200..<300).contains(http.statusCode) else {
            throw GraphQLClientError.httpStatus(http.statusCode, data)
        }

        let decoded: GraphQLResponse<Op.Data>
        do {
            decoded = try JSONDecoder().decode(GraphQLResponse<Op.Data>.self, from: data)
        } catch {
            // A failed root nulls `data` out (or leaves a required field
            // null): report the server's errors rather than the decode.
            if allowingPartialData,
               let errors = (try? JSONDecoder().decode(GraphQLErrorsOnly.self, from: data))?.errors,
               !errors.isEmpty {
                throw GraphQLClientError.graphQLErrors(errors)
            }
            throw GraphQLClientError.decoding(String(describing: error))
        }

        if let errors = decoded.errors, !errors.isEmpty, !(allowingPartialData && decoded.data != nil) {
            throw GraphQLClientError.graphQLErrors(errors)
        }

        guard let payload = decoded.data else {
            throw GraphQLClientError.missingData
        }

        // A whole answer only: a partial one would open the screen on holes.
        if let cacheKey, decoded.errors?.isEmpty ?? true {
            cache?.store(data, forKey: cacheKey.key, scope: cacheKey.scope)
        }

        return payload
    }

    /// An image minted by `POST /api/upload`, for a mutation to point at.
    /// `url` comes back host-relative (`/assets/images/…`); resolve it
    /// against the site's origin before drawing it.
    public struct UploadedImage: Decodable, Sendable, Hashable {
        public let id: String
        public let url: String?
        public let thumbhash: String?
    }

    /// `POST /api/upload` beside this client's GraphQL endpoint (a preview
    /// build's `?debug=` routing included) — the multipart upload the web's
    /// image wells send — with the session's bearer token, renewed once on a
    /// 401 like ``run(_:credential:)``. Nothing is attached: the upload only
    /// mints an image a mutation can then reference. The server takes JPEG,
    /// PNG or WebP up to 5 MB.
    public func uploadImage(_ data: Data, contentType: String) async throws -> UploadedImage {
        guard var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            throw GraphQLClientError.encoding("upload URL")
        }
        components.path = (components.path as NSString).deletingLastPathComponent + "/upload"
        guard let url = components.url else { throw GraphQLClientError.encoding("upload URL") }

        let token = await tokenProvider()
        var (body, http) = try await sendUpload(data, contentType: contentType, to: url, token: token)
        if http.statusCode == 401, let token, let tokenRefresher {
            guard let renewed = try await tokenRefresher(token) else {
                throw GraphQLClientError.unauthorized
            }
            (body, http) = try await sendUpload(data, contentType: contentType, to: url, token: renewed)
        }
        if http.statusCode == 401 { throw GraphQLClientError.unauthorized }
        guard (200..<300).contains(http.statusCode) else {
            throw GraphQLClientError.httpStatus(http.statusCode, body)
        }
        do {
            return try JSONDecoder().decode(UploadedImage.self, from: body)
        } catch {
            throw GraphQLClientError.decoding(String(describing: error))
        }
    }

    /// A link the server handed out, read against this client's origin: a
    /// host-relative path (`Purchase.receipt.url`, `/assets/receipts/order/…`)
    /// comes back absolute, ready for ``download(_:)``.
    public nonisolated func absoluteLink(_ link: String) -> URL? {
        URL(string: link, relativeTo: endpoint)?.absoluteURL
    }

    /// `GET url` with the session's bearer token, renewed once on a 401 like
    /// ``uploadImage(_:contentType:)`` — a file the server hands only to a
    /// signed-in caller, such as a report CSV. The token only goes to this
    /// client's own origin: a `url` on any other scheme, host or port throws
    /// `.encoding` without sending anything. A preview build's `?debug=`
    /// routing rides along when the URL lacks it, as on Android, so the file
    /// comes from the same build as the GraphQL that linked it. Returns the
    /// bytes and the `filename` from `Content-Disposition`, when the server
    /// names one.
    public func download(_ link: URL) async throws -> (data: Data, filename: String?) {
        guard Self.sameOrigin(link, endpoint) else {
            throw GraphQLClientError.encoding("download URL is not on the API's origin")
        }
        let url = Self.carryingDebug(link, from: endpoint)
        let token = await tokenProvider()
        var (body, http) = try await sendDownload(url, token: token)
        if http.statusCode == 401, let token, let tokenRefresher {
            guard let renewed = try await tokenRefresher(token) else {
                throw GraphQLClientError.unauthorized
            }
            (body, http) = try await sendDownload(url, token: renewed)
        }
        if http.statusCode == 401 { throw GraphQLClientError.unauthorized }
        guard (200..<300).contains(http.statusCode) else {
            throw GraphQLClientError.httpStatus(http.statusCode, body)
        }
        let disposition = http.value(forHTTPHeaderField: "Content-Disposition")
        return (body, disposition.flatMap(Self.attachmentFilename))
    }

    /// `url` with the endpoint's `debug` query item added when `url` has none.
    static func carryingDebug(_ url: URL, from endpoint: URL) -> URL {
        guard
            let debug = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "debug" }),
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            components.queryItems?.contains(where: { $0.name == "debug" }) != true
        else { return url }
        components.queryItems = (components.queryItems ?? []) + [debug]
        return components.url ?? url
    }

    /// Scheme, host and port all match (a missing port reads as the scheme's default).
    static func sameOrigin(_ a: URL, _ b: URL) -> Bool {
        func port(_ url: URL) -> Int? {
            url.port ?? (url.scheme?.lowercased() == "https" ? 443 : url.scheme?.lowercased() == "http" ? 80 : nil)
        }
        return a.scheme?.lowercased() == b.scheme?.lowercased()
            && a.host?.lowercased() == b.host?.lowercased()
            && port(a) == port(b)
    }

    /// `report.csv` from `attachment; filename="report.csv"`, reduced to its
    /// last path component (after `/` or `\`) so it can't name a directory —
    /// the one sanitiser a download's name goes through, the same rule as
    /// Kotlin's `GraphQlClient.contentDispositionFilename`. Callers use it as is.
    static func attachmentFilename(_ disposition: String) -> String? {
        for part in disposition.split(separator: ";") {
            let pair = part.trimmingCharacters(in: .whitespaces)
            guard pair.lowercased().hasPrefix("filename=") else { continue }
            var value = String(pair.dropFirst("filename=".count))
            if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
                value = String(value.dropFirst().dropLast())
            }
            let start = value.lastIndex(where: { $0 == "/" || $0 == "\\" }).map { value.index(after: $0) } ?? value.startIndex
            let name = value[start...].trimmingCharacters(in: .whitespaces)
            return name.isEmpty || name == "." || name == ".." ? nil : name
        }
        return nil
    }

    private func sendDownload(_ url: URL, token: String?) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        // The server prefers a cookie naming a user over the bearer, so a
        // shared cookie store could run this as someone else: never send one.
        request.httpShouldHandleCookies = false
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let responseData: Data
        let response: URLResponse
        do {
            (responseData, response) = try await session.data(
                for: request,
                delegate: SameOriginRedirects(origin: url)
            )
        } catch let urlError as URLError {
            throw GraphQLClientError.transport(urlError)
        }
        guard let http = response as? HTTPURLResponse else {
            throw GraphQLClientError.httpStatus(0, responseData)
        }
        return (responseData, http)
    }

    private func sendUpload(
        _ data: Data,
        contentType: String,
        to url: URL,
        token: String?
    ) async throws -> (Data, HTTPURLResponse) {
        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let fileExtension = switch contentType {
        case "image/png": "png"
        case "image/webp": "webp"
        default: "jpg"
        }
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"image.\(fileExtension)\"\r\n".utf8))
        body.append(Data("Content-Type: \(contentType)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        request.httpBody = body

        let responseData: Data
        let response: URLResponse
        do {
            (responseData, response) = try await session.data(for: request)
        } catch let urlError as URLError {
            throw GraphQLClientError.transport(urlError)
        }
        guard let http = response as? HTTPURLResponse else {
            throw GraphQLClientError.httpStatus(0, responseData)
        }
        return (responseData, http)
    }

    private func send<Op: GraphQLOperation>(
        _ operation: Op,
        token: String?
    ) async throws -> (Data, HTTPURLResponse) {
        let request = try buildRequest(for: operation, token: token)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let urlError as URLError {
            throw GraphQLClientError.transport(urlError)
        }

        guard let http = response as? HTTPURLResponse else {
            throw GraphQLClientError.httpStatus(0, data)
        }
        return (data, http)
    }

    private func buildRequest<Op: GraphQLOperation>(
        for operation: Op,
        token: String?
    ) throws -> URLRequest {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }

        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let body = RequestBody(
            operationName: Op.operationName,
            query: Op.document,
            variables: operation.variables
        )

        do {
            request.httpBody = try JSONEncoder().encode(body)
        } catch {
            throw GraphQLClientError.encoding(String(describing: error))
        }

        return request
    }
}

/// Keeps a bearer-carrying download on its origin: a redirect to another
/// scheme, host or port is refused (the response is returned as is), and a
/// same-origin one is followed without cookies.
private final class SameOriginRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    let origin: URL

    init(origin: URL) { self.origin = origin }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        guard let next = request.url, GraphQLClient.sameOrigin(next, origin) else { return nil }
        var followed = request
        followed.httpShouldHandleCookies = false
        return followed
    }
}

private struct RequestBody<Variables: Encodable>: Encodable {
    let operationName: String
    let query: String
    let variables: Variables
}

struct GraphQLResponse<Data: Decodable>: Decodable {
    let data: Data?
    let errors: [GraphQLError]?
}

/// A response read for its `errors` alone, when its `data` didn't decode.
private struct GraphQLErrorsOnly: Decodable {
    let errors: [GraphQLError]?
}

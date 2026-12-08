import Foundation

// The waiting room's socket, as the apps speak it. The web's session sheet
// talks to the room through `@quilted/threads`; the apps speak the same wire
// format by hand (`@sessions-internal/internals/waiting-room`): a call is
// `[1, callId, "method", [args]]` and its answer `[2, callId, value, error]`.
// The app calls the room's `join({ticket})`; the room calls the app's
// `update(status)` as the line moves, and the app answers each call.

/// A text WebSocket, as the waiting room needs one. `URLSessionWebSocketTask`
/// in the app; a fake in tests.
public protocol WaitingRoomTransport: Sendable {
    func send(_ text: String) async throws
    func receive() async throws -> String
    func close()
}

/// Opens a transport to a waiting room's socket URL.
public typealias WaitingRoomConnect = @Sendable (URL) -> WaitingRoomTransport

public struct URLSessionWaitingRoomTransport: WaitingRoomTransport, @unchecked Sendable {
    public let task: URLSessionWebSocketTask

    public init(url: URL, session: URLSession = .shared) {
        task = session.webSocketTask(with: url)
        task.resume()
    }

    public func send(_ text: String) async throws {
        try await task.send(.string(text))
    }

    public func receive() async throws -> String {
        switch try await task.receive() {
        case .string(let text): return text
        case .data(let data): return String(decoding: data, as: UTF8.self)
        @unknown default: return ""
        }
    }

    public func close() {
        task.cancel(with: .normalClosure, reason: nil)
    }
}

enum WaitingRoomSocketOutcome: Equatable {
    case admitted
    /// Joined, then lost the socket: reconnecting keeps the place.
    case joined
    case failed
}

/// One connection's worth of waiting: join, then take the room's updates
/// until admitted or the socket goes. `show` gets every status the room sends.
@MainActor
func waitOnWaitingRoomSocket(
    _ transport: WaitingRoomTransport,
    ticket: String?,
    show: (WaitingRoomStatusData) -> Void
) async -> WaitingRoomSocketOutcome {
    defer { transport.close() }
    let joinCall = UUID().uuidString
    var joined = false
    do {
        try await transport.send(encode([1, joinCall, "join", [["ticket": (ticket as Any?) ?? NSNull()]]]))
        while !Task.isCancelled {
            guard let message = try JSONSerialization.jsonObject(with: Data(try await transport.receive().utf8)) as? [Any],
                  let kind = message.first as? Int, message.count >= 2,
                  let callId = message[1] as? String else { continue }
            var status: WaitingRoomStatusData?
            if kind == 2, callId == joinCall {
                // The answer to `join`.
                status = message.count > 2 ? WaitingRoomStatusData(message[2]) : nil
                if status == nil { return .failed }
            } else if kind == 1, message.count >= 4, message[2] as? String == "update" {
                // The room calling `update`: answer it, then show it.
                try await transport.send(encode([2, callId]))
                status = (message[3] as? [Any])?.first.flatMap(WaitingRoomStatusData.init)
            }
            guard let status else { continue }
            if status.state != "refused" { joined = true }
            show(status)
            if status.state == "admitted" { return .admitted }
        }
    } catch {}
    return joined ? .joined : .failed
}

/// A status as the room sends it.
struct WaitingRoomStatusData: Equatable {
    let state: String
    let ticket: String?
    let position: Int?
    let estimatedWaitSeconds: Int?
    let admissionToken: String?
    let admissionExpiresAt: Date?

    init?(_ value: Any) {
        guard let object = value as? [String: Any], let state = object["state"] as? String else { return nil }
        self.state = state
        ticket = object["ticket"] as? String
        position = object["position"] as? Int
        estimatedWaitSeconds = object["estimatedWaitSeconds"] as? Int
        admissionToken = object["admissionToken"] as? String
        admissionExpiresAt = (object["admissionExpiresAt"] as? String).flatMap {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter.date(from: $0) ?? ISO8601DateFormatter().date(from: $0)
        }
    }
}

private func encode(_ value: [Any]) -> String {
    (try? JSONSerialization.data(withJSONObject: value)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
}

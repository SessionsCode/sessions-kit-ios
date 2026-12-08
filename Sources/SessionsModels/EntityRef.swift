import Foundation

public struct EntityRef: Codable, Hashable, Sendable {
    public let id: ID

    public init(id: ID) {
        self.id = id
    }

    public init(id: String) {
        self.id = ID(id)
    }
}

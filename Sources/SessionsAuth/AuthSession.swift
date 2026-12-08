import Foundation
import SessionsModels

public struct AuthSession: Codable, Hashable, Sendable {
    public let token: String
    public let userId: ID
    public let businessId: ID?

    public init(token: String, userId: ID, businessId: ID? = nil) {
        self.token = token
        self.userId = userId
        self.businessId = businessId
    }
}

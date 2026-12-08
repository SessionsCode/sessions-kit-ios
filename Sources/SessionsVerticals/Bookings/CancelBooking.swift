import Foundation
import SessionsGraphQL
import SessionsModels

/// Cancels the signed-in user's own booking, returning money and credits per
/// the policy in force. Shared by both buyer apps' session pages and by Siri's
/// cancel intent (`SessionsIntents`), so there is one document for it.
///
/// Builds already on phones send this document as `CancelActivityRegistration`;
/// they keep working because the server recognises the document, not its name,
/// and the name was never on the checkout budget (`CHECKOUT_OPERATION_NAMES`).
public struct CancelBookingMutation: GraphQLOperation {
    public static let operationName = "CancelBooking"
    public static let document = """
    mutation CancelBooking($booking: ID!) {
      cancelBooking(booking: $booking) {
        booking { id status }
        errors { field message }
      }
    }
    """

    public struct Variables: Encodable, Sendable {
        public let booking: ID

        public init(booking: ID) {
            self.booking = booking
        }
    }

    public struct Data: Decodable, Sendable {
        public struct Payload: Decodable, Sendable {
            public struct BookingData: Decodable, Sendable {
                public let id: ID
                public let status: String
            }
            public let booking: BookingData?
            public let errors: [OperationErrorData]
        }
        public let cancelBooking: Payload
    }

    public let variables: Variables

    public init(variables: Variables) {
        self.variables = variables
    }
}

import Foundation
import SessionsGraphQL
import SessionsModels

// The buyer's own booking, after it is made: what the booking card's menu and
// the door button need, and the mutations that change it. Each document is the
// web session sheet's own under the
// same operation name, so the checkout budget keyed on `PublicAddBookingSeats`
// and `PublicCompleteSeatAddition` covers the paid addition here too.

/// `WalletPass { apple google }`.
struct WalletPassData: Decodable, Sendable, Hashable {
    let apple: String?
    let google: String?
}

/// `viewerReview { id rating body language }`.
struct ViewerReviewData: Decodable, Sendable, Hashable {
    let id: ID
    let rating: Int
    let body: String?
    let language: String?

    var existing: ExistingReview { ExistingReview(id: id, rating: rating, body: body, language: language) }
}

/// Everything the booking card's actions read, through `me` — the root
/// `booking` is staff's.
struct BookingManagementQuery: CachedGraphQLOperation {
    static let operationName = "BookingManagement"
    static let document = """
    query BookingManagement($booking: ID!) {
      me {
        user {
          id
        }
        booking(id: $booking) {
          id
          status
          admissions
          checkedInAt
          attendanceResponse
          buyerCancellation
          reschedulableUntil
          receivedShare {
            sharedAt
          }
          spot {
            id
            label
          }
          participant {
            id
            name
          }
          walletPass {
            apple
            google
          }
          ticketsWalletPass {
            apple
            google
          }
          ticketsPdf
          tickets {
            id
            participant {
              id
              name
              avatar {
                url
                thumbhash
              }
            }
            price {
              id
              name
              quantityStep
            }
            spot {
              id
              label
              rowLabel
              spotLabel
            }
            checkedInAt
            share {
              id
              url
              expiresAt
            }
            walletPass {
              apple
              google
            }
          }
          session {
            id
            name
            startAt
            endAt
            spotChangesUntil
            # Who the buyer can review from here — the web's review action.
            staff {
              staffMember {
                id
                name {
                  full
                }
                profileImage {
                  url
                  thumbhash
                }
                viewerCanReview
                viewerReview {
                  id
                  rating
                  body
                  language
                }
              }
            }
            activity {
              id
              name
              # A performance's places are tickets; a class's are checked in.
              type
              reminders {
                askToConfirm
              }
              business {
                id
                handle
                name
                brand {
                  icon {
                    url
                    thumbhash
                  }
                }
                viewerCanReview
                viewerReview {
                  id
                  rating
                  body
                  language
                }
                # The order's money and the session's clock are the business's.
                localization {
                  timezone
                  currency
                }
              }
            }
          }
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let booking: ID
    }

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            struct User: Decodable, Sendable { let id: ID }
            let user: User
            let booking: Booking?
        }
        struct Booking: Decodable, Sendable {
            struct Spot: Decodable, Sendable, Hashable {
                let id: ID
                let label: String
            }
            struct Participant: Decodable, Sendable { let id: ID; let name: String }
            struct Ticket: Decodable, Sendable {
                struct Participant: Decodable, Sendable {
                    struct Avatar: Decodable, Sendable { let url: String?; let thumbhash: String? }
                    let id: ID
                    let name: String
                    let avatar: Avatar?
                }
                struct Price: Decodable, Sendable { let id: ID; let name: String; let quantityStep: Int? }
                struct Spot: Decodable, Sendable {
                    let id: ID
                    let label: String
                    let rowLabel: String?
                    let spotLabel: String?
                }
                struct Share: Decodable, Sendable { let id: ID; let url: String; let expiresAt: DateTime }
                let id: ID
                let participant: Participant?
                let price: Price?
                let spot: Spot?
                let checkedInAt: DateTime?
                let share: Share?
                let walletPass: WalletPassData?
            }
            struct ReceivedShare: Decodable, Sendable { let sharedAt: DateTime }
            struct Session: Decodable, Sendable {
                struct StaffAssignment: Decodable, Sendable {
                    struct Member: Decodable, Sendable {
                        struct Name: Decodable, Sendable { let full: String }
                        let id: ID
                        let name: Name
                        let profileImage: ReviewImageData?
                        let viewerCanReview: Bool
                        let viewerReview: ViewerReviewData?
                    }
                    let staffMember: Member?
                }
                struct Activity: Decodable, Sendable {
                    struct Reminder: Decodable, Sendable { let askToConfirm: Bool }
                    struct Business: Decodable, Sendable {
                        struct Localization: Decodable, Sendable { let timezone: String; let currency: String }
                        struct Brand: Decodable, Sendable { let icon: ReviewImageData? }
                        let id: ID
                        let handle: String
                        let name: String
                        let brand: Brand?
                        let viewerCanReview: Bool
                        let viewerReview: ViewerReviewData?
                        let localization: Localization?
                    }
                    let id: ID
                    let name: String
                    /// Optional so an older cached answer still decodes.
                    var type: String? = nil
                    let reminders: [Reminder]
                    let business: Business
                }
                let id: ID
                let name: String?
                let startAt: DateTime?
                let endAt: DateTime?
                let spotChangesUntil: DateTime?
                let staff: [StaffAssignment]
                let activity: Activity?
            }
            let id: ID
            let status: String
            let admissions: Int
            let checkedInAt: DateTime?
            let attendanceResponse: String?
            /// What the viewer may cancel themselves; absent on an older
            /// server, which let them cancel anything.
            let buyerCancellation: String?
            let reschedulableUntil: DateTime?
            let receivedShare: ReceivedShare?
            let spot: Spot?
            let participant: Participant?
            let walletPass: WalletPassData?
            let ticketsWalletPass: WalletPassData?
            /// The tickets as a PDF, fetched with the session; absent on an
            /// older server.
            let ticketsPdf: String?
            let tickets: [Ticket]
            let session: Session?
        }
        let me: Me?
    }

    let variables: Variables
}

// MARK: - Update booking

/// What adding places would cost, as `addBookingSeats` prices them.
struct PublicSeatAdditionPreviewQuery: GraphQLOperation {
    static let operationName = "PublicSeatAdditionPreview"
    static let document = """
    query PublicSeatAdditionPreview(
      $booking: ID!
      $seats: Int!
      $prices: [PriceQuantityInput!]
      $releasing: [ID!]
    ) {
      me {
        booking(id: $booking) {
          id
          seatAdditionPreview(seats: $seats, prices: $prices, releasing: $releasing) {
            charged
            chargeable
            amount
            currency
            placesLeft
            lines {
              name
              quantity
              amount
              unitAmount
              feeAmount
              feeName
            }
            tax
            taxBreakdown {
              jurisdiction
              amount
              ratePartsPerMillion
            }
            creditsFromReleasing
          }
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let booking: ID
        let seats: Int
        let prices: [PriceQuantityInput]?
        /// The places the same change gives back, whose credit can pay for these.
        var releasing: [ID]? = nil
    }

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            struct Booking: Decodable, Sendable {
                let seatAdditionPreview: SeatAdditionPreview?
            }
            let booking: Booking?
        }
        let me: Me?
    }

    let variables: Variables
}

struct SeatAdditionPreview: Decodable, Sendable, Hashable {
    struct Line: Decodable, Sendable, Hashable {
        let name: String
        let quantity: Int
        /// After any automatic price and before tax.
        let amount: Int
        /// One place before a discount and tax, its fee included. Optional so
        /// a quote cached before it was selected still decodes.
        var unitAmount: Int? = nil
        /// The per-ticket fee in `unitAmount` ("Booking fee").
        var feeAmount: Int? = nil
        var feeName: String? = nil
    }
    /// One jurisdiction's part of `tax`, with its rate: GST at 50,000 ppm.
    struct TaxLine: Decodable, Sendable, Hashable {
        let jurisdiction: String
        let amount: Int
        let ratePartsPerMillion: Int
    }
    let charged: Bool
    let chargeable: Bool
    let amount: Int
    let currency: String
    let placesLeft: Int?
    let lines: [Line]
    let tax: Int
    var taxBreakdown: [TaxLine]? = nil
    /// How many of the credits the places given back in the same change
    /// return are spent on these: they never reach the pass, so the sheet
    /// doesn't call them "back". Optional so an older quote still decodes.
    var creditsFromReleasing: Int? = nil
}

/// What giving some places back would return — the plan `cancelBookingSeats` runs.
struct PublicSeatReleasePreviewQuery: GraphQLOperation {
    static let operationName = "PublicSeatReleasePreview"
    static let document = """
    query PublicSeatReleasePreview($booking: ID!, $seats: [ID!]!) {
      me {
        booking(id: $booking) {
          id
          seatReleasePreview(seats: $seats) {
            refundAmount
            balanceReleased
            collectedAmount
            restoredCredits
            refundBreakdown {
              amount
              source
              card {
                brand
                last4
              }
              giftCardCode
            }
          }
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let booking: ID
        let seats: [ID]
    }

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            struct Booking: Decodable, Sendable {
                let seatReleasePreview: SeatReleasePreview?
            }
            let booking: Booking?
        }
        let me: Me?
    }

    let variables: Variables
}

struct SeatReleasePreview: Decodable, Sendable, Hashable {
    /// Where one share of the refund goes: a card, a gift card, a pass.
    struct Refund: Decodable, Sendable, Hashable {
        struct Card: Decodable, Sendable, Hashable { let brand: String?; let last4: String? }
        let amount: Int
        let source: String
        let card: Card?
        let giftCardCode: String?
    }
    let refundAmount: Int
    let balanceReleased: Int
    let collectedAmount: Int
    let restoredCredits: Int
    let refundBreakdown: [Refund]
}

struct PublicAddBookingSeatsMutation: GraphQLOperation {
    static let operationName = "PublicAddBookingSeats"
    static let document = """
    mutation PublicAddBookingSeats(
      $booking: ID!
      $seats: Int!
      $prices: [PriceQuantityInput!]
      $spotHolderKey: String
      $ageRuleAccepted: Boolean
      $releasing: [ID!]
    ) {
      addBookingSeats(
        booking: $booking
        seats: $seats
        prices: $prices
        spotHolderKey: $spotHolderKey
        ageRuleAccepted: $ageRuleAccepted
        releasing: $releasing
      ) {
        added
        released
        purchase {
          id
        }
        checkoutSession {
          clientSecret
          stripeAccountId
        }
        errors {
          field
          message
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let booking: ID
        let seats: Int
        let prices: [PriceQuantityInput]?
        let spotHolderKey: String?
        let ageRuleAccepted: Bool?
        /// The marked places this change gives back. See `released`.
        var releasing: [ID]? = nil
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable, CheckoutPayload {
            struct Purchase: Decodable, Sendable { let id: ID }
            struct Session: Decodable, Sendable {
                let clientSecret: String
                let stripeAccountId: String?
            }
            let added: Int?
            /// The marked places given back first, because their credit paid
            /// for the new ones; 0 when the caller still gives them back.
            let released: Int?
            let purchase: Purchase?
            let checkoutSession: Session?
            let errors: [OperationErrorData]

            var purchaseId: ID? { purchase?.id }
            var clientSecret: String? { checkoutSession?.clientSecret }
            var stripeAccountId: String? { checkoutSession?.stripeAccountId }
        }
        let addBookingSeats: Payload
    }

    let variables: Variables
}

struct PublicCompleteSeatAdditionMutation: GraphQLOperation {
    static let operationName = "PublicCompleteSeatAddition"
    static let document = """
    mutation PublicCompleteSeatAddition($purchase: ID!) {
      completePurchase(purchase: $purchase) {
        purchase {
          id
          status
        }
        refusal
        refundedAmount
        errors {
          field
          message
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let purchase: ID
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable, CompletionPayload {
            struct Purchase: Decodable, Sendable { let id: ID; let status: String }
            let purchase: Purchase?
            let refusal: String?
            let refundedAmount: Int?
            let errors: [OperationErrorData]

            var purchaseId: ID? { purchase?.id }
        }
        let completePurchase: Payload
    }

    let variables: Variables
}

struct PublicCancelBookingSeatsMutation: GraphQLOperation {
    static let operationName = "PublicCancelBookingSeats"
    static let document = """
    mutation PublicCancelBookingSeats($booking: ID!, $seats: [ID!]!) {
      cancelBookingSeats(booking: $booking, seats: $seats) {
        booking {
          id
          admissions
        }
        released
        refunds {
          id
          amount
        }
        errors {
          field
          message
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let booking: ID
        let seats: [ID]
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Booking: Decodable, Sendable { let id: ID; let admissions: Int }
            let booking: Booking?
            let released: Int?
            let errors: [OperationErrorData]
        }
        let cancelBookingSeats: Payload
    }

    let variables: Variables
}

// MARK: - Change spot

struct PublicChangeBookingSpotMutation: GraphQLOperation {
    static let operationName = "PublicChangeBookingSpot"
    static let document = """
    mutation PublicChangeBookingSpot(
      $booking: ID!
      $spot: EntityRef!
      $holderKey: String!
    ) {
      changeBookingSpot(booking: $booking, spot: $spot, holderKey: $holderKey) {
        booking {
          id
          spot {
            id
            label
          }
        }
        errors {
          field
          message
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let booking: ID
        let spot: EntityRef
        let holderKey: String
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Booking: Decodable, Sendable {
                struct Spot: Decodable, Sendable { let id: ID; let label: String }
                let id: ID
                let spot: Spot?
            }
            let booking: Booking?
            let errors: [OperationErrorData]
        }
        let changeBookingSpot: Payload
    }

    let variables: Variables
}

// MARK: - Reschedule

/// The starts the viewer's own appointment or rental could move to in one
/// window of days.
struct PublicBookingRescheduleSlotsQuery: GraphQLOperation {
    static let operationName = "PublicBookingRescheduleSlots"
    static let document = """
    query PublicBookingRescheduleSlots(
      $booking: ID!
      $from: DateTime!
      $to: DateTime!
    ) {
      me {
        booking(id: $booking) {
          id
          reschedulableUntil
          rescheduleSlots(from: $from, to: $to) {
            startAt
            endAt
          }
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let booking: ID
        let from: DateTime
        let to: DateTime
    }

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            struct Booking: Decodable, Sendable {
                struct Slot: Decodable, Sendable, Hashable {
                    let startAt: DateTime
                    let endAt: DateTime
                }
                let reschedulableUntil: DateTime?
                let rescheduleSlots: [Slot]
            }
            let booking: Booking?
        }
        let me: Me?
    }

    let variables: Variables
}

struct RescheduleBookingMutation: GraphQLOperation {
    static let operationName = "RescheduleBooking"
    static let document = """
    mutation RescheduleBooking($booking: ID!, $startAt: DateTime!) {
      rescheduleBooking(booking: $booking, startAt: $startAt) {
        booking {
          id
          status
          reschedulableUntil
          session {
            id
            startAt
            endAt
          }
        }
        errors {
          field
          message
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let booking: ID
        let startAt: DateTime
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Booking: Decodable, Sendable { let id: ID }
            let booking: Booking?
            let errors: [OperationErrorData]
        }
        let rescheduleBooking: Payload
    }

    let variables: Variables
}

// MARK: - Attendance

struct RespondToBookingAttendanceMutation: GraphQLOperation {
    static let operationName = "RespondToBookingAttendance"
    static let document = """
    mutation RespondToBookingAttendance(
      $booking: ID!
      $response: AttendanceResponse!
      $sessionStartAt: DateTime
    ) {
      respondToBookingAttendance(
        booking: $booking
        response: $response
        sessionStartAt: $sessionStartAt
      ) {
        booking {
          id
          attendanceResponse
          attendanceRespondedAt
        }
        errors {
          field
          message
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let booking: ID
        let response: String
        let sessionStartAt: DateTime?
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Booking: Decodable, Sendable { let id: ID; let attendanceResponse: String? }
            let booking: Booking?
            let errors: [OperationErrorData]
        }
        let respondToBookingAttendance: Payload
    }

    let variables: Variables
}

// MARK: - Ticket sharing

struct ShareTicketMutation: GraphQLOperation {
    static let operationName = "ShareTicket"
    static let document = """
    mutation ShareTicket($ticket: ID!) {
      shareTicket(ticket: $ticket) {
        share {
          id
          url
          expiresAt
        }
        created
        errors {
          field
          message
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let ticket: ID
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Share: Decodable, Sendable { let id: ID; let url: String; let expiresAt: DateTime }
            let share: Share?
            let created: Bool?
            let errors: [OperationErrorData]
        }
        let shareTicket: Payload
    }

    let variables: Variables
}

struct SendTicketMutation: GraphQLOperation {
    static let operationName = "SendTicket"
    static let document = """
    mutation SendTicket($ticket: ID!, $email: String!) {
      sendTicket(ticket: $ticket, email: $email) {
        share {
          id
          url
        }
        errors {
          field
          message
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let ticket: ID
        let email: String
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Share: Decodable, Sendable { let id: ID; let url: String }
            let share: Share?
            let errors: [OperationErrorData]
        }
        let sendTicket: Payload
    }

    let variables: Variables
}

struct StopSharingTicketMutation: GraphQLOperation {
    static let operationName = "StopSharingTicket"
    static let document = """
    mutation StopSharingTicket($ticket: ID!) {
      stopSharingTicket(ticket: $ticket) {
        ticket {
          id
          share {
            id
          }
        }
        errors {
          field
          message
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let ticket: ID
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Ticket: Decodable, Sendable { let id: ID }
            let ticket: Ticket?
            let errors: [OperationErrorData]
        }
        let stopSharingTicket: Payload
    }

    let variables: Variables
}

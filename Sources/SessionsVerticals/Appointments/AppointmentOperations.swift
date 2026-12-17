import Foundation
import SessionsGraphQL
import SessionsModels

// Documents for the appointment buyer surface, read from the web's
// `BusinessPublicBookingActivities`, `BookingActivitySlots`,
// `PreviewAppointmentCheckout` and the `AppointmentCheckout` pair.

/// Every activity a business lets buyers book a time for.
struct BusinessBookableActivitiesQuery: CachedGraphQLOperation {
    static let operationName = "BusinessBookableActivities"
    static let document = """
    query BusinessBookableActivities($handle: String!) {
      services { botChallenge { siteKey } }
      business(handle: $handle) {
        id
        name
        guestCheckoutEnabled
        brand { icon { url(width: 96) thumbhash } }
        bookableActivities {
          id name description stripePublishableKey bookingMode fulfilledBy
          coverImage { url(width: 800) thumbhash }
          staff { id role staffMember { id name { full } profileImage { url(width: 96) thumbhash } } }
          # `paymentCollection: manual` books now and is paid later.
          registration { acceptsTips paymentCollection }
          slotIncrementMinutes minIncrements maxIncrements bookingPricePerIncrement bookingPricingMode
          bookingServices { id kind sortOrder service { id name description price durationMinutes } }
          bookingPaymentResolution {
            price covered
            options {
              __typename
              ... on PassPaymentOption { creditCost entitlement { id creditsRemaining } pass { id name } }
              ... on MembershipPaymentOption { creditCost entitlement { id creditsRemaining } membership { id name } }
            }
          }
          availableLocations { id name address latitude longitude }
          \(registrationBlocksSelection)
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let handle: String
    }

    struct Data: Decodable, Sendable {
        struct Business: Decodable, Sendable {
            struct Activity: Decodable, Sendable {
                struct Image: Decodable, Sendable {
                    let url: String?
                    let thumbhash: String?
                }

                struct Staff: Decodable, Sendable {
                    struct Member: Decodable, Sendable {
                        struct Name: Decodable, Sendable { let full: String }
                        let id: ID
                        let name: Name
                        let profileImage: Image?
                    }

                    let id: ID
                    let role: String
                    let staffMember: Member
                }

                struct Registration: Decodable, Sendable {
                    let acceptsTips: Bool
                    /// `manual` defers payment: nothing is charged at
                    /// booking. Optional so an answer without it decodes.
                    var paymentCollection: String? = nil
                }

                struct ServiceLink: Decodable, Sendable {
                    struct Service: Decodable, Sendable {
                        let id: ID
                        let name: String
                        let description: String?
                        let price: Int
                        let durationMinutes: Int
                    }

                    let id: ID
                    let kind: String
                    let sortOrder: Int
                    let service: Service
                }

                struct PaymentResolution: Decodable, Sendable {
                    struct Option: Decodable, Sendable {
                        struct Entitlement: Decodable, Sendable {
                            let id: ID
                            let creditsRemaining: Int?
                        }

                        struct Product: Decodable, Sendable {
                            let id: ID
                            let name: String?
                        }

                        let typename: String
                        /// What one increment costs on it; a booking spends this per increment.
                        let creditCost: Int?
                        let entitlement: Entitlement?
                        let pass: Product?
                        let membership: Product?

                        enum CodingKeys: String, CodingKey {
                            case typename = "__typename"
                            case creditCost, entitlement, pass, membership
                        }
                    }

                    let price: Int
                    let covered: Bool
                    let options: [Option]
                }

                struct Location: Decodable, Sendable {
                    let id: ID
                    let name: String
                    let address: String?
                    let latitude: Double?
                    let longitude: Double?
                }

                let id: ID
                let name: String
                let description: String?
                let stripePublishableKey: String?
                let bookingMode: String
                let fulfilledBy: String?
                let coverImage: Image?
                let staff: [Staff]
                let registration: Registration
                let slotIncrementMinutes: Int?
                let minIncrements: Int?
                let maxIncrements: Int?
                let bookingPricePerIncrement: Int?
                let bookingPricingMode: String
                let bookingServices: [ServiceLink]
                let bookingPaymentResolution: PaymentResolution?
                let availableLocations: [Location]
                let registrationBlocks: [RegistrationBlockData]
            }

            struct Brand: Decodable, Sendable {
                let icon: Activity.Image?
            }

            let id: ID
            let name: String
            let guestCheckoutEnabled: Bool
            /// The business's mark, on the corner of the booking's summary card.
            let brand: Brand?
            let bookableActivities: [Activity]
        }

        let services: BotChallengeServices?
        let business: Business?
    }

    let variables: Variables
}

/// The open start times in a window, and the next opening after it.
struct BookingActivitySlotsQuery: GraphQLOperation {
    static let operationName = "BookingActivitySlots"
    static let document = """
    query BookingActivitySlots($activity: EntityRef!, $from: DateTime!, $to: DateTime!, $services: [EntityRef!]) {
      bookingActivitySlots(activity: $activity, from: $from, to: $to, services: $services) {
        startAt endAt capacity spotsRemaining
      }
      next: bookingActivityNextAvailability(activity: $activity, after: $to, services: $services)
    }
    """

    struct Variables: Encodable, Sendable {
        let activity: EntityRef
        let from: DateTime
        let to: DateTime
        let services: [EntityRef]?
    }

    struct Data: Decodable, Sendable {
        struct Slot: Decodable, Sendable {
            let startAt: DateTime
            let endAt: DateTime
            let capacity: Int?
            let spotsRemaining: Int?
        }

        let bookingActivitySlots: [Slot]
        let next: DateTime?
    }

    let variables: Variables
}

/// Prices the booking — subtotal, tax, tip and total — without minting.
struct PreviewAppointmentCheckoutQuery: GraphQLOperation {
    static let operationName = "PreviewAppointmentCheckout"
    static let document = """
    query PreviewAppointmentCheckout(
      $items: [CheckoutItemInput!]!
      $buyer: BuyerInput
      $formData: [RegistrationDataInput!]
      $discountCode: String
      $giftCardCode: String
      $tipAmount: Int
      $taxCalculationId: ID
    ) {
      previewCheckout(
        items: $items
        buyer: $buyer
        formData: $formData
        discountCode: $discountCode
        giftCardCode: $giftCardCode
        tipAmount: $tipAmount
        taxCalculationId: $taxCalculationId
      ) {
        subtotal discountTotal taxTotal taxBreakdown { jurisdiction amount } tipTotal total taxCalculationId
        errors { field message }
      }
    }
    """

    /// The checkout's top-level arguments: `CheckoutInput` encodes exactly the
    /// variables the document declares.
    typealias Variables = CheckoutInput

    struct Data: Decodable, Sendable {
        struct Preview: Decodable, Sendable {
            let subtotal: Int
            let discountTotal: Int
            let taxTotal: Int
            let taxBreakdown: [CheckoutTaxLine]?
            let tipTotal: Int
            let total: Int
            let taxCalculationId: String?
            let errors: [OperationErrorData]
        }

        let previewCheckout: Preview
    }

    let variables: Variables
}

struct AppointmentPurchaseData: Decodable, Sendable {
    struct Booking: Decodable, Sendable {
        struct Session: Decodable, Sendable {
            struct Calendar: Decodable, Sendable {
                let url: String?
                let googleUrl: String?
            }

            let id: ID
            let startAt: DateTime?
            let endAt: DateTime?
            let calendar: Calendar?
        }

        let id: ID
        let status: String
        let session: Session?
    }

    let id: ID
    let status: String
    let bookings: [Booking]
}

/// Books the time. The web's `AppointmentCheckout`, in `CHECKOUT_OPERATION_NAMES`.
struct AppointmentCheckoutMutation: GraphQLOperation {
    static let operationName = "AppointmentCheckout"
    static let document = """
    mutation AppointmentCheckout(
      $items: [CheckoutItemInput!]!
      $buyer: BuyerInput
      $formData: [RegistrationDataInput!]
      $discountCode: String
      $giftCardCode: String
      $tipAmount: Int
      $taxCalculationId: ID
      $attribution: AttributionInput
    ) {
      checkout(
        items: $items
        buyer: $buyer
        formData: $formData
        discountCode: $discountCode
        giftCardCode: $giftCardCode
        tipAmount: $tipAmount
        taxCalculationId: $taxCalculationId
        attribution: $attribution
      ) {
        purchase { id status bookings { id status session { id startAt endAt calendar { url googleUrl } } } }
        checkoutSession { clientSecret paymentId stripeAccountId }
        errors { field message }
      }
    }
    """

    /// The checkout's top-level arguments: `CheckoutInput` encodes exactly the
    /// variables the document declares.
    typealias Variables = CheckoutInput

    struct Payload: CheckoutPayload {
        struct Session: Decodable, Sendable {
            let clientSecret: String
            let stripeAccountId: String?
        }

        let purchase: AppointmentPurchaseData?
        let checkoutSession: Session?
        let errors: [OperationErrorData]

        var purchaseId: ID? { purchase?.id }
        var clientSecret: String? { checkoutSession?.clientSecret }
        var stripeAccountId: String? { checkoutSession?.stripeAccountId }
    }

    struct Data: Decodable, Sendable {
        let checkout: Payload
    }

    let variables: Variables
}

/// Fulfils a paid booking. The web's `CompleteAppointmentPurchase`, in
/// `CHECKOUT_OPERATION_NAMES`.
struct CompleteAppointmentPurchaseMutation: GraphQLOperation {
    static let operationName = "CompleteAppointmentPurchase"
    static let document = """
    mutation CompleteAppointmentPurchase($purchase: ID!) {
      completePurchase(purchase: $purchase) {
        purchase { id status bookings { id status session { id startAt endAt calendar { url googleUrl } } } }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let purchase: ID
    }

    struct Payload: CompletionPayload {
        let purchase: AppointmentPurchaseData?
        let errors: [OperationErrorData]

        var purchaseId: ID? { purchase?.id }
    }

    struct Data: Decodable, Sendable {
        let completePurchase: Payload
    }

    let variables: Variables
}

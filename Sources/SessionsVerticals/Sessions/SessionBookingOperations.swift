import Foundation
import SessionsGraphQL
import SessionsModels

// Documents for booking one session: its prices, seat map and holds, the
// participant options, and checkout — read from the web's `PublicSessionDetails`,
// `HoldSpots` / `ReleaseSpots`, `JoinBookingWaitlist` and the checkout pair.

/// Everything booking one session needs: ticket types, the seat map's layout
/// and occupancy, who can attend (self, a guest, a family member), the
/// waitlist, payment options and the form.
struct SessionBookingQuery: CachedGraphQLOperation {
    static let operationName = "SessionBooking"
    static let document = """
    query SessionBooking($id: ID!, $spotHolderKey: String, $forGuest: Boolean = false) {
      services { botChallenge { siteKey } }
      me {
        managedChildren { id age user { name { full } } }
        # The viewer's own face, on their party row and the booked card.
        user { id name { full } avatar { url(width: 96, height: 96) thumbhash } }
      }
      session(id: $id) {
        id
        name
        startAt
        endAt
        status
        price
        availability
        admissionCount
        holdsPlaces
        viewerTicketsRemaining
        # The booked confirmation's "Free cancellation closes" row.
        freeCancellationUntil
        calendar { url googleUrl }
        location { name address latitude longitude }
        # Who runs it: the checkout's summary names them with their photo.
        staff { id staffMember { id name { full } profileImage { url(width: 96) thumbhash } } }
        # The trailer link rides in here, merged with the activity's.
        metadata { name values }
        # Who performs on this date: its own lineup, else the activity's.
        lineup {
          presentation
          sets { id headliner artists { id name image { url thumbhash } metadata { name values } } }
        }
        activity {
          id
          name
          type
          showtimeCount
          description
          structure
          stripePublishableKey
          # Upright key art first: a production's one-sheet; a cover otherwise.
          posterImage { url(width: 400) thumbhash }
          coverImage { url(width: 400) thumbhash }
          # The booked confirmation's full-width hero: the wide cover first.
          heroImage: coverImage { url(width: 1200) }
          business { id name handle guestCheckoutEnabled hasDiscounts hasGiftCards localization { timezone } brand { icon { url(width: 96, height: 96) thumbhash } } stripe { testRecordClearing } }
          \(registrationBlocksSelection)
        }
        registration {
          status
          acceptsTips
          acceptsDonations
          donationMessage
          maxTicketsPerOrder
          highDemand
          restrictions {
            individuals { allowed limit }
            # `checkedAtDoor`: the door age rule, a chip and a checkout checkbox.
            age { minimumAge maximumAge checkedAtDoor }
          }
          waitlist { enabled automatic countVisibility }
          participants { mode guestDetails }
          # `manual`: the booking is confirmed now and paid later.
          paymentCollection
        }
        prices {
          id
          selection
          name
          description
          amount
          effectiveAmount
          feeAmount
          feeName
          feeEntitlementPolicy
          maxPerOrder
          available
          onSale
          quantityStep
          saleStatus
          showWhenClosed
        }
        myBooking { id status admissions waitlistPosition confirmationCode spot { id label } }
        myWaitlistBooking { id status admissions waitlistPosition spot { id label } }
        spotMap(holderKey: $spotHolderKey) {
          map {
            id
            name
            holdSeconds
            stage { kind label x y width depth rotation form icon labelDisplay }
            elements { kind label x y width height rotation }
            sections { id name assignment capacity priceCents priceLabel sortOrder }
            blocks { id icon spotSpacing rowSpacing }
          }
          sections { section { id } available total priceCents }
          viewerHeldSpotIds
          viewerSpotIds
          viewerHoldExpiresAt
          availableSpotCount
        }
        # The party the sheet opens with: the buyer's own place. Sent, an
        # unlimited pass can be offered to buy; the model drops it again once
        # guests make the party bigger than one (BuyablePass.covers).
        # partialGiftCards: a held gift card short of the order is offered
        # too, since the sheet takes a card for the rest (giftCardRemainder).
        paymentResolution(forGuest: $forGuest, places: 1, partialGiftCards: true) {
          covered
          price
          # Memberships left out of `options` because they're on hold on this
          # session's day: the payment list shows them as rows that can't be
          # chosen, saying so, as on the web.
          heldMemberships { id hold { from until } product { __typename ... on Membership { name } } }
          options {
            __typename
            # Its artwork too, for the booked card's tile right after booking.
            ... on PassPaymentOption { creditCost entitlement { id creditsRemaining expiresAt } pass { id name featuredImage { url(width: 480) } } }
            ... on MembershipPaymentOption { creditCost entitlement { id creditsRemaining } membership { id name featuredImage { url(width: 480) } } }
            ... on MembershipGuestPassPaymentOption { creditCost entitlement { id guestCreditsRemaining } membership { id name featuredImage { url(width: 480) } } }
            # A gift card the buyer holds here whose balance covers one place:
            # spent by its code, never drawn whole.
            ... on GiftCardPaymentOption { entitlement { id balanceRemaining giftCardCode } }
            # A pass the buyer can buy here and book with, as the web's
            # "Buy a pass" offers it.
            ... on BuyPassPaymentOption {
              passes { id name price effectivePrice sessionCount expiration { after { value unit } at } stripePublishableKey purchaseRules { introOffer } featuredImage { url(width: 480) thumbhash } }
              passCreditCosts { passId creditCost }
            }
          }
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let id: ID
        let spotHolderKey: String?
        var forGuest = false
    }

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            struct Child: Decodable, Sendable {
                struct User: Decodable, Sendable {
                    struct Name: Decodable, Sendable { let full: String }
                    let name: Name
                }
                let id: ID
                let age: Int?
                let user: User?
            }
            let managedChildren: [Child]
            struct Viewer: Decodable, Sendable {
                struct Avatar: Decodable, Sendable { let url: String?; let thumbhash: String? }
                struct Name: Decodable, Sendable { let full: String? }
                let avatar: Avatar?
                /// Optional so a cached answer from before it was asked still decodes.
                let name: Name?
            }
            /// Optional so a cached answer from before it was asked still decodes.
            let user: Viewer?
        }
        let services: BotChallengeServices?
        let me: Me?
        let session: SessionData?
    }

    struct SessionData: Decodable, Sendable {
        struct Location: Decodable, Sendable {
            let name: String
            /// Optional so an answer from before they were asked still decodes.
            let address: String?
            let latitude: Double?
            let longitude: Double?
        }
        struct StaffAssignment: Decodable, Sendable {
            struct Member: Decodable, Sendable {
                struct Name: Decodable, Sendable { let full: String? }
                struct Image: Decodable, Sendable { let url: String?; let thumbhash: String? }
                let id: ID
                let name: Name?
                let profileImage: Image?
            }
            let id: ID
            let staffMember: Member?
        }
        /// Optional so an answer without it still decodes.
        let staff: [StaffAssignment]?
        let metadata: [Lineup.Artist.MetadataEntry]?
        let lineup: Lineup?
        struct Activity: Decodable, Sendable {
            struct Image: Decodable, Sendable { let url: String?; let thumbhash: String? }
            struct Business: Decodable, Sendable {
                struct Localization: Decodable, Sendable { let timezone: String? }
                let localization: Localization?
                struct Brand: Decodable, Sendable {
                    struct Icon: Decodable, Sendable { let url: String?; let thumbhash: String? }
                    let icon: Icon?
                }
                /// Optional so a cached answer from before it was asked still decodes.
                let brand: Brand?
                /// Optional so a cached answer from before it was asked still decodes.
                let handle: String?
                struct Stripe: Decodable, Sendable {
                    /// `BusinessTestRecordClearing`: `cleared`, `kept` or `deleted`.
                    let testRecordClearing: String?
                }
                /// Optional so a cached answer from before it was asked still decodes.
                var stripe: Stripe? = nil
                /// Optional so a cached answer from before it was asked still decodes.
                var hasDiscounts: Bool? = nil
                /// Optional so a cached answer from before it was asked still decodes.
                var hasGiftCards: Bool? = nil
                let id: ID; let name: String; let guestCheckoutEnabled: Bool }
            let id: ID
            let name: String
            /// Optional so an answer without it still decodes.
            let showtimeCount: Int?
            let description: String?
            /// `ActivityType` and `ActivityStructure`: what the booking is
            /// called — a performance's "Get tickets", everyone else's booking.
            let type: String?
            let structure: String?
            let stripePublishableKey: String?
            let posterImage: Image?
            let coverImage: Image?
            let heroImage: Image?
            let business: Business
            let registrationBlocks: [RegistrationBlockData]
        }
        struct Registration: Decodable, Sendable {
            struct Restrictions: Decodable, Sendable {
                struct Individuals: Decodable, Sendable { let allowed: Bool; let limit: Int? }
                struct Age: Decodable, Sendable {
                    let minimumAge: Int?
                    let maximumAge: Int?
                    /// Optional so an answer without it still decodes.
                    let checkedAtDoor: Bool?
                }
                let individuals: Individuals
                let age: Age?
            }
            struct Waitlist: Decodable, Sendable {
                let enabled: Bool
                let automatic: Bool
                let countVisibility: String
            }
            struct Participants: Decodable, Sendable {
                let mode: String
                /// What checkout asks for each guest: `none`, `name` or `nameAndEmail`.
                let guestDetails: String?
            }
            let status: String
            let acceptsTips: Bool
            /// Optional so an older server's answer still decodes.
            let acceptsDonations: Bool?
            /// Markdown in the viewer's language; absent from an older server.
            let donationMessage: String?
            let maxTicketsPerOrder: Int?
            /// A sellout on-sale: buyers go through the waiting room.
            let highDemand: Bool?
            let restrictions: Restrictions
            let waitlist: Waitlist
            let participants: Participants
            /// `manual` defers payment: nothing is charged at booking.
            /// Optional so an answer without it still decodes.
            var paymentCollection: String? = nil
        }
        struct Calendar: Decodable, Sendable {
            let url: String?
            let googleUrl: String?
        }
        struct Price: Decodable, Sendable {
            let id: ID
            let selection: String
            let name: String
            let description: String?
            let amount: Int
            let effectiveAmount: Int?
            let feeAmount: Int?
            /// What the business calls the fee: "Facility fee".
            let feeName: String?
            /// `covered` or `charged`: who pays `feeAmount` on a pass seat.
            let feeEntitlementPolicy: String?
            let maxPerOrder: Int?
            let available: Int?
            let onSale: Bool
            /// How many the buyer picks at a time — `4` on a group rate sold in
            /// sets of four. Optional, like the two below, so an answer without
            /// it still decodes: absent is `1`.
            let quantityStep: Int?
            /// `onSale`, `notYetOnSale`, `soldOut`, `ended` or `paused`; a
            /// value this client doesn't know lists nothing.
            let saleStatus: String?
            /// Keep a sold-out or ended tier on the picker. Absent is `false`.
            let showWhenClosed: Bool?
        }
        struct Booking: Decodable, Sendable {
            struct Spot: Decodable, Sendable { let id: ID; let label: String }
            let id: ID
            let status: String
            let admissions: Int?
            let waitlistPosition: Int?
            let spot: Spot?
            /// Optional so an answer without it still decodes.
            var confirmationCode: String? = nil
        }
        struct SpotMap: Decodable, Sendable {
            struct Map: Decodable, Sendable {
                struct Stage: Decodable, Sendable {
                    let kind: String
                    let label: String?
                    let x: Double
                    let y: Double
                    let width: Double
                    let depth: Double
                    let rotation: Double
                    /// `end`, `inTheRound` or `traverse`; optional so an
                    /// older answer without it still decodes.
                    let form: String?
                    /// The stage's mark and whether it shows instead of the
                    /// name; optional so an older answer still decodes.
                    let icon: String?
                    let labelDisplay: String?
                }
                /// The room around the spots (`SpotMapElement`): the street
                /// outside, walls, the way in.
                struct Element: Decodable, Sendable {
                    let kind: String
                    let label: String?
                    let x: Double
                    let y: Double
                    let width: Double
                    let height: Double
                    let rotation: Double
                }
                struct Section: Decodable, Sendable {
                    let id: ID
                    let name: String
                    let assignment: String
                    let capacity: Int?
                    let priceCents: Int?
                    let priceLabel: String?
                    let sortOrder: Int
                }
                /// What a block's seats are drawn as, and the room each gets.
                struct Block: Decodable, Sendable {
                    let id: ID
                    let icon: String?
                    let spotSpacing: Double
                    let rowSpacing: Double
                }
                let id: ID
                let name: String
                let holdSeconds: Int
                let stage: Stage?
                /// Optional so an answer that didn't ask for them still decodes.
                let elements: [Element]?
                let sections: [Section]
                /// Missing from an answer that didn't ask for it: seats then draw as discs.
                let blocks: [Block]?
            }
            struct SectionAvailability: Decodable, Sendable {
                struct Ref: Decodable, Sendable { let id: ID }
                let section: Ref
                let available: Int
                let total: Int
                let priceCents: Int?
            }
            let map: Map
            let sections: [SectionAvailability]
            let viewerHeldSpotIds: [ID]
            let viewerSpotIds: [ID]
            let viewerHoldExpiresAt: DateTime?
            let availableSpotCount: Int
        }
        struct PaymentResolution: Decodable, Sendable {
            struct Option: Decodable, Sendable {
                struct Entitlement: Decodable, Sendable {
                    let id: ID
                    let creditsRemaining: Int?
                    let guestCreditsRemaining: Int?
                    /// When a pass runs out; only asked of a pass.
                    let expiresAt: DateTime?
                    /// A gift card's balance and code; only asked of one.
                    var balanceRemaining: Int? = nil
                    var giftCardCode: String? = nil
                }
                struct Product: Decodable, Sendable {
                    struct FeaturedImage: Decodable, Sendable { let url: String? }
                    let id: ID
                    let name: String?
                    /// Its artwork, the face of its wallet card.
                    var featuredImage: FeaturedImage? = nil
                }
                /// A pass `BuyPassPaymentOption` offers to buy.
                struct BuyablePass: Decodable, Sendable {
                    struct PurchaseRules: Decodable, Sendable { let introOffer: Bool? }
                    let id: ID
                    let name: String?
                    let price: Int
                    let effectivePrice: Int?
                    let sessionCount: Int?
                    let stripePublishableKey: String?
                    let purchaseRules: PurchaseRules?
                    struct FeaturedImage: Decodable, Sendable { let url: String?; let thumbhash: String? }
                    /// The pass's artwork, its wallet card's face; nil draws the brand's card.
                    let featuredImage: FeaturedImage?
                    /// How long it stays usable once bought ("Use within 30 days").
                    let expiration: ProductExpiration?
                }
                struct PassCreditCost: Decodable, Sendable { let passId: ID; let creditCost: Int }
                let typename: String
                /// What one place costs on it; each place in a party spends this.
                let creditCost: Int?
                let entitlement: Entitlement?
                let pass: Product?
                let membership: Product?
                let passes: [BuyablePass]?
                let passCreditCosts: [PassCreditCost]?

                enum CodingKeys: String, CodingKey {
                    case typename = "__typename"
                    case creditCost, entitlement, pass, membership, passes, passCreditCosts
                }
            }
            /// A membership that would have paid but is on hold on the
            /// session's day (`heldMemberships`).
            struct HeldMembership: Decodable, Sendable {
                struct Product: Decodable, Sendable {
                    let typename: String
                    let name: String?

                    enum CodingKeys: String, CodingKey {
                        case typename = "__typename"
                        case name
                    }
                }
                let id: ID
                let hold: EntitlementHoldPeriod?
                let product: Product
            }
            let covered: Bool
            let price: Int
            let options: [Option]
            /// Optional so a cached answer from before it was asked still decodes.
            var heldMemberships: [HeldMembership]? = nil
        }

        let id: ID
        /// Null for a session that takes its activity's name, which most do.
        let name: String?
        let startAt: DateTime
        let endAt: DateTime?
        let status: String
        let price: Int
        let availability: String?
        let admissionCount: Int
        /// Capped general admission: Continue holds the places (`HoldSessionPlaces`).
        let holdsPlaces: Bool?
        /// What the viewer may still add on a high-demand on-sale, where the
        /// ticket limit counts every order they've placed; nil when no
        /// per-buyer limit applies.
        let viewerTicketsRemaining: Int?
        /// Until when cancelling is free; nil when the policy has no window.
        var freeCancellationUntil: DateTime? = nil
        let calendar: Calendar?
        let location: Location?
        let activity: Activity?
        let registration: Registration
        let prices: [Price]
        let myBooking: Booking?
        /// A queued or offered place, which `myBooking` leaves out.
        let myWaitlistBooking: Booking?
        let spotMap: SpotMap?
        let paymentResolution: PaymentResolution?
    }

    let variables: Variables
}

/// The seats in one section, with what can't be picked right now. Fetched per
/// section, as `SpotMap.spots` asks: a whole arena spot-by-spot is megabytes.
struct SessionSectionSpotsQuery: GraphQLOperation {
    static let operationName = "SessionSectionSpots"
    static let document = """
    query SessionSectionSpots($id: ID!, $section: EntityRef!, $spotHolderKey: String) {
      session(id: $id) {
        id
        spotMap(holderKey: $spotHolderKey) {
          map {
            id
            spots(section: $section) {
              id label rowLabel spotLabel rowIndex x y rotation kind accessible obstructedView holdReason
            }
          }
          unavailable(section: $section) { blockId rowIndex runs }
          viewerHeldSpotIds
          viewerSpotIds
          viewerHoldExpiresAt
          pairedCompanionSpots { spotId wheelchairSpotIds }
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let id: ID
        let section: EntityRef
        let spotHolderKey: String?
    }

    struct Data: Decodable, Sendable {
        struct Session: Decodable, Sendable {
            struct SpotMap: Decodable, Sendable {
                struct Map: Decodable, Sendable {
                    let id: ID
                    let spots: [SpotData]
                }
                let map: Map
                let unavailable: [SpotRowRuns]
                let viewerHeldSpotIds: [ID]
                let viewerSpotIds: [ID]
                let viewerHoldExpiresAt: DateTime?
                /// Companion seats sold only with their wheelchair space.
                let pairedCompanionSpots: [PairedCompanionSpotData]
            }
            let id: ID
            let spotMap: SpotMap?
        }
        let session: Session?
    }

    let variables: Variables
}

/// The picker's `SessionSectionSpots`, word for word, as the session page's
/// booked room reads it: with no holder key (it never holds a spot), and kept
/// by the client, so a booked page opened again — even after a relaunch —
/// draws its room at once and refreshes it in place. The picker's own reads
/// stay uncached: each carries a checkout's key, and an arena's section is
/// large.
struct BookedSectionSpotsQuery: CachedGraphQLOperation {
    static let operationName = SessionSectionSpotsQuery.operationName
    static let document = SessionSectionSpotsQuery.document
    typealias Variables = SessionSectionSpotsQuery.Variables
    typealias Data = SessionSectionSpotsQuery.Data

    let variables: Variables

    init(sessionId: ID, section: ID) {
        variables = .init(id: sessionId, section: EntityRef(id: section), spotHolderKey: nil)
    }
}

struct SpotData: Decodable, Sendable, Hashable {
    let id: ID
    let label: String
    let rowLabel: String
    let spotLabel: String
    let rowIndex: Int
    let x: Double
    let y: Double
    let rotation: Double
    let kind: String
    let accessible: Bool
    let obstructedView: Bool
    let holdReason: String?
}

/// A companion seat the session sells only beside one of its wheelchair spaces.
struct PairedCompanionSpotData: Decodable, Sendable, Hashable {
    let spotId: ID
    let wheelchairSpotIds: [ID]
}

struct SpotRowRuns: Decodable, Sendable, Hashable {
    let blockId: String
    let rowIndex: Int
    let runs: [Int]
}

/// Holds seats while the buyer checks out. Re-holding under the same key
/// extends the hold.
struct HoldSpotsMutation: GraphQLOperation {
    static let operationName = "HoldSpots"
    static let document = """
    mutation HoldSpots($session: EntityRef!, $spots: [EntityRef!]!, $holderKey: String!, $admissionToken: String) {
      holdSpots(session: $session, spots: $spots, holderKey: $holderKey, admissionToken: $admissionToken) {
        heldSpots { id label }
        unavailableSpots { id label }
        expiresAt
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let session: EntityRef
        let spots: [EntityRef]
        let holderKey: String
        /// The waiting room's admission, on a high-demand session.
        var admissionToken: String? = nil
    }

    struct Data: Decodable, Sendable {
        struct Result: Decodable, Sendable {
            struct Spot: Decodable, Sendable { let id: ID; let label: String }
            let heldSpots: [Spot]
            let unavailableSpots: [Spot]
            let expiresAt: DateTime?
            let errors: [OperationErrorData]
        }
        let holdSpots: Result
    }

    let variables: Variables
}

/// Holds general-admission places as the buyer continues to pay, so the one
/// who loses the race for the last tickets learns it before any card. Called
/// again under the same key, it replaces or renews the hold.
struct HoldSessionPlacesMutation: GraphQLOperation {
    static let operationName = "HoldSessionPlaces"
    static let document = """
    mutation HoldSessionPlaces($session: EntityRef!, $places: Int!, $holderKey: String!, $admissionToken: String) {
      holdSessionPlaces(session: $session, places: $places, holderKey: $holderKey, admissionToken: $admissionToken) {
        hold { places expiresAt scarce }
        refusal
        placesLeft
        serverTime
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let session: EntityRef
        let places: Int
        let holderKey: String
        /// The waiting room's admission, on a high-demand session.
        var admissionToken: String? = nil
    }

    struct Data: Decodable, Sendable {
        struct Result: Decodable, Sendable {
            struct Hold: Decodable, Sendable {
                let places: Int
                let expiresAt: DateTime
                let scarce: Bool
            }
            let hold: Hold?
            /// `FULL`, `RENEWAL_SPENT` or `BUSY`.
            let refusal: String?
            let placesLeft: Int?
            let serverTime: DateTime
            let errors: [OperationErrorData]
        }
        let holdSessionPlaces: Result
    }

    let variables: Variables
}

/// Lets a checkout's general-admission places go when the buyer leaves, so
/// they go back on sale at once rather than when the hold lapses.
struct ReleaseSessionPlacesMutation: GraphQLOperation {
    static let operationName = "ReleaseSessionPlaces"
    static let document = """
    mutation ReleaseSessionPlaces($session: EntityRef!, $holderKey: String!) {
      releaseSessionPlaces(session: $session, holderKey: $holderKey) {
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let session: EntityRef
        let holderKey: String
    }

    struct Data: Decodable, Sendable {
        struct Result: Decodable, Sendable {
            let errors: [OperationErrorData]
        }
        let releaseSessionPlaces: Result
    }

    let variables: Variables
}

/// Lets seats go: the one the buyer swapped away from, or every seat the key
/// holds when they leave without buying.
struct ReleaseSpotsMutation: GraphQLOperation {
    static let operationName = "ReleaseSpots"
    static let document = """
    mutation ReleaseSpots($session: EntityRef!, $holderKey: String!, $spots: [EntityRef!]) {
      releaseSpots(session: $session, holderKey: $holderKey, spots: $spots) {
        releasedCount
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let session: EntityRef
        let holderKey: String
        let spots: [EntityRef]?
    }

    struct Data: Decodable, Sendable {
        struct Result: Decodable, Sendable {
            let releasedCount: Int
            let errors: [OperationErrorData]
        }
        let releaseSpots: Result
    }

    let variables: Variables
}

/// Prices the order the buyer has built: tickets, codes, tip and tax.
struct PreviewSessionCheckoutQuery: GraphQLOperation {
    static let operationName = "PreviewSessionCheckout"
    static let document = """
    query PreviewSessionCheckout(
      $items: [CheckoutItemInput!]!
      $buyer: BuyerInput
      $formData: [RegistrationDataInput!]
      $discountCode: String
      $giftCardCode: String
      $tipAmount: Int
      $donationAmount: Int
      $taxCalculationId: ID
    ) {
      previewCheckout(
        items: $items
        buyer: $buyer
        formData: $formData
        discountCode: $discountCode
        giftCardCode: $giftCardCode
        tipAmount: $tipAmount
        donationAmount: $donationAmount
        taxCalculationId: $taxCalculationId
      ) {
        subtotal discountTotal taxTotal taxBreakdown { jurisdiction amount } tipTotal donationTotal total taxCalculationId
        applied { kind amount }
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
            /// Optional so an answer without it still decodes.
            let taxBreakdown: [CheckoutTaxLine]?
            let tipTotal: Int
            let donationTotal: Int?
            let total: Int
            let taxCalculationId: String?
            /// What each code took off (`discountCode`, `giftCard`).
            /// Optional so an answer without it still decodes.
            let applied: [Applied]?
            let errors: [OperationErrorData]

            struct Applied: Decodable, Sendable {
                let kind: String
                let amount: Int
            }

            /// The credit one kind of code took off, if it took any.
            func credit(_ kind: String) -> Int? {
                applied?.first { $0.kind == kind }?.amount
            }

            /// The message the server wrote for a field.
            func message(for field: String) -> String? {
                errors.first { $0.field?.last == field }?.message
            }
        }
        let previewCheckout: Preview
    }

    let variables: Variables
}

struct SessionPurchaseData: Decodable, Sendable {
    struct Booking: Decodable, Sendable {
        struct Spot: Decodable, Sendable { let id: ID; let label: String }
        let id: ID
        let status: String
        let admissions: Int?
        let waitlistPosition: Int?
        let spot: Spot?
        /// Optional so an answer without it still decodes.
        let confirmationCode: String?
    }
    let id: ID
    let status: String
    /// What the booked confirmation's chip shows. Optional so an answer
    /// without it still decodes.
    let confirmationCode: String?
    /// The order's receipt, for the booked payment card's View receipt.
    /// Optional so an answer without it still decodes; nil while pending.
    var receipt: Receipt? = nil
    struct Receipt: Decodable, Sendable { let url: String }
    /// The cards that paid (`Purchase.cards`), for the booked payment card's
    /// "Visa •••• 4242". Optional: only the completion asks for them.
    var cards: [Card]? = nil
    struct Card: Decodable, Sendable {
        let brand: String
        let last4: String
        let wallet: String?
        let amount: Int
    }
    let bookings: [Booking]

    /// The receipt to open, once the order is no longer pending.
    var receiptLink: String? {
        status == "pending" ? nil : receipt?.url
    }

    /// The order's code, else its first booking's.
    var bookedConfirmationCode: String? {
        confirmationCode?.nilIfBlank ?? bookings.lazy.compactMap { $0.confirmationCode?.nilIfBlank }.first
    }
}

/// Books the session. Kept on the native apps' frozen `RegisterForActivity`
/// name, which builds already on phones send and which stays in
/// `CHECKOUT_OPERATION_NAMES` until they are out of support.
struct SessionCheckoutMutation: GraphQLOperation {
    static let operationName = "RegisterForActivity"
    static let document = """
    mutation RegisterForActivity(
      $items: [CheckoutItemInput!]!
      $buyer: BuyerInput
      $formData: [RegistrationDataInput!]
      $discountCode: String
      $giftCardCode: String
      $tipAmount: Int
      $donationAmount: Int
      $taxCalculationId: ID
      $admissionTokens: [String!]
      $ageRuleAccepted: Boolean
      $attribution: AttributionInput
    ) {
      checkout(
        items: $items
        buyer: $buyer
        formData: $formData
        discountCode: $discountCode
        giftCardCode: $giftCardCode
        tipAmount: $tipAmount
        donationAmount: $donationAmount
        taxCalculationId: $taxCalculationId
        admissionTokens: $admissionTokens
        ageRuleAccepted: $ageRuleAccepted
        attribution: $attribution
      ) {
        purchase { id status confirmationCode receipt { url } bookings { id status admissions waitlistPosition confirmationCode spot { id label } } }
        checkoutSession { clientSecret paymentId stripeAccountId }
        refusal
        placesLeft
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

        let purchase: SessionPurchaseData?
        let checkoutSession: Session?
        /// `notEnoughPlaces` when the places went before any charge.
        let refusal: String?
        let placesLeft: Int?
        let errors: [OperationErrorData]

        var placesRefusal: Int? { refusal == "notEnoughPlaces" ? (placesLeft ?? 0) : nil }

        var purchaseId: ID? { purchase?.id }
        var clientSecret: String? { checkoutSession?.clientSecret }
        var stripeAccountId: String? { checkoutSession?.stripeAccountId }
    }

    struct Data: Decodable, Sendable {
        let checkout: Payload
    }

    let variables: Variables
}

/// The way into a high-demand session's waiting room: a socket URL, null when
/// the session sells without one. The web's `EnterWaitingRoom`; asked again
/// for every connection, since the URL's token is short-lived.
struct EnterWaitingRoomMutation: GraphQLOperation {
    static let operationName = "EnterWaitingRoom"
    static let document = """
    mutation EnterWaitingRoom($session: EntityRef!) {
      enterWaitingRoom(session: $session) {
        url
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let session: EntityRef
    }

    struct Data: Decodable, Sendable {
        struct Result: Decodable, Sendable {
            let url: String?
            let errors: [OperationErrorData]
        }
        let enterWaitingRoom: Result
    }

    let variables: Variables
}

/// Fulfils a paid booking, on the native apps' frozen `CompleteCheckout` name.
struct CompleteSessionPurchaseMutation: GraphQLOperation {
    static let operationName = "CompleteCheckout"
    static let document = """
    mutation CompleteCheckout($purchase: ID!) {
      completePurchase(purchase: $purchase) {
        purchase { id status confirmationCode receipt { url } cards { id brand last4 wallet amount } bookings { id status admissions waitlistPosition confirmationCode spot { id label } } }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let purchase: ID
    }

    struct Payload: CompletionPayload {
        let purchase: SessionPurchaseData?
        let errors: [OperationErrorData]

        var purchaseId: ID? { purchase?.id }
    }

    struct Data: Decodable, Sendable {
        let completePurchase: Payload
    }

    let variables: Variables
}

/// Joins a full session's waitlist for the signed-in viewer alone: one place,
/// no form, no family member chosen — what Siri can do without the app. Runs
/// the same document as the booking sheet. `error` is the server's refusal
/// (a form, an age rule or a participant choice the sheet must ask for).
public enum SoloWaitlistJoin {
    public struct Outcome: Sendable, Equatable {
        public let position: Int?
        public let error: String?
    }

    public static func join(session: ID, client: GraphQLClient) async throws -> Outcome {
        let data = try await client.run(JoinBookingWaitlistMutation(variables: .init(
            session: EntityRef(id: session),
            participant: nil,
            admissions: 1,
            intendedPaymentMethod: nil
        )))
        let result = data.joinBookingWaitlist
        return Outcome(position: result.booking?.waitlistPosition, error: result.errors.first?.message)
    }
}

/// Joins the waitlist of a full session. Not a checkout: nothing is charged
/// until a place opens.
struct JoinBookingWaitlistMutation: GraphQLOperation {
    static let operationName = "JoinBookingWaitlist"
    static let document = """
    mutation JoinBookingWaitlist(
      $session: EntityRef!
      $participant: ParticipantSelectionInput
      $buyer: BuyerInput
      $admissions: Int
      $intendedPaymentMethod: BookingIntendedPaymentMethod
      $formData: [RegistrationDataInput!]
    ) {
      joinBookingWaitlist(
        session: $session
        participant: $participant
        buyer: $buyer
        admissions: $admissions
        intendedPaymentMethod: $intendedPaymentMethod
        formData: $formData
      ) {
        booking { id status admissions waitlistPosition }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let session: EntityRef
        var participant: ParticipantInput?
        var admissions: Int?
        var intendedPaymentMethod: String?
        /// A signed-out guest joining the waitlist (`BuyerInput`).
        var buyer: BuyerInput? = nil
        /// The registration form's answers. A waiver that needs a signature is
        /// signed here: a promotion confirms the queued place without asking again.
        var formData: [RegistrationDataInput]? = nil
    }

    struct Data: Decodable, Sendable {
        struct Result: Decodable, Sendable {
            struct Booking: Decodable, Sendable {
                let id: ID
                let status: String
                let waitlistPosition: Int?
            }
            let booking: Booking?
            let errors: [OperationErrorData]
        }
        let joinBookingWaitlist: Result
    }

    let variables: Variables
}

/// A session playlist's name, looked up on its streaming service: read on its
/// own, after the page, so a slow or failed lookup never holds the session
/// (the details sheet's playlist row says "Playlist" without it).
struct SessionPlaylistNameQuery: GraphQLOperation {
    static let operationName = "SessionPlaylistName"
    static let document = """
    query SessionPlaylistName($id: ID!) {
      session(id: $id) {
        id
        playlist { name }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let id: ID
    }

    struct Data: Decodable, Sendable {
        struct Session: Decodable, Sendable {
            struct Playlist: Decodable, Sendable {
                let name: String?
            }
            let playlist: Playlist?
        }
        let session: Session?
    }

    let variables: Variables
}

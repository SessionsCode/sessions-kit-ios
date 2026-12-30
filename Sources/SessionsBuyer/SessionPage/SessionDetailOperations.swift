#if canImport(UIKit)
import Foundation
import SessionsAccount
import SessionsGraphQL
import SessionsModels
import SessionsVerticals

/// Fetches the public-facing detail for a single `Session`, keyed by
/// id on the per-handle endpoint. Mirrors what the `go/@{handle}` web page
/// renders for an unauthenticated visitor, plus `myBooking` and
/// `paymentResolution` when the caller is signed in.
struct PublicSessionDetailsQuery: CachedGraphQLOperation {
    static let operationName = "PublicSessionDetails"
    static let document = """
    query PublicSessionDetails($id: ID!) {
      session(id: $id) {
        id
        name
        status
        startAt
        endAt
        cost: price
        # The admission bands on sale, for the price row's "From $25" — per
        # place, so a group package (several places a unit) sits out.
        prices { selection onSale amount effectiveAmount quantityStep }
        url { go }
        registrationCount
        waitlistCount
        availability
        # The trailer link rides in here, merged with the activity's.
        metadata { name values }
        # The Music app's playlist, a row in See more. Its name is looked up
        # on the service, so the row reads it on its own (`SessionPlaylistName`).
        playlist { service url }
        # Who performs on this date: its own lineup, else the activity's.
        lineup {
          presentation
          sets { id headliner artists { id name image { url thumbhash } metadata { name values } } }
        }
        # The status card's "Free cancellation closes" row.
        freeCancellationUntil
        calendar { url googleUrl }
        # A league fixture leads its page with the match (`SessionFixtureCover`).
        match { homeCompetitor { id } awayCompetitor { id } }
        registration { waitlist { enabled } }
        activity {
          id
          name
          type
          # With the type, what one admission is called: the price row's
          # "Per person" / "Per player".
          structure
          isRecurring
          url { go }
          showtimeCount
          description
          # The class photo that leads its page, as on the web. Its size and
          # the poster's pick which one the Share sheet's live link card
          # wears (portrait key art shown whole, else a landscape cover), as
          # the og-image card does. A show's page band stands its key art
          # whole in front of the photo, blurred, at a band copy (640, as
          # Android's); the card keeps its own.
          coverImage { url(width: 900) thumbhash width height }
          posterImage { width height thumbhash bandUrl: url(width: 640) cardUrl: url(width: 400) }
          price
          individualRegistrationPriceTiers { priceCents }
          # The door age rule: a minimum age checked against photo ID.
          registration { restrictions { age { minimumAge checkedAtDoor } } }
          business {
            id
            taxAddedAtCheckout
            localization { currency timezone }
            # The Share sheet's link card: in the business's brand tokens,
            # as the og-image worker draws it. (Its `defaultLocale` is staff
            # only, so the card is set in the reader's language, as the
            # web's is.)
            name
            handle
            brand {
              icon { cardUrl: url(width: 160) }
              theming { name value }
            }
            # Test mode that clears its bookings a week on: the booked
            # card's "Test booking" step.
            stripe { testRecordClearing }
          }
        }
        location {
          id
          name
          address
          # The link card's venue line: "Studio · Ottawa, ON".
          addressCity
          addressRegion
          latitude
          longitude
        }
        staff {
          id
          role
          staffMember {
            id
            name { full }
            initials
            pronouns
            bio
            profileImage { url(width: 96) thumbhash }
            sessions(starting: { upcoming: true }, first: 5) {
              nodes {
                id
                name
                startAt
                endAt
                activity { id name }
              }
            }
          }
        }
        myBooking {
          id
          admissions
          status
          waitlistPosition
          offeredAt
          confirmationCode
          createdAt
          url { go }
          cancellationPreview {
            refundAmount
            penaltyAmount
            billedFeeAmount
            forfeitedCredits
            withinWindow
            restoredCredits
            refundBreakdown { amount source card { brand last4 } giftCardCode }
          }
          # What paid for the place, for the money row in place of the list
          # price: the pass or membership a line was settled with, and every
          # order's money, what it still owes and what came back — this
          # booking's own share of it on a basket of classes.
          paidAmount
          refundedAmount
          items { id fundedBy { id kind product { id name featuredImage { id url } } } }
          # The receipt the booked page opens beside what was paid, and the
          # bill its Payment details sheet draws (the web's
          # `AccountBookingBill`).
          purchase {
            id
            status
            total
            balanceDue
            fundings { id source amount }
            cards { id brand last4 wallet amount }
            refunds { id amount }
            receipt { url }
            ...SessionDetailBookingBill
          }
          laterPurchases {
            id
            status
            total
            balanceDue
            fundings { id source amount }
            cards { id brand last4 wallet amount }
            refunds { id amount }
            receipt { url }
            ...SessionDetailBookingBill
          }
        }
        # The places the viewer booked for somebody else, each its own
        # booking and order: the booked card's guest steps, their spots on
        # the map and their receipts.
        myGuestBookings {
          id
          status
          createdAt
          confirmationCode
          participant { id name avatar { url thumbhash } }
          spot { id label }
          paidAmount
          refundedAmount
          items { id fundedBy { id kind product { id name featuredImage { id url } } } }
          purchase {
            id
            status
            total
            balanceDue
            fundings { id source amount }
            cards { id brand last4 wallet amount }
            refunds { id amount }
            receipt { url }
          }
        }
        myWaitlistBooking {
          id
          admissions
          status
          waitlistPosition
          offeredAt
          confirmationCode
          createdAt
          url { go }
          cancellationPreview {
            refundAmount
            penaltyAmount
            billedFeeAmount
            forfeitedCredits
            withinWindow
            restoredCredits
            refundBreakdown { amount source card { brand last4 } giftCardCode }
          }
          items { id fundedBy { id kind } }
          purchase { id total }
        }
        paymentResolution {
          covered
          cost: price
          # The price row's "Passes available", when no option of the
          # viewer's can say it (signed out).
          passesForSale
          options {
            __typename
            ... on MembershipPaymentOption {
              entitlement {
                id
                creditsRemaining
              }
              membership {
                id
                name
                sessionCount
              }
            }
            ... on MembershipGuestPassPaymentOption {
              entitlement {
                id
                guestCreditsRemaining
              }
              membership {
                id
                name
              }
            }
            ... on PassPaymentOption {
              entitlement {
                id
                creditsRemaining
              }
              pass {
                id
                name
                sessionCount
              }
            }
            ... on CardPaymentOption {
              stripePublishableKey
            }
          }
        }
      }
    }

    # What a booking's order was made of, for the booked page's bill: each
    # line before its fee, the fees, what came off, each tax by name, the tip
    # and donation, to the total.
    fragment SessionDetailBookingBill on Purchase {
      discountTotal
      taxTotal
      tipTotal
      donationTotal
      taxBreakdown { jurisdiction amount ratePartsPerMillion }
      items {
        id
        name
        quantity
        unitAmount
        feeAmount
        feeName
        entitlementCreditAmount
        price { id quantityStep }
        # An order for several dates bills them all; the page draws no bill then.
        session { id }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let id: String
    }

    struct Data: Decodable, Sendable {
        struct Session: Decodable, Sendable {
            struct Activity: Decodable, Sendable {
                struct Tier: Decodable, Sendable { let priceCents: Int }
                /// The age requirement's door check, for the door age rule.
                struct Registration: Decodable, Sendable {
                    struct Restrictions: Decodable, Sendable {
                        struct Age: Decodable, Sendable {
                            let minimumAge: Int?
                            /// Optional so an answer without it still decodes.
                            let checkedAtDoor: Bool?
                        }
                        let age: Age?
                    }
                    let restrictions: Restrictions?
                }
                struct Business: Decodable, Sendable {
                    struct Localization: Decodable, Sendable { let currency: String; let timezone: String? }
                    /// The brand tokens the link card is themed from.
                    struct Brand: Decodable, Sendable {
                        struct Icon: Decodable, Sendable { let cardUrl: String? }
                        struct Token: Decodable, Sendable { let name: String; let value: String }
                        let icon: Icon?
                        let theming: [Token]?
                    }
                    let taxAddedAtCheckout: Bool
                    let localization: Localization?
                    /// Optional so an older cached answer still decodes.
                    var name: String? = nil
                    var handle: String? = nil
                    var brand: Brand? = nil
                    struct Stripe: Decodable, Sendable {
                        /// `BusinessTestRecordClearing`: `cleared`, `kept` or `deleted`.
                        let testRecordClearing: String?
                    }
                    /// Optional so an older cached answer still decodes.
                    var stripe: Stripe? = nil
                }
                struct ActivityURL: Decodable, Sendable { let go: String? }
                struct CoverImage: Decodable, Sendable {
                    let url: String?
                    let thumbhash: String?
                    /// Optional so an older cached answer still decodes.
                    var width: Int? = nil
                    var height: Int? = nil
                }
                /// Portrait key art, for the link card and a show's band.
                struct PosterImage: Decodable, Sendable {
                    let width: Int?
                    let height: Int?
                    /// Optional so an older cached answer still decodes.
                    var thumbhash: String? = nil
                    /// The band's copy. Optional so an older cached answer
                    /// still decodes.
                    var bandUrl: String? = nil
                    let cardUrl: String?
                }
                let id: ID
                let name: String
                /// Optional so an answer without them still decodes: what
                /// the links group offers.
                let type: String?
                /// Optional so an older answer still decodes.
                var structure: String? = nil
                let isRecurring: Bool?
                let url: ActivityURL?
                let showtimeCount: Int?
                let description: String?
                /// Optional so an answer without it still decodes.
                let coverImage: CoverImage?
                var posterImage: PosterImage? = nil
                let price: Int?
                let individualRegistrationPriceTiers: [Tier]?
                let business: Business?
                /// Optional so an answer without it still decodes.
                let registration: Registration?
            }
            struct Price: Decodable, Sendable {
                let selection: String
                let onSale: Bool
                let amount: Int
                let effectiveAmount: Int
                /// How many are bought at a time; absent on an older selection.
                let quantityStep: Int?
            }
            struct Location: Decodable, Sendable {
                let id: ID
                let name: String
                let address: String
                var addressCity: String? = nil
                var addressRegion: String? = nil
                let latitude: Double?
                let longitude: Double?
            }
            struct Staff: Decodable, Sendable {
                struct Member: Decodable, Sendable {
                    struct ProfileImage: Decodable, Sendable {
                        let url: String?
                        let thumbhash: String?
                    }
                    struct StaffSession: Decodable, Sendable {
                        struct Activity: Decodable, Sendable {
                            let id: ID
                            let name: String
                        }
                        let id: ID
                        let name: String?
                        let startAt: DateTime?
                        let endAt: DateTime?
                        let activity: Activity?
                    }
                    let id: ID
                    let name: PersonNameData
                    let initials: String?
                    let pronouns: String?
                    let bio: String?
                    let profileImage: ProfileImage?
                    let sessions: GraphQLConnection<StaffSession>
                }
                let id: ID
                let role: String
                let staffMember: Member
            }
            struct MyBooking: Decodable, Sendable {
                let id: ID
                let admissions: Int?
                let status: String
                let waitlistPosition: Int?
                let offeredAt: DateTime?
                /// Optional so an answer without it still decodes.
                var confirmationCode: String? = nil
                let createdAt: DateTime?
                let url: URLResource?
                let cancellationPreview: CancellationPreviewData?
                /// This booking's own money paid and refunded: on a basket
                /// of classes, its lines' share, not the whole order's.
                /// Optional: the waitlist booking doesn't ask.
                var paidAmount: Int? = nil
                var refundedAmount: Int? = nil
                let items: [BookingItem]
                let purchase: Purchase?
                /// Places a party added and paid for later; absent on the waitlist booking.
                var laterPurchases: [Purchase]? = nil

                struct CancellationPreviewData: Decodable, Sendable {
                    struct Refund: Decodable, Sendable {
                        struct Card: Decodable, Sendable { let brand: String?; let last4: String? }
                        let amount: Int
                        let source: String
                        /// Which card or gift card it goes back to, so two
                        /// charges to one card read as one refund.
                        var card: Card? = nil
                        var giftCardCode: String? = nil
                    }
                    /// The preview Cancel's refund line reads: one source per
                    /// place the money goes back to, so two charges to one
                    /// card read as one refund, not a split.
                    var model: CancellationPreview {
                        CancellationPreview(
                            refundAmount: refundAmount,
                            penaltyAmount: penaltyAmount,
                            billedFeeAmount: billedFeeAmount,
                            forfeitedCredits: forfeitedCredits,
                            withinWindow: withinWindow,
                            restoredCredits: restoredCredits,
                            restoresGiftCard: refundBreakdown.contains { $0.source == "giftCard" && $0.amount > 0 },
                            refundSources: CancellationPreview.refundSources(of: refundBreakdown.map {
                                .init(amount: $0.amount, source: $0.source, cardBrand: $0.card?.brand, cardLast4: $0.card?.last4, giftCardCode: $0.giftCardCode)
                            })
                        )
                    }
                    let refundAmount: Int
                    let penaltyAmount: Int
                    let billedFeeAmount: Int
                    let forfeitedCredits: Int
                    let withinWindow: Bool
                    let restoredCredits: Int
                    let refundBreakdown: [Refund]
                }
                struct BookingItem: Decodable, Sendable {
                    struct FundedBy: Decodable, Sendable {
                        struct Product: Decodable, Sendable {
                            struct Image: Decodable, Sendable { let url: String? }
                            let name: String?
                            /// The pass's own artwork, for the payment card's
                            /// tile. Optional: the waitlist booking doesn't ask.
                            var featuredImage: Image? = nil
                        }
                        let id: ID
                        let kind: String
                        /// Optional: the waitlist booking doesn't ask.
                        var product: Product? = nil
                    }
                    let id: ID
                    let fundedBy: FundedBy?
                }
                /// The money fields are optional: the waitlist booking asks
                /// only for the total.
                struct Purchase: Decodable, Sendable {
                    struct Funding: Decodable, Sendable { let source: String; let amount: Int }
                    struct Refund: Decodable, Sendable { let amount: Int }
                    /// A card that paid toward the order (`Purchase.cards`).
                    struct Card: Decodable, Sendable {
                        let brand: String
                        let last4: String
                        let wallet: String?
                        let amount: Int
                    }
                    let id: ID
                    let total: Int
                    var balanceDue: Int? = nil
                    var fundings: [Funding]? = nil
                    var cards: [Card]? = nil
                    var refunds: [Refund]? = nil
                    var status: String? = nil
                    var receipt: Receipt? = nil
                    struct Receipt: Decodable, Sendable { let url: String }
                    /// The bill (`SessionDetailBookingBill`); absent from
                    /// the waitlist booking and older caches.
                    var discountTotal: Int? = nil
                    var taxTotal: Int? = nil
                    var tipTotal: Int? = nil
                    var donationTotal: Int? = nil
                    var taxBreakdown: [TaxLine]? = nil
                    var items: [Item]? = nil
                    struct TaxLine: Decodable, Sendable {
                        let jurisdiction: String
                        let amount: Int
                        let ratePartsPerMillion: Int
                    }
                    struct Item: Decodable, Sendable {
                        struct Price: Decodable, Sendable { let quantityStep: Int? }
                        struct Session: Decodable, Sendable { let id: ID }
                        let id: ID
                        let name: String
                        let quantity: Int
                        let unitAmount: Int
                        let feeAmount: Int
                        let feeName: String?
                        let entitlementCreditAmount: Int
                        let price: Price?
                        let session: Session?
                    }
                }
            }
            /// A place the viewer booked for somebody else.
            struct GuestBooking: Decodable, Sendable {
                struct Participant: Decodable, Sendable {
                    struct Avatar: Decodable, Sendable { let url: String?; let thumbhash: String? }
                    let id: ID
                    let name: String?
                    let avatar: Avatar?
                }
                struct Spot: Decodable, Sendable { let id: ID; let label: String }
                let id: ID
                let status: String
                let createdAt: DateTime?
                var confirmationCode: String? = nil
                let participant: Participant?
                let spot: Spot?
                /// The place's own money, not the whole order's.
                var paidAmount: Int? = nil
                var refundedAmount: Int? = nil
                let items: [MyBooking.BookingItem]
                let purchase: MyBooking.Purchase?
            }
            /// The session's league fixture, when it is one: both sides drawn.
            struct Match: Decodable, Sendable {
                struct Competitor: Decodable, Sendable { let id: ID }
                let homeCompetitor: Competitor?
                let awayCompetitor: Competitor?

                var isTwoSided: Bool { homeCompetitor != nil && awayCompetitor != nil }
            }

            struct Calendar: Decodable, Sendable {
                let url: String?
                let googleUrl: String?
            }
            struct Registration: Decodable, Sendable {
                struct Waitlist: Decodable, Sendable { let enabled: Bool }
                let waitlist: Waitlist
            }
            struct PaymentResolution: Decodable, Sendable {
                let covered: Bool
                let cost: Int
                /// Whether a pass is for sale here (absent from older caches).
                var passesForSale: Bool? = nil
                let options: [PaymentOptionData]

                /// The viewer's own pass or membership that pays, first in
                /// the server's order, for the price row's "Use your …".
                var credit: SessionPaymentCredit? {
                    options.lazy.compactMap { option -> SessionPaymentCredit? in
                        switch option.typename {
                        case .pass, .membership:
                            return SessionPaymentCredit(
                                name: option.pass?.name ?? option.membership?.name,
                                remaining: option.entitlement?.creditsRemaining,
                                isMembership: option.typename == .membership
                            )
                        default:
                            return nil
                        }
                    }.first
                }

                /// A pass to buy here: said by the server, or offered to buy.
                var sellsPasses: Bool {
                    (passesForSale ?? false) || options.contains { $0.typename == .buyPass }
                }
            }
            let id: ID
            let name: String?
            let status: String
            let startAt: DateTime?
            let endAt: DateTime?
            let cost: Int
            let prices: [Price]?
            let url: URLResource
            let registrationCount: Int
            let waitlistCount: Int
            let activity: Activity?
            let location: Location?
            let staff: [Staff]
            /// Until when cancelling is free; nil when the policy has no window.
            var freeCancellationUntil: DateTime? = nil
            let myBooking: MyBooking?
            /// A queued or offered place, which `myBooking` leaves out.
            let myWaitlistBooking: MyBooking?
            /// Optional so an older cached answer still decodes.
            var myGuestBookings: [GuestBooking]? = nil
            let paymentResolution: PaymentResolution?
            let availability: String?
            let metadata: [Lineup.Artist.MetadataEntry]?
            /// Optional so an older cached answer still decodes.
            var playlist: Playlist? = nil
            let lineup: Lineup?
            let calendar: Calendar?
            let match: Match?
            let registration: Registration
            struct Playlist: Decodable, Sendable {
                let service: String
                let url: String
            }
        }
        let session: Session?
    }

    let variables: Variables
}

/// Accepts an offered place. Re-enters checkout for whatever is owed, so the
/// result is a `CheckoutResult` exactly as `checkout`'s is — the existing
/// waitlisted booking is confirmed rather than a second one inserted beside it.
///
/// The operation name is frozen at `AcceptWaitlistOffer`: `acceptBookingOffer`
/// mints a PaymentIntent, so the name has to stay in `CHECKOUT_OPERATION_NAMES`.
struct AcceptWaitlistOfferMutation: GraphQLOperation {
    static let operationName = "AcceptWaitlistOffer"
    static let document = """
    mutation AcceptWaitlistOffer($booking: ID!, $ageRuleAccepted: Boolean) {
      acceptBookingOffer(booking: $booking, ageRuleAccepted: $ageRuleAccepted) {
        purchase {
          id
          status
          bookings { id status waitlistPosition }
        }
        checkoutSession { clientSecret paymentId stripeAccountId }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let booking: ID
        /// The buyer's confirmation of the door age rule, when the session has one.
        let ageRuleAccepted: Bool?
    }

    struct Data: Decodable, Sendable {
        let acceptBookingOffer: CheckoutResultData
    }

    let variables: Variables
}

struct PaymentOptionData: Decodable, Sendable {
    enum Kind: String, Decodable, Sendable {
        case membership = "MembershipPaymentOption"
        case membershipGuestPass = "MembershipGuestPassPaymentOption"
        case pass = "PassPaymentOption"
        case giftCard = "GiftCardPaymentOption"
        case buyPass = "BuyPassPaymentOption"
        case card = "CardPaymentOption"
    }

    /// The commerce twin of the option's legacy `purchase`: the same pass or
    /// membership stated as something the participant owns and can spend, which
    /// is what `checkout` settles a line with. Null when no twin exists, in
    /// which case the option is not offered natively.
    struct Entitlement: Decodable, Sendable {
        let id: ID
        let creditsRemaining: Int?
        let guestCreditsRemaining: Int?
    }

    struct Product: Decodable, Sendable {
        let id: ID
        let name: String?
        let sessionCount: Int?
    }

    let typename: Kind
    let entitlement: Entitlement?
    let membership: Product?
    let pass: Product?
    /// Set on `CardPaymentOption` only: the business-mode key a checkout for
    /// this session confirms with.
    let stripePublishableKey: String?

    private enum CodingKeys: String, CodingKey {
        case typename = "__typename"
        case entitlement
        case membership
        case pass
        case stripePublishableKey
    }
}


/// Decoded wrapper for the `ResourceUrl` object returned on `session.url`.
/// Only the public `go` URL is needed for the Safari fallback; the
/// `business` (admin) URL is intentionally ignored on the consumer surface.
struct URLResource: Decodable, Sendable {
    let go: String
}


/// `PersonName` — a staff member's or user's name. Only `full` is public, and
/// only `full` is ever rendered natively.
/// `PersonName { full }` — only `full` is public.
public struct PersonNameData: Decodable, Sendable, Hashable {
    public let full: String
}
#endif

import Foundation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

/// This module's strings — the one accessor every area uses. The shared
/// screens can't read the host app's catalog, so the package carries its own:
/// `Localizable.xcstrings` for the original screens, and one table per area
/// that has grown its own copy (`Account.xcstrings`, `Leagues.xcstrings`…),
/// so an area never churns another's catalog. See AGENTS.md → Localization.
enum L10n {
    /// The module's string tables, one per `Resources/<Name>.xcstrings`.
    enum Table: String {
        case localizable = "Localizable"
        case about = "About"
        case admission = "Admission"
        case account = "Account"
        case bookings = "Bookings"
        case challenges = "Challenges"
        case codes = "Codes"
        case commerce = "Commerce"
        case discovery = "Discovery"
        case leagues = "Leagues"
        case migration = "Migration"
        case products = "Products"
        case reviews = "Reviews"
        case schedule = "Schedule"
    }

    /// A literal key: `L10n.string("team.players \(count)")` keeps the
    /// interpolation as a format argument, so plurals and placeholders work.
    static func string(_ key: String.LocalizationValue, table: Table = .localizable) -> String {
        String(localized: key, table: table.rawValue, bundle: .module)
    }

    /// A key chosen at runtime (`"family.role.\(role)"`, a looked-up name).
    static func string(forKey key: String, table: Table = .localizable) -> String {
        string(String.LocalizationValue(key), table: table)
    }

    /// A key whose value carries `%@` / `%lld` placeholders, filled in order.
    static func format(_ key: String.LocalizationValue, table: Table = .localizable, _ arguments: any CVarArg...) -> String {
        String(format: string(key, table: table), locale: .current, arguments: arguments)
    }

    /// The language the module's strings resolve in, with the person's region,
    /// for the formatters that build a string around them (a list of names).
    static var locale: Locale { .strings(of: .module) }

    /// People's names as one list in the module's language: "Noor Haddad",
    /// "Noor Haddad and Priya Anand". The web's `formatList` over staff names.
    static func names(
        _ names: [String],
        width: ListFormatStyle<StringStyle, [String]>.Width = .standard,
        locale: Locale = L10n.locale
    ) -> String {
        names.listedNames(width: width, locale: locale)
    }

    /// "1 player" / "7 players".
    static func players(_ count: Int) -> String {
        string("team.players \(count)")
    }

    /// "1 team" / "4 teams".
    static func teams(_ count: Int) -> String {
        string("league.division.teams \(count)")
    }
}

/// `OperationError { field message }` from a mutation payload, with
/// `formattedMessage` where a document selects it.
public struct OperationErrorData: Decodable, Sendable, Hashable {
    public let field: [String]?
    public let message: String
    /// `message` with an inline Markdown link to the way out, when the server
    /// has one to offer. Only documents that select it carry it.
    public var formattedMessage: String? = nil
}

extension OperationErrorData {
    private enum CodingKeys: String, CodingKey { case field, message, formattedMessage }

    /// `field` is the schema's `JSONPath` string, read as its segments.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            field: try container.decodeJSONPathIfPresent(forKey: .field),
            message: try container.decode(String.self, forKey: .message),
            formattedMessage: try container.decodeIfPresent(String.self, forKey: .formattedMessage))
    }

    /// A league division turned the entry away — full, closed, or not taking
    /// this kind of entry — and the server found another of the league's
    /// divisions that could still take it: its formatted message links to the
    /// league's division list ("[Pick a different one](sessions://activity/…?view=divisions)").
    public var offersOtherDivisions: Bool {
        guard let formattedMessage else { return false }
        return formattedMessage.contains("sessions://activity/") && formattedMessage.contains("view=divisions")
    }
}

public extension Array where Element == OperationErrorData {
    var combinedMessage: String? {
        isEmpty ? nil : map(\.message).joined(separator: "\n")
    }
}

extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// `{ purchase { id } checkoutSession { clientSecret } errors }` — the part of
/// a `CheckoutResult` the mint-then-complete dance needs. Each flow selects
/// more for its own confirmation, and decodes that separately.
protocol CheckoutPayload: Decodable, Sendable {
    var purchaseId: ID? { get }
    var clientSecret: String? { get }
    /// The connected account the intent was minted on.
    var stripeAccountId: String? { get }
    var errors: [OperationErrorData] { get }
    /// On a `notEnoughPlaces` refusal, the most places the buyer could have
    /// instead (0 when sold out); nil for any other answer. Only the session
    /// checkout selects it.
    var placesRefusal: Int? { get }
}

extension CheckoutPayload {
    var placesRefusal: Int? { nil }
}

/// A `CompletePurchaseResult`.
protocol CompletionPayload: Decodable, Sendable {
    var purchaseId: ID? { get }
    var errors: [OperationErrorData] { get }
}

/// The outcome of a checkout the buyer started.
enum CheckoutOutcome<Purchase: Sendable>: Sendable {
    /// Nothing is owed any more; `purchase` is the fulfilled order.
    case completed(Purchase)
    /// The buyer closed the payment sheet. The order stays pending and the form
    /// stays up so they can try again.
    case canceled
    case failed(String)
    /// The card was charged but fulfilment failed. Retrying must only run
    /// `completePurchase` for this purchase — minting again would charge twice.
    case paidButIncomplete(ID, String)
}

/// Runs a checkout end to end: mint the order, present Stripe when money is
/// owed, then fulfil it with `completePurchase`.
///
/// Both documents' operation names are the caller's, and both must be in
/// the server's `CHECKOUT_OPERATION_NAMES`: the
/// raised execution budget is keyed on the name a client sends, and the second
/// half runs after the card is charged.
@MainActor
enum CheckoutRunner {
    static func run<Mint: GraphQLOperation, Complete: GraphQLOperation>(
        host: VerticalsHost,
        /// The business-mode key carried on what is being bought.
        publishableKey: String?,
        /// A purchase already paid for whose fulfilment failed: only complete it.
        paidPurchase: ID? = nil,
        /// The test card the buyer chose, for a business in test mode.
        testCard: TestCard = .success,
        mint: Mint,
        mintPayload: (Mint.Data) -> some CheckoutPayload,
        complete: (ID) -> Complete,
        completePayload: (Complete.Data) -> some CompletionPayload,
        /// Called once the order exists, before any payment is asked for.
        onMinted: () -> Void = {},
        /// Called when the order was refused because the places went, before
        /// any charge, with how many the buyer could have instead. The
        /// outcome is still `.failed`, with the server's sentence.
        onPlacesRefused: (Int) -> Void = { _ in },
        /// Called with the errors the order was refused with, before the
        /// outcome turns `.failed`, so a caller can mark the field they name.
        onRefused: ([OperationErrorData]) -> Void = { _ in }
    ) async -> CheckoutOutcome<ID> {
        if let paidPurchase {
            return await fulfil(paidPurchase, host: host, complete: complete, completePayload: completePayload)
        }
        do {
            let minted = mintPayload(try await host.client.run(mint))
            if let placesLeft = minted.placesRefusal {
                onPlacesRefused(placesLeft)
            }
            if let message = minted.errors.combinedMessage {
                onRefused(minted.errors)
                return .failed(message)
            }
            guard let purchase = minted.purchaseId else {
                return .failed(L10n.string("checkout.error.generic"))
            }
            onMinted()
            // A free or fully credit-funded basket comes back already complete.
            guard let clientSecret = minted.clientSecret else {
                return .completed(purchase)
            }
            guard let publishableKey = publishableKey?.nilIfBlank else {
                return .failed(L10n.string("checkout.error.noKey"))
            }
            switch await host.presentPayment(PaymentRequest(
                clientSecret: clientSecret,
                publishableKey: publishableKey,
                stripeAccountId: minted.stripeAccountId,
                testCard: testCard
            )) {
            case .canceled:
                return .canceled
            case .failed(let message):
                return .failed(message)
            case .completed:
                break
            }
            return await fulfil(purchase, host: host, complete: complete, completePayload: completePayload)
        } catch {
            return .failed(error.userFacingMessage)
        }
    }

    private static func fulfil<Complete: GraphQLOperation>(
        _ purchase: ID,
        host: VerticalsHost,
        complete: (ID) -> Complete,
        completePayload: (Complete.Data) -> some CompletionPayload
    ) async -> CheckoutOutcome<ID> {
        do {
            let completed = completePayload(try await host.client.run(complete(purchase)))
            if let message = completed.errors.combinedMessage {
                return .paidButIncomplete(purchase, message)
            }
            return .completed(completed.purchaseId ?? purchase)
        } catch {
            return .paidButIncomplete(purchase, error.userFacingMessage)
        }
    }
}

extension Error {
    var userFacingMessage: String {
        if let clientError = self as? GraphQLClientError,
           case .graphQLErrors(let errors) = clientError,
           let first = errors.first {
            return first.message
        }
        return L10n.string("checkout.error.generic")
    }
}

// MARK: - Shared inputs

/// `CheckoutInput`. Each flow sends one item; the field is a list because an
/// order can carry several.
struct CheckoutInput: Encodable, Sendable {
    let items: [CheckoutItemInput]
    var formData: [RegistrationDataInput]? = nil
    var discountCode: String? = nil
    var giftCardCode: String? = nil
    var tipAmount: Int? = nil
    /// An optional gift to the business, in cents. Only the session checkout
    /// declares it; nil everywhere else.
    var donationAmount: Int? = nil
    /// The quote the buyer was shown, handed back so they're charged the tax
    /// they read rather than a freshly computed figure.
    var taxCalculationId: String? = nil
    /// A signed-out buyer at a business that takes guests (`BuyerInput`).
    /// Absent for a signed-in viewer; the server ignores it for one anyway.
    var buyer: BuyerInput? = nil
    /// The buyer's yes to a membership's renewals. The server refuses a basket
    /// holding a priced membership without it; nil for anything else.
    var recurringConsentAccepted: Bool? = nil
    /// Admissions from the waiting room of a high-demand session. Only the
    /// session checkout declares it.
    var admissionTokens: [String]? = nil
    /// The buyer's yes to a session's door age rule (a minimum age its
    /// activity checks at the door). The server refuses a basket holding such a session
    /// without it; nil for anything else. Only the session checkout declares it.
    var ageRuleAccepted: Bool? = nil
    /// Where the buyer came from (`AttributionStore`). Only the `checkout`
    /// documents declare it, never a preview; nil when nothing is stored.
    var attribution: AttributionInput? = nil
}

/// `BuyerInput`: who a guest checkout is for, and the bot-challenge token
/// proving a person asked for it.
public struct BuyerInput: Encodable, Sendable, Equatable {
    public let email: String
    public var name: String? = nil
    /// Ignored by the server (deprecated): the confirmation offers a guest
    /// their account instead (`GuestAccountOffer`). Still part of
    /// `BuyerInput`, so older apps keep working.
    public var createAccount: Bool? = true
    public var botChallengeToken: String? = nil

    public init(email: String, name: String? = nil, createAccount: Bool? = true, botChallengeToken: String? = nil) {
        self.email = email
        self.name = name
        self.createAccount = createAccount
        self.botChallengeToken = botChallengeToken
    }
}

/// `@oneOf`: an unused branch must be absent rather than null, which Swift's
/// synthesized encoding (it omits nil optionals) keeps true.
struct CheckoutItemInput: Encodable, Sendable {
    var entry: LeagueEntryInput? = nil
    var appointment: AppointmentItemInput? = nil
    var session: SessionItemInput? = nil
    var product: ProductItemInput? = nil
}

/// Admission to one session: ticket-type quantities (the party size) and,
/// on a seat map, the held seat with the key that holds it.
struct SessionItemInput: Encodable, Sendable {
    let id: ID
    var prices: [PriceQuantityInput]? = nil
    var participant: ParticipantInput? = .myself
    var spots: [ID]? = nil
    var spotHolderKey: String? = nil
    var useEntitlement: ID? = nil
}

struct PriceQuantityInput: Encodable, Sendable, Hashable {
    let price: ID
    let quantity: Int
    /// The reserved seats sold at this price — `quantity` of them — at a
    /// session selling against a seat map. Left out otherwise.
    var spots: [ID]? = nil
}

/// A booked time. No end: the server derives the length from the services
/// (or the activity's minimum increments).
struct AppointmentItemInput: Encodable, Sendable {
    let activity: ID
    let startAt: DateTime
    var participant: ParticipantSelfInput? = ParticipantSelfInput()
    var services: [ID]? = nil
    var staffMember: ID? = nil
    var useEntitlement: ID? = nil
}

/// `ParticipantSelectionInput`, always the buyer on the native surfaces.
struct ParticipantSelfInput: Encodable, Sendable {
    var isSelf = true

    enum CodingKeys: String, CodingKey { case isSelf = "self" }
}

/// `ParticipantSelectionInput`, a `@oneOf`: exactly one branch is sent.
struct ParticipantInput: Encodable, Sendable, Equatable {
    struct Guest: Encodable, Sendable, Equatable {
        var name: String?
        var email: String?
    }

    var isSelf: Bool?
    var familyMember: ID?
    var guest: Guest?

    static let myself = ParticipantInput(isSelf: true)

    enum CodingKeys: String, CodingKey {
        case isSelf = "self"
        case familyMember, guest
    }
}

struct LeagueEntryInput: Encodable, Sendable {
    let division: ID
    var team: TeamEntryInput? = nil
    var individual: Bool? = nil
}

struct TeamEntryInput: Encodable, Sendable {
    let id: ID
}

/// One `formData` answer.
struct RegistrationDataInput: Encodable, Sendable, Hashable {
    let key: String
    let value: String
}

/// "Unlimited · 3 left", or "10-class pack · uses 3 of 10 left" when the
/// booking spends more than one credit.
/// What a pass or membership holds for this booking, on its own: "3 left",
/// "uses 3 of 10 left", or nil for an unlimited membership.
func creditBalance(_ option: BookingCreditOption, units: Int = 1) -> String? {
    guard let remaining = option.creditsRemaining else { return nil }
    let spent = option.credits(for: units)
    return spent > 1
        ? L10n.string("booking.credits.uses \(spent) \(remaining)")
        : L10n.string("booking.credits \(remaining)")
}

/// The order summary's line under a counted pass or membership, in the
/// web's words (`usesCreditDetail`): what the booking spends and what is
/// left once it has — "Uses 2 credits · 8 left after", or "Uses your last
/// credit". A membership counts guest passes. `nil` when nothing is counted.
func creditSummaryDetail(_ option: BookingCreditOption, units: Int = 1) -> String? {
    guard let remaining = option.creditsRemaining, remaining > 0 else { return nil }
    let used = option.credits(for: units)
    guard used > 0 else { return nil }
    let guestPasses = option.kind == .membership
    if remaining <= used {
        return guestPasses
            ? L10n.string("booking.summary.usesLastGuestPasses \(used)")
            : L10n.string("booking.summary.usesLastCredits \(used)")
    }
    return guestPasses
        ? L10n.string("booking.summary.usesGuestPasses \(used) \(remaining - used)")
        : L10n.string("booking.summary.usesCredits \(used) \(remaining - used)")
}

func creditLabel(_ option: BookingCreditOption, units: Int = 1) -> String {
    guard let remaining = option.creditsRemaining else { return option.name }
    let spent = option.credits(for: units)
    let balance = spent > 1
        ? L10n.string("booking.credits.uses \(spent) \(remaining)")
        : L10n.string("booking.credits \(remaining)")
    return "\(option.name) · \(balance)"
}

/// Server messages in a GraphQL `errors` array are written for people, so a
/// failure toast may show the first one; transport and decoding failures stay
/// technical and show nothing.
extension GraphQLClientError: UserFacingMessage {
    public var userFacingMessage: String? {
        if case .graphQLErrors(let errors) = self { return errors.first?.message }
        return nil
    }
}

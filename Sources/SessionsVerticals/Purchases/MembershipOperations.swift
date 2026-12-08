import Foundation
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

/// Schedules a membership to cancel at the end of the current billing period.
/// `$purchase` names the membership's `Entitlement`.
struct CancelMembershipSubscriptionMutation: GraphQLOperation {
    static let operationName = "CancelMembershipSubscription"
    static let document = """
    mutation CancelMembershipSubscription($purchase: EntityRef!, $reason: String) {
      cancelMembershipSubscription(purchase: $purchase, reason: $reason) {
        entitlement { id status subscription { cancelsAt } }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let purchase: EntityRef
        let reason: String?
    }

    struct Data: Decodable, Sendable {
        let cancelMembershipSubscription: MembershipPayload
    }

    let variables: Variables
}

/// Undoes a pending end-of-period membership cancellation.
struct ResumeMembershipSubscriptionMutation: GraphQLOperation {
    static let operationName = "ResumeMembershipSubscription"
    static let document = """
    mutation ResumeMembershipSubscription($purchase: EntityRef!) {
      resumeMembershipSubscription(purchase: $purchase) {
        entitlement { id status subscription { cancelsAt } }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let purchase: EntityRef
    }

    struct Data: Decodable, Sendable {
        let resumeMembershipSubscription: MembershipPayload
    }

    let variables: Variables
}

/// `{ entitlement { id status subscription { cancelsAt } } errors }`.
struct MembershipPayload: Decodable, Sendable {
    struct Entitlement: Decodable, Sendable {
        struct Subscription: Decodable, Sendable { let cancelsAt: DateTime? }
        let id: ID
        let status: String
        let subscription: Subscription?
    }
    let entitlement: Entitlement?
    let errors: [OperationErrorData]
}

/// Mints a SetupIntent on the business's connected account so the member can
/// replace the card their membership renews on. The payload carries the
/// account and the business-mode key, which nothing on the account screen
/// knows.
///
/// The web's `prepareSubscriptionBillingUpdate` is a different flow — it pays
/// the open invoice of a membership in billing trouble — and hands back
/// neither the account nor the key a native payment sheet needs, so the native
/// apps keep this SetupIntent swap.
struct PrepareSubscriptionCardUpdateMutation: GraphQLOperation {
    static let operationName = "PrepareSubscriptionCardUpdate"
    static let document = """
    mutation PrepareSubscriptionCardUpdate($purchase: EntityRef!) {
      prepareSubscriptionCardUpdate(purchase: $purchase) {
        cardUpdate { id clientSecret stripeAccountId publishableKey }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let purchase: EntityRef
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct CardUpdate: Decodable, Sendable {
                let id: ID
                let clientSecret: String
                let stripeAccountId: String
                let publishableKey: String
            }
            let cardUpdate: CardUpdate?
            let errors: [OperationErrorData]
        }
        let prepareSubscriptionCardUpdate: Payload
    }

    let variables: Variables
}

/// Installs the card the member just confirmed as the one the membership
/// renews on. Until this lands the subscription still charges the old card.
struct CompleteSubscriptionCardUpdateMutation: GraphQLOperation {
    static let operationName = "CompleteSubscriptionCardUpdate"
    static let document = """
    mutation CompleteSubscriptionCardUpdate($purchase: EntityRef!, $setupIntent: ID!) {
      completeSubscriptionCardUpdate(purchase: $purchase, setupIntent: $setupIntent) {
        entitlement {
          id
          status
          subscription { card { brand last4 } }
        }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let purchase: EntityRef
        let setupIntent: ID
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Entitlement: Decodable, Sendable {
                struct Subscription: Decodable, Sendable { let card: SubscriptionCard? }
                let id: ID
                let status: String
                let subscription: Subscription?
            }
            let entitlement: Entitlement?
            let errors: [OperationErrorData]
        }
        let completeSubscriptionCardUpdate: Payload
    }

    let variables: Variables
}

/// Cancels, resumes and re-cards one membership, keeping what each call
/// changed so the detail screen reflects it without waiting for a reload.
@MainActor
@Observable
public final class MembershipManageModel {
    public enum Action: Equatable { case cancel, resume, updateCard }

    public private(set) var working: Action?
    public private(set) var error: String?
    /// The pending cancellation date, once a cancel or resume has answered.
    public private(set) var cancelsAt: DateTime??
    /// The card `updateCard` installed, shown in place of the row's.
    public private(set) var installedCard: SubscriptionCard?

    private let host: VerticalsHost
    public let purchase: OwnedProduct

    public init(host: VerticalsHost, purchase: OwnedProduct) {
        self.host = host
        self.purchase = purchase
    }

    /// The cancellation in force: the last answer, else the row's.
    public var pendingCancellation: DateTime? {
        cancelsAt ?? purchase.cancellationAt
    }

    public var card: SubscriptionCard? { installedCard ?? purchase.card }

    /// Runs behind the confirmation sheet, which reports the outcome; throws
    /// the server's message so the failure toast can carry it.
    public func cancel() async throws {
        working = .cancel
        error = nil
        defer { working = nil }
        let payload = try await host.client.run(CancelMembershipSubscriptionMutation(
            variables: .init(purchase: EntityRef(id: purchase.id), reason: nil)
        )).cancelMembershipSubscription
        if let message = payload.errors.combinedMessage { throw UserFacingError(message) }
        cancelsAt = .some(payload.entitlement?.subscription?.cancelsAt ?? purchase.currentPeriodEnd ?? DateTime(.now))
    }

    public func resume() async -> Bool {
        await run(.resume) {
            let payload = try await self.host.client.run(ResumeMembershipSubscriptionMutation(
                variables: .init(purchase: EntityRef(id: self.purchase.id))
            )).resumeMembershipSubscription
            return try self.apply(payload)
        }
    }

    /// Swaps the card the membership renews on: mint a SetupIntent on the
    /// business's connected account, collect the card in Stripe's own sheet,
    /// then install it. Backing out of the sheet keeps the old card and is not
    /// an error.
    public func updateCard() async -> Bool {
        await run(.updateCard) {
            let prepared = try await self.host.client.run(PrepareSubscriptionCardUpdateMutation(
                variables: .init(purchase: EntityRef(id: self.purchase.id))
            )).prepareSubscriptionCardUpdate
            if let message = prepared.errors.combinedMessage { throw MembershipError(message: message) }
            guard let update = prepared.cardUpdate else {
                throw MembershipError(message: L10n.string("checkout.error.generic"))
            }
            switch await self.host.presentSetup(SetupRequest(
                clientSecret: update.clientSecret,
                publishableKey: update.publishableKey,
                stripeAccountId: update.stripeAccountId
            )) {
            case .completed:
                break
            case .canceled:
                return false
            case .failed(let message):
                throw MembershipError(message: message)
            }
            let completed = try await self.host.client.run(CompleteSubscriptionCardUpdateMutation(
                variables: .init(purchase: EntityRef(id: self.purchase.id), setupIntent: update.id)
            )).completeSubscriptionCardUpdate
            if let message = completed.errors.combinedMessage { throw MembershipError(message: message) }
            self.installedCard = completed.entitlement?.subscription?.card
            return true
        }
    }

    private func apply(_ payload: MembershipPayload) throws -> Bool {
        if let message = payload.errors.combinedMessage { throw MembershipError(message: message) }
        cancelsAt = .some(payload.entitlement?.subscription?.cancelsAt)
        return true
    }

    private func run(_ action: Action, _ body: @escaping @MainActor () async throws -> Bool) async -> Bool {
        working = action
        error = nil
        defer { working = nil }
        do {
            return try await body()
        } catch let failure as MembershipError {
            error = failure.message
        } catch {
            self.error = error.sessionsFriendlyMessage
        }
        return false
    }
}

private struct MembershipError: Error {
    let message: String
}

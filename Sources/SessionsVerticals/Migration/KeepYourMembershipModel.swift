import Foundation
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

/// A member's Keep your membership step at a studio moving to Sessions
/// (`/@<handle>/keep-your-membership`): the memberships that move, when
/// Sessions first charges each, and the card that will pay — the web's
/// `KeepYourMembershipPageModel`. Keeping the card that moved over is a
/// confirmation and nothing more: it is already on file at the studio. A
/// different card runs a SetupIntent on the studio's own Stripe account in
/// the native sheet, then `completeKeepYourMembershipCard` puts it on file.
@MainActor
@Observable
public final class KeepYourMembershipModel {
    /// What the step loaded: the studio, and the member's move there (nil
    /// when nothing on this account moves with it).
    public struct Loaded: Sendable, Equatable {
        public let businessId: ID
        public let businessName: String
        /// The studio's zone, which a first charge's day is read in.
        public let timeZone: TimeZone?
        /// The studio's currency, for a membership row that names none.
        public let currencyCode: String?
        public let move: KeepYourMembershipData?
    }

    /// Where the card step stands.
    public enum Step: Sendable, Equatable {
        /// The card that moved over, with Keep and Use a different card.
        case review
        /// They kept it; nothing else to do.
        case kept
        /// A new card is on file.
        case saved
    }

    /// What the card step leads with.
    public enum Lead: Sendable, Equatable {
        case keep
        case update
        case add
    }

    public let handle: String
    public private(set) var status: LoadStatus<Loaded> = .idle
    public private(set) var step: Step = .review
    /// Preparing the SetupIntent, in the sheet, or putting the card on file.
    public private(set) var isUpdating = false
    public private(set) var error: String?

    public init(handle: String) {
        self.handle = handle
    }

    public var loaded: Loaded? {
        if case .loaded(let value) = status { return value }
        return nil
    }

    public var lead: Lead {
        guard let card = loaded?.move?.card else { return .add }
        return card.refused ? .update : .keep
    }

    public var isDone: Bool { step != .review }

    public func load(host: VerticalsHost) async {
        status = .loading
        do {
            // A handle that names no studio is a broken link, not "nothing
            // moves": the error state, with Try again.
            guard let business = try await host.client.run(KeepYourMembershipBusinessQuery(
                variables: .init(handle: handle)
            )).business else {
                status = .failed("No business @\(handle)")
                return
            }
            let move = try await host.client.run(KeepYourMembershipQuery(
                variables: .init(business: business.id)
            )).keepYourMembership
            status = .loaded(Loaded(
                businessId: business.id,
                businessName: business.name,
                timeZone: business.localization?.timezone.flatMap(TimeZone.init(identifier:)),
                currencyCode: business.localization?.currency,
                move: move
            ))
        } catch where error.isCancellation {
            status = .idle
        } catch {
            status = .failed(error.sessionsFriendlyMessage)
        }
    }

    public func keepCard() {
        error = nil
        step = .kept
    }

    /// Opens Stripe's sheet against a SetupIntent on the studio's account,
    /// then puts the card on file. Backing out of the sheet keeps things as
    /// they were and is not an error. True once the new card is saved.
    public func useDifferentCard(host: VerticalsHost) async -> Bool {
        guard let loaded, !isUpdating else { return false }
        isUpdating = true
        error = nil
        defer { isUpdating = false }
        let prepared: PrepareKeepYourMembershipCardMutation.Data.Payload
        do {
            prepared = try await host.client.run(PrepareKeepYourMembershipCardMutation(
                variables: .init(business: loaded.businessId)
            )).prepareKeepYourMembershipCard
        } catch where error.isCancellation {
            return false
        } catch {
            // The card form never opened, so nothing failed to save (the
            // web's and Android's "Couldn't open the card form").
            self.error = L10n.string("keep.prepareFailed", table: .migration)
            return false
        }
        do {
            if let message = prepared.errors.combinedMessage {
                error = message
                return false
            }
            guard let clientSecret = prepared.clientSecret, let publishableKey = prepared.publishableKey else {
                error = L10n.string("keep.prepareFailed", table: .migration)
                return false
            }
            switch await host.presentSetup(SetupRequest(
                clientSecret: clientSecret,
                publishableKey: publishableKey,
                stripeAccountId: prepared.stripeAccountId
            )) {
            case .completed:
                break
            case .canceled:
                return false
            case .failed(let message):
                error = message.isEmpty ? L10n.string("keep.saveFailed", table: .migration) : message
                return false
            }
            let completed = try await host.client.run(CompleteKeepYourMembershipCardMutation(
                variables: .init(business: loaded.businessId, setupIntent: ID(rawValue: Self.setupIntentId(from: clientSecret)))
            )).completeKeepYourMembershipCard
            if let message = completed.errors.combinedMessage {
                error = message
                return false
            }
            if let move = completed.keepYourMembership {
                status = .loaded(Loaded(
                    businessId: loaded.businessId,
                    businessName: loaded.businessName,
                    timeZone: loaded.timeZone,
                    currencyCode: loaded.currencyCode,
                    move: move
                ))
            }
            step = .saved
            return true
        } catch where error.isCancellation {
            return false
        } catch {
            self.error = L10n.string("keep.saveFailed", table: .migration)
            return false
        }
    }

    /// `seti_123_secret_abc` → `seti_123`: a SetupIntent's id leads its secret.
    static func setupIntentId(from clientSecret: String) -> String {
        guard let range = clientSecret.range(of: "_secret_") else { return clientSecret }
        return String(clientSecret[..<range.lowerBound])
    }
}

/// What the app's sign-in sheet says when a studio's link opens the step
/// for someone signed out — the web's "Sign in to see your membership",
/// naming the studio when it can be read (a public read, no account needed).
public enum KeepYourMembershipSignIn {
    public static func purpose(handle: String, client: GraphQLClient) async -> SignInPurpose {
        let name = try? await client.run(KeepYourMembershipBusinessQuery(variables: .init(handle: handle))).business?.name
        return SignInPurpose(
            heading: L10n.string("keep.signedOut.heading", table: .migration),
            reason: String(format: L10n.string("keep.signedOut.reason %@", table: .migration), name ?? handle)
        )
    }
}

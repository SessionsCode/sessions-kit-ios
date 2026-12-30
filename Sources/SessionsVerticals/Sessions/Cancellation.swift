import Foundation
import SessionsDesignSystem

/// `Booking.cancellationPreview`: what cancelling would do to the payment.
public struct CancellationPreview: Sendable, Hashable {
    public let refundAmount: Int
    public let penaltyAmount: Int
    public let billedFeeAmount: Int
    public let forfeitedCredits: Int
    public let withinWindow: Bool
    public let restoredCredits: Int
    /// Some of the refund goes back onto a gift card.
    public let restoresGiftCard: Bool
    /// Where the money goes back to (`refundBreakdown` rows with an amount):
    /// `stripe`, `giftCard`, `external`. Empty when the answer didn't say.
    public let refundSources: [String]

    public init(
        refundAmount: Int,
        penaltyAmount: Int,
        billedFeeAmount: Int,
        forfeitedCredits: Int,
        withinWindow: Bool,
        restoredCredits: Int,
        restoresGiftCard: Bool,
        refundSources: [String] = []
    ) {
        self.refundAmount = refundAmount
        self.penaltyAmount = penaltyAmount
        self.billedFeeAmount = billedFeeAmount
        self.forfeitedCredits = forfeitedCredits
        self.withinWindow = withinWindow
        self.restoredCredits = restoredCredits
        self.restoresGiftCard = restoresGiftCard
        self.refundSources = refundSources
    }

    enum Decision { case fullRefund, partialRefund, noRefund }

    /// One share of `refundBreakdown`: an amount and where it goes back to.
    public struct RefundShare: Sendable, Hashable {
        public let amount: Int
        public let source: String
        public let cardBrand: String?
        public let cardLast4: String?
        public let giftCardCode: String?

        public init(amount: Int, source: String, cardBrand: String? = nil, cardLast4: String? = nil, giftCardCode: String? = nil) {
            self.amount = amount
            self.source = source
            self.cardBrand = cardBrand
            self.cardLast4 = cardLast4
            self.giftCardCode = giftCardCode
        }
    }

    /// `refundSources` for a breakdown: one source per place the money goes
    /// back to, the web's `mergeRefundDestinations`. A party bought in two
    /// charges to the same card comes back as one share per charge, which to
    /// the buyer is one refund to that card, not a split.
    public static func refundSources(of shares: [RefundShare]) -> [String] {
        var seen = Set<String>()
        return shares.filter { share in
            guard share.amount > 0 else { return false }
            guard let key = refundDestinationKey(source: share.source, cardBrand: share.cardBrand, cardLast4: share.cardLast4, giftCardCode: share.giftCardCode) else { return true }
            return seen.insert(key).inserted
        }.map(\.source)
    }

    /// The web's `refundDecisionFor`.
    var decision: Decision {
        if refundAmount <= 0 { return restoredCredits > 0 ? .fullRefund : .noRefund }
        return withinWindow && penaltyAmount == 0 ? .fullRefund : .partialRefund
    }
}

/// The confirmation copy before a buyer cancels a booking or leaves a
/// waitlist, built line by line the way the web's session sheet builds it.
public enum CancellationNotice {
    /// The heading names what will actually happen: "Cancel {session}", or
    /// "Leave waitlist" for someone on the waitlist.
    public static func title(sessionName: String, onWaitlist: Bool = false) -> String {
        onWaitlist
            ? L10n.string("session.cancel.leaveWaitlist")
            : String(format: L10n.string("session.cancel.title %@"), sessionName)
    }

    /// The confirmation's spot illustration.
    public static func illustration(onWaitlist: Bool) -> ConfirmIllustrationKind {
        onWaitlist ? .leave : .cancel
    }

    public static func message(
        sessionName: String,
        onWaitlist: Bool,
        hasReservedCard: Bool = false,
        preview: CancellationPreview?,
        purchaseTotal: Int?,
        fundedByMembership: Bool,
        money: (Int) -> String
    ) -> String {
        if onWaitlist {
            var parts = [String(format: L10n.string("session.cancel.waitlist %@"), sessionName)]
            if hasReservedCard { parts.append(L10n.string("session.cancel.waitlistCard")) }
            return parts.joined(separator: " ")
        }
        guard let preview else {
            return String(format: L10n.string("session.cancel.generic %@"), sessionName)
        }
        var parts = [String(format: L10n.string("session.cancel.released %@"), sessionName)]
        switch preview.decision {
        case .fullRefund where preview.refundAmount > 0:
            parts.append(String(format: L10n.string("session.cancel.refund %@"), money(preview.refundAmount)))
        case .partialRefund:
            parts.append(preview.penaltyAmount > 0
                ? String(format: L10n.string("session.cancel.refundFee %@ %@"), money(preview.penaltyAmount), money(preview.refundAmount))
                : String(format: L10n.string("session.cancel.refund %@"), money(preview.refundAmount)))
        case .noRefund where (purchaseTotal ?? 0) > 0:
            parts.append(L10n.string("session.cancel.noRefund"))
        default:
            break
        }
        if preview.restoresGiftCard { parts.append(L10n.string("session.cancel.giftCard")) }
        if preview.restoredCredits > 0 {
            parts.append(fundedByMembership ? L10n.string("session.cancel.membershipRestored") : L10n.string("session.cancel.passRestored"))
        } else if preview.forfeitedCredits > 0 {
            parts.append(L10n.string("session.cancel.creditForfeited"))
        }
        if preview.billedFeeAmount > 0 {
            parts.append(String(format: L10n.string("session.cancel.feeBilled %@"), money(preview.billedFeeAmount)))
        }
        return parts.joined(separator: " ")
    }

    /// What cancelling does to the payment, in one line under the booking
    /// menu's Cancel — before the buyer opens the confirmation: "Past the
    /// refund cutoff — no refund", "We'll refund $54.62 to your card", "We'll
    /// add the credit back to your pass". The web booking page's
    /// `cancelCardSubtitle`. Nil on a waitlist (nothing was charged) and for a
    /// free place, which has no refund to rule out.
    public static func entryDetail(
        onWaitlist: Bool,
        preview: CancellationPreview?,
        paidSomething: Bool,
        fundedByMembership: Bool,
        fundedByPass: Bool,
        money: (Int) -> String
    ) -> String? {
        if onWaitlist { return nil }
        let creditRestored = L10n.string(forKey: fundedByMembership ? "session.cancel.entry.membershipRestored" : "session.cancel.entry.passRestored")
        guard let preview else {
            return fundedByMembership || fundedByPass ? creditRestored : nil
        }
        // An unlimited membership spends nothing on a place, so cancelling
        // returns nothing and forfeits nothing.
        if fundedByMembership, preview.refundAmount <= 0, preview.restoredCredits == 0, preview.forfeitedCredits == 0 {
            return L10n.string("session.cancel.entry.membershipUnaffected")
        }
        func refund(_ fallback: String) -> String {
            // One source names where it goes; a card is the fallback. Money
            // collected outside Sessions (a box-office sale) goes back the way
            // it came, so no card is promised.
            let key = preview.refundSources.count > 1
                ? "session.cancel.entry.refundSplit %@"
                : preview.refundSources == ["giftCard"] ? "session.cancel.entry.refundGiftCard %@"
                : preview.refundSources == ["external"] ? "session.cancel.entry.refundExternal %@"
                : fallback
            return String(format: L10n.string(forKey: key), money(preview.refundAmount))
        }
        switch preview.decision {
        case .fullRefund where preview.refundAmount > 0, .partialRefund:
            return refund("session.cancel.entry.refund %@")
        case .fullRefund:
            return preview.restoredCredits > 0 ? creditRestored : nil
        case .noRefund:
            return paidSomething ? L10n.string("session.cancel.entry.noRefund") : nil
        }
    }

    /// The toast after a confirmed cancel: "Cancelled Spin 45" / "Left the
    /// waitlist for Spin 45".
    public static func success(sessionName: String, onWaitlist: Bool) -> String {
        String(format: L10n.string(onWaitlist ? "session.cancel.successWaitlist %@" : "session.cancel.success %@"), sessionName)
    }

    /// The critical toast when the cancel didn't go through.
    public static func failure(sessionName: String, onWaitlist: Bool) -> String {
        String(format: L10n.string(onWaitlist ? "session.cancel.failureWaitlist %@" : "session.cancel.failure %@"), sessionName)
    }

    /// "Cancel" / "Leave waitlist".
    public static func action(onWaitlist: Bool) -> String {
        onWaitlist ? L10n.string("session.cancel.leaveWaitlist") : L10n.string("session.cancel.action")
    }
}

/// Which place a refund share goes back to, the web's
/// `mergeRefundDestinations` key: shares with the same key are one refund.
/// The same card (brand and last four), the same gift card, or money handed
/// back outside Sessions; nil for a share that doesn't name its card or gift
/// card, which stays on its own, because two unnamed cards are not one
/// destination. Cancel's refund line and Update booking's both read it.
func refundDestinationKey(source: String, cardBrand: String?, cardLast4: String?, giftCardCode: String?) -> String? {
    if let cardLast4 { return "\(source):card:\(cardBrand ?? ""):\(cardLast4)" }
    if source == "giftCard" { return giftCardCode.map { "giftCard:\($0)" } }
    if cardBrand != nil || source == "stripe" { return nil }
    return source
}

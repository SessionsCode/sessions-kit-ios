import Foundation

/// What a held pass is, read from the holding itself (`Entitlement.kind` and
/// `Entitlement.creditsRemaining`) — never from the product's current
/// `sessionCount`, which an operator can change after the sale while the
/// passes already sold keep the balance they were bought with.
public enum PassHolding {
    /// An unlimited pass: a pass holding with no balance to run down. A pass
    /// holding seven credits whose product has since been made unlimited is
    /// still a seven-credit pass.
    public static func isUnlimited(isPass: Bool, creditsRemaining: Int?) -> Bool {
        isPass && creditsRemaining == nil
    }
}

#if canImport(UIKit)
import SwiftUI

/// How the buyer screens open what they lead to.
public enum BuyerPresentation: Sendable, Hashable {
    /// Pushed onto the screen's own `NavigationStack` — the white label,
    /// whose tabs each own one.
    case push
    /// Over the screen in a sheet, and a session in the session sheet —
    /// Sessions Kit, whose elements sit in a business's own app and never
    /// push onto its navigation.
    case sheet
}

public extension EnvironmentValues {
    /// How the buyer screens open what they lead to. `.push` by default.
    @Entry var buyerPresentation: BuyerPresentation = .push
}
#endif

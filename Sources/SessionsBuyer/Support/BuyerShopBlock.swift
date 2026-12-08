#if canImport(UIKit)
import SwiftUI
import SessionsHomeBlocks

public extension EnvironmentValues {
    /// Loads the business's home-page products block for the products page,
    /// whose photos head the price board's sections and whose heading style
    /// it takes, as the web's page does. Set by a host that has the
    /// business's home page (the white label reads the one Home loaded);
    /// nil draws the board without them.
    @Entry var buyerShopBlock: (@MainActor @Sendable (_ handle: String) async -> ProductsGridBlockConfig?)? = nil
}
#endif

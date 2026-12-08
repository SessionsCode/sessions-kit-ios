#if canImport(UIKit)
import SwiftUI
import SessionsModels

/// Somewhere the session page links out to.
public enum BuyerSessionLink: Hashable, Sendable {
    /// Another session — one of a staff member's upcoming ones.
    case session(id: ID, handle: String, title: String)
    /// The business's page, on one class's dates ("All dates").
    case classDates(handle: String, activityID: ID)
    /// The business's page ("Book more at …").
    case business(handle: String, name: String)
}

/// The pages a host pushes for the session page's links, for a host whose
/// pages aren't one business's tabs: the page pushes what `destination`
/// draws onto its own `NavigationStack`, rather than switching a
/// `BuyerRouter` tab or opening the session carousel.
///
/// Without it (the white label, Sessions Kit) the page follows the
/// `BuyerRouter` and the `CarouselPresenter` as before.
public struct BuyerSessionLinks: Sendable {
    public var destination: @MainActor @Sendable (BuyerSessionLink) -> AnyView

    public init(destination: @escaping @MainActor @Sendable (BuyerSessionLink) -> AnyView) {
        self.destination = destination
    }
}

public extension EnvironmentValues {
    /// Where the session page's links go. Nil follows the `BuyerRouter`.
    @Entry var buyerSessionLinks: BuyerSessionLinks? = nil
}
#endif

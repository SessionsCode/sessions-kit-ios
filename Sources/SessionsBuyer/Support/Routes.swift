#if canImport(UIKit)
import Foundation
import SessionsModels
import SessionsVerticals

/// Typed destinations pushed onto the buyer screens' `NavigationStack`s.
public enum BuyerRoute: Hashable, Sendable {
    /// A single activity session's detail page. `preview` is what the row
    /// that opened it knew, drawn until the session loads; it isn't part of
    /// the route's identity (see `RoutePreview`).
    case session(id: ID, handle: String, title: String, preview: RoutePreview<SessionDetailPreview> = nil)
}
#endif

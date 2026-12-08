import Foundation

/// What a list row already knew about the screen it opens, carried in that
/// screen's route so the first frame can draw it instead of a skeleton.
///
/// It rides along without being part of the route: two routes to the same
/// screen are equal (and hash alike) whether one carries a preview or not,
/// so a deep link, a Siri intent or a push that knows only the id lands on
/// the same stack entry as a row tap. `nil` is the default for every route
/// built away from a list.
public struct RoutePreview<Value: Sendable>: Hashable, Sendable, ExpressibleByNilLiteral {
    public let value: Value?

    public init(_ value: Value?) {
        self.value = value
    }

    public init(nilLiteral: ()) {
        value = nil
    }

    public static func == (lhs: RoutePreview, rhs: RoutePreview) -> Bool { true }

    public func hash(into hasher: inout Hasher) {}
}

import Foundation

/// A session's door age rule, read from its activity's age requirement
/// (`registration.restrictions.age`) — the same reader the web and Android
/// use.
///
/// Staff check `minimumAge` against photo ID at the door when the requirement
/// says `checkedAtDoor`: that is `.minimum(n)`. Anything else — no
/// requirement, no minimum, or not checked at the door — is `.none`: no chip
/// and no checkout checkbox.
public enum AdmissionAge: Sendable, Hashable {
    case none
    case minimum(Int)

    /// From an activity's age requirement.
    public init(minimumAge: Int?, checkedAtDoor: Bool?) {
        if checkedAtDoor == true, let minimumAge {
            self = .minimum(minimumAge)
        } else {
            self = .none
        }
    }

    /// The age a buyer must be, when the rule sets one.
    public var minimumAge: Int? {
        if case .minimum(let age) = self { return age }
        return nil
    }

    /// Whether the session shows a chip at all.
    public var isShown: Bool { self != .none }
}

import SwiftUI

/// The zoom from a list's session row into the session's pushed page, and
/// back into the row on the way out — iOS's own zoom navigation transition
/// (Photos, the App Store's cards), so the row the buyer tapped becomes the
/// page instead of the page sliding in over it.
///
/// The view that pushes the page owns a `@Namespace` and puts a scope on
/// each of its lists (`.sessionZoomScope(namespace, name:)`). Each row marks
/// itself (`.sessionZoomSource(sessionID)`); the pushing code hands the page
/// the row it came from (`scope.source(sessionID)`, in the page's preview),
/// and the page zooms from it (`.sessionZoomDestination`). The source rides
/// with the page rather than the environment, since a pushed page takes its
/// environment from the navigation stack, not from the list. Two lists on
/// one page take scopes of their own name, so a session in both zooms from
/// the one that was tapped. Without a source the page pushes as before.
public struct SessionZoomScope: Hashable, Sendable {
    public let namespace: Namespace.ID
    /// The list's own name ("schedule", "upNext"), unique on its page.
    public let name: String

    public init(namespace: Namespace.ID, name: String) {
        self.namespace = namespace
        self.name = name
    }

    /// The row of this list for the session `sessionID`.
    public func source(_ sessionID: String) -> SessionZoomSource {
        SessionZoomSource(namespace: namespace, id: "\(name):\(sessionID)")
    }
}

/// One row a session's page zooms out of (see ``SessionZoomScope``).
public struct SessionZoomSource: Hashable, Sendable {
    public let namespace: Namespace.ID
    public let id: String
}

public extension EnvironmentValues {
    /// The list rows' zoom scope (see ``SessionZoomScope``); nil for none.
    @Entry var sessionZoomScope: SessionZoomScope? = nil
}

public extension View {
    /// Rows under this view zoom into their session's page, as the list
    /// `name` (see ``SessionZoomScope``).
    func sessionZoomScope(_ namespace: Namespace.ID, name: String) -> some View {
        environment(\.sessionZoomScope, SessionZoomScope(namespace: namespace, name: name))
    }

    /// Marks a row as where its session's page zooms out of.
    func sessionZoomSource(_ sessionID: String, cornerRadius: CGFloat = 0) -> some View {
        modifier(SessionZoomSourceModifier(sessionID: sessionID, cornerRadius: cornerRadius))
    }

    /// A pushed session page zooms in from `source`, the row it was opened
    /// from; nil pushes as before.
    func sessionZoomDestination(_ source: SessionZoomSource?) -> some View {
        modifier(SessionZoomDestination(source: source))
    }
}

private struct SessionZoomSourceModifier: ViewModifier {
    @Environment(\.sessionZoomScope) private var scope
    let sessionID: String
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        #if os(iOS)
        if let scope {
            let source = scope.source(sessionID)
            content.matchedTransitionSource(id: source.id, in: source.namespace) { source in
                source.clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

private struct SessionZoomDestination: ViewModifier {
    let source: SessionZoomSource?

    func body(content: Content) -> some View {
        #if os(iOS)
        if let source {
            content.navigationTransition(.zoom(sourceID: source.id, in: source.namespace))
        } else {
            content
        }
        #else
        content
        #endif
    }
}

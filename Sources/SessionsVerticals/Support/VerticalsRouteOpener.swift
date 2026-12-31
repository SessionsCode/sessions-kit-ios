import SwiftUI
import SessionsDesignSystem
import SessionsModels

// A shared page opened from code rather than a link — a row's press and
// hold, whose View item can't follow the row's `NavigationLink` — the way
// ``VerticalsLink`` opens it: pushed with the brand of the page it was
// opened from, or, where screens never push (Sessions Kit), over it in a
// sheet with a stack of its own.

extension View {
    /// Opens `route` whenever it is set, as a ``VerticalsLink`` to it would;
    /// clears it once the page closes.
    func opensVerticalsRoute(_ route: Binding<VerticalsRoute?>) -> some View {
        modifier(VerticalsRouteOpener(route: route))
    }
}

private struct VerticalsRouteOpener: ViewModifier {
    @Binding var route: VerticalsRoute?

    @Environment(\.brandTheme) private var brand
    @Environment(\.verticalsBusinessHandle) private var businessHandle
    @Environment(\.verticalsLinkPresentation) private var presentation

    func body(content: Content) -> some View {
        if presentation == .push {
            content.navigationDestination(item: Binding(
                get: { route.map { BrandedVerticalsRoute($0, brand: brand, businessHandle: businessHandle) } },
                set: { route = $0?.route }
            )) { pushed in
                BrandedVerticalsDestination(pushed: pushed)
            }
        } else {
            content.sheet(item: Binding(
                get: { route.map(OpenedRoute.init) },
                set: { route = $0?.route }
            )) { opened in
                NavigationStack {
                    VerticalsDestination(route: opened.route)
                        .verticalsDestinations()
                        .toolbar { SessionsCloseToolbarItem { route = nil } }
                }
                .brandTheme(brand)
                .tint(brand.accentTextColor)
                .presentationBackground(brand.surfaceSecondaryBackground)
            }
        }
    }

    private struct OpenedRoute: Identifiable {
        let route: VerticalsRoute
        var id: VerticalsRoute { route }
    }
}

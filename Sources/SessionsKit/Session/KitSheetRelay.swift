#if canImport(UIKit)
import SwiftUI
import UIKit

/// Presents a SwiftUI sheet over whatever is on screen — the host's own
/// screens, an element's session sheet, a product's checkout — so the kit's
/// sign-in always stacks on top rather than replacing the sheet that asked
/// for it (a view can present one sheet at a time, and the element that owns
/// the session sheet is already presenting it).
///
/// A clear full-screen controller goes over the top-most presented one and
/// raises a real SwiftUI sheet, so the content keeps its own sizing and
/// detents; the controller goes once the sheet has.
@MainActor
enum KitSheetRelay {
    static func present(_ content: some View, onDismissed: @escaping @MainActor () -> Void) {
        guard let top = topViewController() else {
            onDismissed()
            return
        }
        let host = UIHostingController(rootView: AnyView(EmptyView()))
        host.view.backgroundColor = .clear
        host.modalPresentationStyle = .overFullScreen
        host.rootView = AnyView(Relay(content: content) { [weak host] in
            host?.presentingViewController?.dismiss(animated: false)
            onDismissed()
        })
        top.present(host, animated: false)
    }

    private struct Relay<Content: View>: View {
        let content: Content
        let close: () -> Void
        @State private var shown = false

        var body: some View {
            Color.clear
                .ignoresSafeArea()
                .onAppear { shown = true }
                .sheet(isPresented: $shown, onDismiss: close) { content }
        }
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes
            .sorted { ($0.activationState == .foregroundActive ? 0 : 1) < ($1.activationState == .foregroundActive ? 0 : 1) }
            .flatMap(\.windows)
            .first { $0.isKeyWindow } ?? scenes.flatMap(\.windows).first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }
}
#endif

import SwiftUI
#if canImport(UIKit) && !os(watchOS)
import UIKit
#endif

public extension View {
    /// Paints the window in the brand's colour scheme while this page is on
    /// screen, so what the system draws around and over it — menus, context
    /// menus, sheets, confirmation dialogs, the navigation bar's title and
    /// glass buttons, the keyboard — matches the page instead of the device.
    /// The tab bar's selected item takes the brand's accent ink, so it reads
    /// on the brand's surfaces rather than staying Sessions indigo.
    ///
    /// ``SwiftUI/View/brandTheme(_:)`` sets the scheme in the SwiftUI
    /// environment, which the page's own views read. Menus and the bar resolve
    /// their style from the window instead: setting it on the page's hosting
    /// controller, or on its navigation controller, leaves them light on a
    /// dark brand. So this overrides the window's interface style, and gives
    /// it back (to the person's ``AppAppearance``) when the page leaves the
    /// screen: popped, covered by a pushed page, or in a tab that isn't
    /// showing. Pages stack — the latest one on screen wins, and a page pushed
    /// on top wins as its push starts.
    ///
    /// Put it on a whole page that wears a business's brand in an app whose
    /// own chrome doesn't (Sessions Go's business, organization and session
    /// pages, and the pages they push in the brand), next to
    /// `.brandTheme(_:)`. A page a branded page pushes that does *not* wear
    /// the brand takes ``SwiftUI/View/appPresentationScheme()`` instead. Not on
    /// a subtree that shares its screen with other content, and not on an app
    /// whose root already takes the brand's scheme with `.preferredColorScheme`
    /// (the white label).
    func brandPresentationScheme(_ theme: BrandTheme) -> some View {
        #if canImport(UIKit) && !os(watchOS)
        background(
            PresentationSchemeAnchor(request: theme.isSessionsOwn ? nil : .brand(
                style: theme.interfaceStyle,
                tint: UIColor(theme.accentTextColor)
            ))
            .accessibilityHidden(true)
        )
        #else
        self
        #endif
    }

    /// Gives the window back to the app's own appearance while this page is
    /// on screen: for a page that doesn't wear a business's brand but is
    /// pushed from one that does (a league or challenge page from a business
    /// page). Without it the branded page underneath keeps the window in its
    /// brand's scheme until the push ends, and the incoming page slides in
    /// wearing it.
    func appPresentationScheme() -> some View {
        #if canImport(UIKit) && !os(watchOS)
        background(PresentationSchemeAnchor(request: .app).accessibilityHidden(true))
        #else
        self
        #endif
    }
}

extension BrandTheme {
    /// No business's brand: `.neutral` before one loads, or Sessions' own
    /// chrome, which a page falls back to when it has none. These leave the
    /// window to the app's own appearance.
    public var isSessionsOwn: Bool {
        self == .neutral || self == .sessionsChrome || self == .sessionsChromeDark
    }
}

/// The accent of the branded page that holds the window, for the app's tab
/// bar: SwiftUI re-applies a `TabView`'s tint on every update, so the tab
/// bar takes it through ``SwiftUI/View/brandTabTint()`` rather than from
/// UIKit. `nil` while no branded page is on screen.
@MainActor
@Observable
public final class BrandTabTint {
    public static let shared = BrandTabTint()
    public internal(set) var color: Color?
    private init() {}
}

public extension View {
    /// Tints this `TabView`'s selected tab with the accent ink of the branded
    /// page on screen (see ``SwiftUI/View/brandPresentationScheme(_:)``), so
    /// it reads on the brand's surfaces; the app's own tint otherwise.
    func brandTabTint() -> some View {
        modifier(BrandTabTintModifier())
    }
}

public extension View {
    /// Put on each tab's content under ``SwiftUI/View/brandTabTint()``: the
    /// tab bar takes the brand's accent, but the tab's own toolbar icons and
    /// controls keep the app's tint (a page sets its brand's itself).
    func brandTabContent() -> some View {
        tint(nil)
    }
}

private struct BrandTabTintModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.tint(BrandTabTint.shared.color)
    }
}

#if canImport(UIKit) && !os(watchOS)
extension BrandTheme {
    /// The brand's scheme for UIKit.
    var interfaceStyle: UIUserInterfaceStyle {
        switch colorScheme {
        case .light: .light
        case .dark: .dark
        }
    }
}

/// What a page on screen asks of its window.
enum PresentationSchemeRequest: Equatable {
    /// The brand's scheme, and its accent ink on the tab bar.
    case brand(style: UIUserInterfaceStyle, tint: UIColor)
    /// The person's ``AppAppearance`` and the app's own tab bar.
    case app
}

/// The pages on screen in each window that ask for a scheme, in the order
/// they arrived. The window wears the latest one's, or the person's
/// ``AppAppearance`` when none is left.
@MainActor
enum BrandWindowScheme {
    private final class Entry {
        weak var anchor: UIView?
        var request: PresentationSchemeRequest
        init(anchor: UIView, request: PresentationSchemeRequest) {
            self.anchor = anchor
            self.request = request
        }
    }

    private static var entries: [ObjectIdentifier: [Entry]] = [:]

    /// The style a branded page asks of `window`, if one is on top there.
    static func style(for window: UIWindow) -> UIUserInterfaceStyle? {
        guard case .brand(let style, _) = top(in: window) else { return nil }
        return style
    }

    static func set(_ request: PresentationSchemeRequest, for anchor: UIView, in window: UIWindow) {
        let key = ObjectIdentifier(window)
        var list = (entries[key] ?? []).filter { $0.anchor != nil }
        if let entry = list.first(where: { $0.anchor === anchor }) {
            entry.request = request
        } else {
            list.append(Entry(anchor: anchor, request: request))
        }
        entries[key] = list
        apply(to: window)
    }

    static func remove(_ anchor: UIView, from window: UIWindow) {
        let key = ObjectIdentifier(window)
        let list = (entries[key] ?? []).filter { $0.anchor != nil && $0.anchor !== anchor }
        entries[key] = list.isEmpty ? nil : list
        apply(to: window)
    }

    private static func top(in window: UIWindow) -> PresentationSchemeRequest? {
        entries[ObjectIdentifier(window)]?.last { $0.anchor != nil }?.request
    }

    private static func apply(to window: UIWindow) {
        let request = top(in: window)
        let style: UIUserInterfaceStyle
        let tint: UIColor?
        if case .brand(let brandStyle, let brandTint) = request {
            style = brandStyle
            tint = brandTint
        } else {
            style = AppAppearance.stored().interfaceStyle
            tint = nil
        }
        if window.overrideUserInterfaceStyle != style {
            window.overrideUserInterfaceStyle = style
        }
        BrandTabTint.shared.color = tint.map { Color(uiColor: $0) }
    }
}

/// An empty view that tells ``BrandWindowScheme`` its page is on screen, in
/// which window, and what it asks for.
private struct PresentationSchemeAnchor: UIViewRepresentable {
    let request: PresentationSchemeRequest?

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.isUserInteractionEnabled = false
        view.request = request
        return view
    }

    func updateUIView(_ view: AnchorView, context: Context) {
        view.request = request
    }

    final class AnchorView: UIView {
        var request: PresentationSchemeRequest? {
            didSet { if request != oldValue { update() } }
        }

        /// The window this view registered with, to leave it when it goes.
        private weak var registered: UIWindow?
        /// Set while an interactive transition is deciding whether this page
        /// stays: a swipe back can still be cancelled.
        private var waitingOnTransition = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            update()
        }

        private func update(waitForTransition: Bool = true) {
            // A page that rejoins (or leaves) the window as a swipe back
            // starts waits for the swipe to finish: a cancelled swipe leaves
            // the window as it was instead of flashing the other scheme.
            if waitForTransition,
               let coordinator = owningViewController?.navigationController?.transitionCoordinator,
               coordinator.isInteractive {
                guard !waitingOnTransition else { return }
                waitingOnTransition = true
                coordinator.animate(alongsideTransition: nil) { [weak self] _ in
                    guard let self else { return }
                    self.waitingOnTransition = false
                    self.update(waitForTransition: false)
                }
                return
            }
            if let registered, registered !== window || request == nil {
                BrandWindowScheme.remove(self, from: registered)
                self.registered = nil
            }
            guard let window, let request else { return }
            BrandWindowScheme.set(request, for: self, in: window)
            registered = window
        }

        private var owningViewController: UIViewController? {
            var responder: UIResponder? = next
            while let current = responder {
                if let controller = current as? UIViewController { return controller }
                responder = current.next
            }
            return nil
        }
    }
}
#endif

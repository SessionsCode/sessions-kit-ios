import SwiftUI

public extension View {
    /// Connects the Sessions screens inside this view to a business.
    ///
    /// Every argument is optional: what you leave out comes from an
    /// enclosing `.sessions(…)`, then ``Sessions/configure(business:theme:applePayMerchantID:)``,
    /// then your Info.plist (`SessionsBusiness`, `SessionsApplePayMerchantID`).
    /// A nested `.sessions(…)` overrides an outer one, so one screen can show
    /// another business, or another theme.
    ///
    /// ```swift
    /// ShopScreen()
    ///     .sessions(business: "your-handle", theme: .app)
    /// ```
    ///
    /// - Parameters:
    ///   - business: The business's Sessions handle, with or without `@`.
    ///   - theme: Where the screens take their look from; ``SessionsTheme/business`` by default.
    ///   - applePayMerchantID: Your Apple Pay merchant ID, to offer Apple Pay at checkout.
    func sessions(
        business: String? = nil,
        theme: SessionsTheme? = nil,
        applePayMerchantID: String? = nil
    ) -> some View {
        modifier(SessionsContext(layer: KitConfiguration(
            business: business,
            theme: theme,
            applePayMerchantID: applePayMerchantID
        )))
    }

    /// Runs `action` when someone signs in through the kit (the web embeds'
    /// `sessions:auth`).
    func onSessionsSignIn(perform action: @escaping @MainActor (SessionsUser) -> Void) -> some View {
        modifier(KitEventObserver { event in
            if case .signedIn(let user) = event { action(user) }
        })
    }

    /// Runs `action` when a place is booked through the kit on a class or
    /// event, or its waitlist joined.
    func onSessionsBooked(perform action: @escaping @MainActor (SessionsBooking) -> Void) -> some View {
        modifier(KitEventObserver { event in
            if case .booked(let booking) = event { action(booking) }
        })
    }

    /// Runs `action` when a product is bought through the kit.
    func onSessionsPurchased(perform action: @escaping @MainActor (SessionsPurchase) -> Void) -> some View {
        modifier(KitEventObserver { event in
            if case .purchased(let purchase) = event { action(purchase) }
        })
    }
}

public extension Scene {
    /// Connects every Sessions screen in this scene to a business. The same
    /// arguments as the view modifier; a `.sessions(…)` on a view inside
    /// overrides it.
    ///
    /// ```swift
    /// WindowGroup { RootView() }
    ///     .sessions(business: "your-handle", theme: .app)
    /// ```
    func sessions(
        business: String? = nil,
        theme: SessionsTheme? = nil,
        applePayMerchantID: String? = nil
    ) -> some Scene {
        environment(\.kitConfiguration, KitConfiguration(
            business: business,
            theme: theme,
            applePayMerchantID: applePayMerchantID
        ))
    }
}

/// One `.sessions(…)` layer over the ones around it.
private struct SessionsContext: ViewModifier {
    let layer: KitConfiguration
    @Environment(\.kitConfiguration) private var outer

    func body(content: Content) -> some View {
        let merged = layer.over(outer)
        content
            .environment(\.kitConfiguration, merged)
            .environment(\.sessionsKit, Sessions.connection(for: merged))
    }
}

/// Answers the events of this view's business (its `.sessions(…)`'s) that
/// arrive while it's on screen — never another business's.
private struct KitEventObserver: ViewModifier {
    let handle: @MainActor (KitEvent) -> Void
    @Environment(\.sessionsKit) private var kit

    func body(content: Content) -> some View {
        #if canImport(UIKit)
        content.onChange(of: kit.account?.latestEvent) { _, posted in
            if let posted { handle(posted.event) }
        }
        #else
        content
        #endif
    }
}

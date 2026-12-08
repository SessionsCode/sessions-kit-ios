#if canImport(UIKit)
import SwiftUI
import UIKit

/// A Sessions Kit element for a UIKit app: a `UIHostingController` showing
/// one element, for the business ``Sessions/configure(business:theme:applePayMerchantID:)``
/// (or the Info.plist) names.
///
/// ```swift
/// Sessions.configure(business: "your-handle")
/// navigationController.pushViewController(SessionsViewController(.schedule(view: .week)), animated: true)
/// ```
///
/// In a `UINavigationController`, the element's title and bar buttons show
/// in its bar.
public final class SessionsViewController: UIHostingController<AnyView> {
    /// The elements a controller can show.
    public enum Element: Sendable, Hashable {
        /// ``SessionsScheduleView``.
        case schedule(view: SessionsScheduleView.Layout = .automatic, location: String? = nil)
        /// ``SessionsAppointmentsView``.
        case appointments
        /// ``SessionsProductsView``.
        case products
        /// ``SessionsAccountView``.
        case account
        /// ``SessionsMemberCard``.
        case memberCard
        /// ``SessionsReservationsView``.
        case reservations
        /// ``SessionsPassesView``.
        case passes
    }

    /// Shows `element`, themed by `theme` when given (else the configured theme).
    public init(_ element: Element, theme: SessionsTheme? = nil) {
        super.init(rootView: Self.view(element, theme: theme))
    }

    @available(*, unavailable)
    @MainActor required dynamic init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private static func view(_ element: Element, theme: SessionsTheme?) -> AnyView {
        let content: AnyView = switch element {
        case .schedule(let view, let location): AnyView(SessionsScheduleView(view: view, location: location))
        case .appointments: AnyView(SessionsAppointmentsView())
        case .products: AnyView(SessionsProductsView())
        case .account: AnyView(SessionsAccountView())
        // The blocks scroll here, since the controller is the whole screen.
        case .memberCard: AnyView(ScrollView { SessionsMemberCard().padding() })
        case .reservations: AnyView(ScrollView { SessionsReservationsView().padding() })
        case .passes: AnyView(ScrollView { SessionsPassesView().padding() })
        }
        guard let theme else { return content }
        return AnyView(content.sessionsTheme(theme))
    }
}
#endif

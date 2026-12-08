import SwiftUI

/// The Orders screens' Type filter: every order, the bookings (sessions and
/// appointments), or what was bought. The web's `ui.purchaseSections.kind`.
public enum OrderKindFilter: String, CaseIterable, Identifiable, Sendable, Hashable {
    case any
    case bookings
    case products

    public var id: String { rawValue }

    /// The `kinds` argument it asks `Me.orders` / `Participant.purchases`
    /// for; nil for every kind.
    public var kinds: [String]? {
        switch self {
        case .any: nil
        case .bookings: ["session", "service"]
        case .products: ["product"]
        }
    }

    public var label: String {
        switch self {
        case .any: L10n.string("orders.filter.any", table: .orders)
        case .bookings: L10n.string("orders.filter.bookings", table: .orders)
        case .products: L10n.string("orders.filter.products", table: .orders)
        }
    }

    /// "Type", the filter's own name.
    public static var title: String { L10n.string("orders.filter.type", table: .orders) }
}

/// A list's filter button for the toolbar: the funnel (filled while a filter
/// narrows the list) opening a menu of pickers, each a submenu that names
/// its current choice.
public struct SessionsFilterMenu<Content: View>: View {
    let isFiltering: Bool
    let content: Content

    public init(isFiltering: Bool, @ViewBuilder content: () -> Content) {
        self.isFiltering = isFiltering
        self.content = content()
    }

    public var body: some View {
        Menu {
            content
        } label: {
            Label(
                L10n.string("orders.filter", table: .orders),
                systemImage: isFiltering
                    ? "line.3.horizontal.decrease.circle.fill"
                    : "line.3.horizontal.decrease.circle"
            )
        }
    }
}

/// The Type picker inside a ``SessionsFilterMenu``.
public struct OrderKindPicker: View {
    @Binding var kind: OrderKindFilter

    public init(kind: Binding<OrderKindFilter>) {
        _kind = kind
    }

    public var body: some View {
        Picker(OrderKindFilter.title, selection: $kind) {
            ForEach(OrderKindFilter.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.menu)
    }
}

/// The Orders screens' own words, for the apps and modules that draw them
/// (the strings live in this module's `Orders` table).
public enum OrderCopy {
    /// "Orders", the screen's title and its menu item.
    public static var title: String { L10n.string("orders.title", table: .orders) }
    public static var search: String { L10n.string("orders.search", table: .orders) }
    public static var empty: String { L10n.string("orders.empty", table: .orders) }
    public static var noMatch: String { L10n.string("orders.noMatch", table: .orders) }
    /// "Any", a filter's first choice.
    public static var any: String { L10n.string("orders.filter.any", table: .orders) }
    /// "Business", the filter across businesses.
    public static var business: String { L10n.string("orders.filter.business", table: .orders) }
}

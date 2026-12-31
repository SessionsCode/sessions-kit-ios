import SwiftUI
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

// MARK: - Operations

/// One page of the viewer's orders, newest first: the Orders screen, opened
/// from Purchases, searched and filtered by Type (`kinds`) on the server.
/// Business-scoped on white label, inside a business's account on Go, and by
/// Go's Business filter. The web's `AccountOrdersList`.
struct PurchaseOrdersQuery: GraphQLOperation {
    static let operationName = "NativePurchaseOrders"
    static let document = """
    query NativePurchaseOrders(
      $first: Int!
      $after: String
      $business: EntityRef
      $kinds: [PurchaseItemKind!]
      $search: String
    ) {
      me {
        orders(first: $first, after: $after, business: $business, kinds: $kinds, search: $search) {
          pageInfo { endCursor hasNextPage }
          nodes {
            id
            status
            total
            balanceDue
            currency
            placedAt
            receipt { url }
            buyer { participant { business { ...PurchaseOrderBusiness } } }
            # How it was paid, drawn as marks: the card, a gift card, the desk.
            fundings {
              id
              source
              amount
              payment { id card { brand last4 } }
              giftCard { id giftCardCode }
            }
            items {
              id
              kind
              name
              quantity
              fulfillment { fulfilled }
              # The row's lead: the product's small card, in its business's brand.
              product {
                __typename
                id
                name
                featuredImage { url(width: 300) thumbhash }
                business { ...PurchaseOrderBusiness }
              }
              # A pass or membership that settled the line: a payment mark.
              fundedBy {
                id
                product { __typename id name featuredImage { url(width: 120) thumbhash } }
              }
              # A session order draws as the schedule's row: who runs it, when.
              session {
                id
                name
                startAt
                activity { id name business { ...PurchaseOrderBusiness } }
                staff { id staffMember { id name { full } profileImage { url(width: 96) thumbhash } } }
              }
            }
          }
        }
      }
    }

    fragment PurchaseOrderBusiness on Business {
      id
      name
      brand { icon { url thumbhash } colors { accent { value } } }
    }
    """

    struct Variables: Encodable, Sendable {
        let first: Int
        let after: String?
        let business: EntityRef?
        let kinds: [String]?
        let search: String?
    }

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            let orders: GraphQLPageConnection<PurchaseOrderData>
        }
        let me: Me?
    }

    let variables: Variables
}

/// The businesses Go's Orders filter offers: those the viewer is a
/// participant at, which is everywhere they've bought.
struct PurchaseOrderBusinessesQuery: GraphQLOperation {
    static let operationName = "NativePurchaseOrderBusinesses"
    static let document = """
    query NativePurchaseOrderBusinesses {
      me {
        participatingBusinesses { id name brand { icon { url thumbhash } } }
      }
    }
    """
    struct Variables: Encodable, Sendable {}
    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            let participatingBusinesses: [PurchaseOrderData.Business]
        }
        let me: Me?
    }
    let variables = Variables()
}

/// One order as ``PurchaseOrdersQuery`` selects it.
struct PurchaseOrderData: Decodable, Sendable {
    struct Image: Decodable, Sendable {
        let url: String?
        let thumbhash: String?
    }
    struct Business: Decodable, Sendable, Identifiable {
        struct Brand: Decodable, Sendable {
            struct Colors: Decodable, Sendable {
                struct Accent: Decodable, Sendable { let value: String }
                let accent: Accent?
            }
            let icon: Image?
            var colors: Colors? = nil
        }
        let id: ID
        let name: String
        let brand: Brand?
    }
    struct Buyer: Decodable, Sendable {
        struct Participant: Decodable, Sendable { let business: Business? }
        let participant: Participant?
    }
    struct Funding: Decodable, Sendable {
        struct Payment: Decodable, Sendable {
            struct Card: Decodable, Sendable {
                let brand: String?
                let last4: String?
            }
            let card: Card?
        }
        struct GiftCard: Decodable, Sendable { let giftCardCode: String? }
        let source: String
        let amount: Int
        let payment: Payment?
        let giftCard: GiftCard?
    }
    struct Item: Decodable, Sendable {
        struct Fulfillment: Decodable, Sendable { let fulfilled: Bool }
        struct Product: Decodable, Sendable {
            let __typename: String
            let id: ID
            let name: String?
            let featuredImage: Image?
            var business: Business? = nil
        }
        struct FundedBy: Decodable, Sendable { let product: Product? }
        struct Session: Decodable, Sendable {
            struct Activity: Decodable, Sendable {
                let name: String?
                let business: Business?
            }
            struct Staff: Decodable, Sendable {
                struct Member: Decodable, Sendable {
                    struct Name: Decodable, Sendable { let full: String }
                    let id: ID
                    let name: Name
                    let profileImage: Image?
                }
                let staffMember: Member
            }
            let name: String?
            let startAt: DateTime?
            let activity: Activity?
            let staff: [Staff]
        }
        let kind: String
        let name: String
        let quantity: Int
        let fulfillment: Fulfillment?
        let product: Product?
        let fundedBy: FundedBy?
        let session: Session?
    }
    struct Receipt: Decodable, Sendable { let url: String }

    let id: ID
    let status: String
    let total: Int
    let balanceDue: Int
    let currency: String
    let placedAt: DateTime
    let receipt: Receipt?
    let buyer: Buyer?
    let fundings: [Funding]
    let items: [Item]

    /// The order as a row draws it. `origin` resolves the host-relative
    /// image URLs the API sends.
    func summary(origin: URL) -> OrderSummary {
        func url(_ image: Image?) -> URL? {
            image?.url.flatMap { URL(string: $0, relativeTo: origin)?.absoluteURL }
        }
        func business(_ data: Business?) -> OrderSummary.Business? {
            data.map {
                OrderSummary.Business(
                    name: $0.name,
                    iconURL: url($0.brand?.icon),
                    iconThumbHash: $0.brand?.icon?.thumbhash,
                    accentHex: $0.brand?.colors?.accent?.value
                )
            }
        }
        func product(_ data: Item.Product?, fallback: OrderSummary.Business?) -> OrderSummary.Product? {
            data.map {
                OrderSummary.Product(
                    typename: $0.__typename,
                    id: $0.id.rawValue,
                    name: $0.name,
                    imageURL: url($0.featuredImage),
                    imageThumbHash: $0.featuredImage?.thumbhash,
                    business: business($0.business) ?? fallback
                )
            }
        }
        // The buyer's participant there, else (a box-office sale has none)
        // the business behind what the order bought: the web's fallback.
        let owner = business(
            buyer?.participant?.business
                ?? items.lazy.compactMap { $0.session?.activity?.business ?? $0.product?.business }.first
        )
        let money = { (cents: Int) in Money.format(cents, currencyCode: currency.uppercased()) }
        return OrderSummary(
            id: id.rawValue,
            status: status,
            total: money(total),
            balanceDue: balanceDue > 0 ? money(balanceDue) : nil,
            placedAt: placedAt.date,
            receiptLink: status == "pending" ? nil : receipt?.url,
            business: owner,
            lines: items.map { item in
                OrderSummary.Line(
                    kind: item.kind,
                    name: item.name,
                    quantity: item.quantity,
                    fulfilled: item.fulfillment?.fulfilled,
                    product: product(item.product, fallback: owner),
                    session: item.session.map { session in
                        OrderSummary.Session(
                            title: session.activity?.name ?? session.name ?? item.name,
                            startAt: session.startAt?.date,
                            staff: session.staff.map {
                                BookingFace(
                                    id: $0.staffMember.id.rawValue,
                                    name: $0.staffMember.name.full,
                                    url: url($0.staffMember.profileImage),
                                    thumbHash: $0.staffMember.profileImage?.thumbhash
                                )
                            }
                        )
                    },
                    fundedBy: product(item.fundedBy?.product, fallback: owner)
                )
            },
            fundings: fundings.map {
                OrderSummary.Funding(
                    source: $0.source,
                    amount: $0.amount,
                    cardBrand: $0.payment?.card?.brand,
                    cardLast4: $0.payment?.card?.last4,
                    giftCardCode: $0.giftCard?.giftCardCode
                )
            }
        )
    }
}

// MARK: - Model

/// A paged list of the viewer's orders, searched and filtered on the server.
@MainActor
@Observable
final class PurchaseOrderListModel {
    /// What the list is asked for: a search, the Type filter and Go's
    /// Business filter.
    struct Query: Hashable, Sendable {
        var search = ""
        var kind = OrderKindFilter.any
        var business: ID?

        var isFiltering: Bool {
            !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || kind != .any || business != nil
        }
    }

    private(set) var status: LoadStatus<[OrderSummary]> = .idle
    private(set) var hasNextPage = false
    private(set) var loadingMore = false
    /// The query the rows on screen answer.
    private(set) var applied = Query()

    private let client: GraphQLClient
    private let origin: URL
    /// The business the list is always scoped to (white label, a business's
    /// account on Go); a filter can't widen it.
    private let scope: ID?
    private var endCursor: String?
    /// Bumped by each new query, so a slow page for an old one is dropped.
    private var generation = 0

    static let pageSize = 20

    init(client: GraphQLClient, origin: URL, scope: ID?) {
        self.client = client
        self.origin = origin
        self.scope = scope
    }

    /// The first page for `query`. Rows already shown stay until it answers,
    /// so typing never blanks the list.
    func load(_ query: Query? = nil) async {
        let query = query ?? applied
        generation += 1
        let mine = generation
        if case .loaded = status {} else { status = .loading }
        do {
            let page = try await fetch(query, after: nil)
            guard mine == generation else { return }
            applied = query
            endCursor = page.pageInfo.endCursor
            hasNextPage = page.pageInfo.hasNextPage
            status = .loaded(page.nodes.map { $0.summary(origin: origin) })
        } catch {
            guard mine == generation else { return }
            if error.isCancellation {
                if case .loading = status { status = .idle }
                return
            }
            // A failed refresh of the same list keeps what's on screen.
            if case .loaded = status, query == applied { return }
            applied = query
            status = .failed(error.sessionsFriendlyMessage)
        }
    }

    /// The next page, appended.
    func loadMore() async {
        guard hasNextPage, !loadingMore, case .loaded(let rows) = status else { return }
        let mine = generation
        loadingMore = true
        defer { loadingMore = false }
        do {
            let page = try await fetch(applied, after: endCursor)
            guard mine == generation else { return }
            let known = Set(rows.map(\.id))
            endCursor = page.pageInfo.endCursor
            hasNextPage = page.pageInfo.hasNextPage
            status = .loaded(rows + page.nodes.map { $0.summary(origin: origin) }.filter { !known.contains($0.id) })
        } catch {
            // The rows already shown stay; scrolling back down tries again.
        }
    }

    private func fetch(_ query: Query, after: String?) async throws -> GraphQLPageConnection<PurchaseOrderData> {
        let search = query.search.trimmingCharacters(in: .whitespacesAndNewlines)
        let result = try await client.run(PurchaseOrdersQuery(variables: .init(
            first: Self.pageSize,
            after: after,
            business: (scope ?? query.business).map { EntityRef(id: $0) },
            kinds: query.kind.kinds,
            search: search.isEmpty ? nil : search
        )))
        guard let orders = result.me?.orders else { throw URLError(.userAuthenticationRequired) }
        return orders
    }
}

// MARK: - Views

/// The orders of a list, in one grouped card: each opens its receipt, the
/// last one asks for the next page.
struct PurchaseOrderRows: View {
    let orders: [OrderSummary]
    let showsBusiness: Bool
    let loadingMore: Bool
    let onReachEnd: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(orders) { order in
                PurchaseOrderRowButton(order: order, showsBusiness: showsBusiness)
                    .onAppear { if order.id == orders.last?.id { onReachEnd() } }
                if order.id != orders.last?.id || loadingMore {
                    Divider().padding(.leading, SessionsSpacing.md + ProductMiniCard.Size.list.width + SessionsSpacing.md)
                }
            }
            if loadingMore {
                OrderRowSkeleton()
                    .padding(SessionsSpacing.md)
                    .transition(.opacity)
            }
        }
        .sessionsCardSurface(padding: 0)
    }
}

/// ``PurchaseOrderRows``'s shape while a page loads.
struct PurchaseOrderRowsSkeleton: View {
    var count = 3

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { index in
                OrderRowSkeleton().padding(SessionsSpacing.md)
                if index < count - 1 { Divider() }
            }
        }
        .sessionsCardSurface(padding: 0)
        .accessibilityHidden(true)
    }
}

/// An order that opens its receipt — a tap, or View receipt from its menu.
/// A pending checkout has no receipt and doesn't open.
private struct PurchaseOrderRowButton: View {
    let order: OrderSummary
    let showsBusiness: Bool

    @State private var receipt = ReceiptOpener()

    var body: some View {
        Group {
            if let link = order.receiptLink {
                Button { receipt.open(link) } label: { content }
                    .buttonStyle(.plain)
                    .disabled(receipt.isOpening)
                    .accessibilityHint(L10n.string("orders.viewReceipt", table: .account))
                    // A press and hold: the order whole — every line, how
                    // it was paid, the total — with View receipt under it.
                    .sessionsPeek {
                        Button { receipt.open(link) } label: {
                            Label(L10n.string("orders.viewReceipt", table: .account), systemImage: "doc.text")
                        }
                    } preview: {
                        OrderPeek(order: order, showsBusiness: showsBusiness)
                    }
            } else {
                content
            }
        }
        .receiptPreview(receipt)
    }

    private var content: some View {
        OrderRow(order: order, showsBusiness: showsBusiness)
            .opacity(receipt.isOpening ? 0.6 : 1)
            .padding(SessionsSpacing.md)
            .contentShape(Rectangle())
    }
}

/// Every order the viewer placed, newest first — session bookings as much
/// as what they bought — paged as they scroll, searched and filtered by Type
/// (and on Go's own Purchases, by business) on the server. Opened from the
/// Purchases screen's ⋯ menu.
struct PurchaseOrdersScreen: View {
    let scope: ID?
    let showsBusiness: Bool

    @Environment(VerticalsHost.self) private var host
    @Environment(AccountHost.self) private var accountHost
    @Environment(\.brandTheme) private var brand
    @State private var model: PurchaseOrderListModel?
    @State private var query = PurchaseOrderListModel.Query()
    @State private var businesses: [PurchaseOrderData.Business] = []

    var body: some View {
        LoadingView(
            model?.status ?? .idle,
            isEmpty: { $0.isEmpty },
            retry: { Task { await model?.load(query) } }
        ) { orders in
            ScrollView {
                PurchaseOrderRows(
                    orders: orders,
                    showsBusiness: showsBusiness && query.business == nil,
                    loadingMore: model?.loadingMore ?? false
                ) {
                    Task { await model?.loadMore() }
                }
                .padding()
                .sessionsAnimation(value: model?.loadingMore)
            }
            .refreshable { await model?.load() }
        } empty: {
            if model?.applied.isFiltering == true {
                SessionsEmptyState(OrderCopy.noMatch, message: nil, systemImage: "magnifyingglass")
            } else {
                SessionsEmptyState(OrderCopy.empty, message: nil, systemImage: "bag")
            }
        } skeleton: {
            ScrollView {
                PurchaseOrderRowsSkeleton(count: 6).padding()
            }
            .scrollDisabled(true)
        }
        .background(brand.surfaceSecondaryBackground)
        .navigationTitle(OrderCopy.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $query.search,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: OrderCopy.search
        )
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) { filterMenu }
        }
        .task {
            if model == nil {
                model = PurchaseOrderListModel(client: accountHost.client, origin: host.webOrigin, scope: scope)
                async let businesses: Void = loadBusinesses()
                await model?.load(query)
                await businesses
            } else if model?.status.needsLoad == true {
                await model?.load(query)
            }
        }
        // A search waits for a pause in typing, so the server is asked once
        // per pause rather than per letter; a filter applies at once.
        .task(id: query) {
            guard let model, query != model.applied else { return }
            if query.search != model.applied.search {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
            }
            await model.load(query)
        }
    }

    /// Type, and across businesses, Business.
    private var filterMenu: some View {
        SessionsFilterMenu(isFiltering: query.kind != .any || query.business != nil) {
            OrderKindPicker(kind: $query.kind)
            if businesses.count > 1 {
                Picker(OrderCopy.business, selection: $query.business) {
                    Text(OrderCopy.any).tag(ID?.none)
                    ForEach(businesses) { business in
                        Text(business.name).tag(ID?.some(business.id))
                    }
                }
                .pickerStyle(.menu)
            }
        }
    }

    /// The businesses Go's filter offers; none on a business's own list.
    private func loadBusinesses() async {
        guard showsBusiness, scope == nil else { return }
        if let result = try? await accountHost.client.run(PurchaseOrderBusinessesQuery()) {
            businesses = (result.me?.participatingBusinesses ?? [])
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }
}

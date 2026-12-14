#if canImport(UIKit)
import SwiftUI
import SessionsDesignSystem
import SessionsGraphQL
import SessionsHomeBlocks
import SessionsModels
import SessionsVerticals

/// The business's passes, memberships, gift cards and goods — the page Home's
/// products block, a hero's Shop button and a pricing table's Select push.
public struct BuyerProductsView: View {
    @Environment(BuyerHost.self) private var session
    @Environment(BusinessChromeModel.self) private var chrome
    @Environment(VerticalsHost.self) private var host
    @Environment(BuyerRouter.self) private var router
    @Environment(\.brandTheme) private var brand
    @State private var model: BusinessCatalogModel?
    @State private var selectedProduct: ProductSheetRequest?
    /// Pushed inside another tab's stack (Home's "See all"), rather than a
    /// tab with a stack of its own.
    private let embedded: Bool

    public init(embedded: Bool = false) {
        self.embedded = embedded
    }

    public var body: some View {
        if embedded {
            page
        } else {
            NavigationStack { page }
        }
    }

    private var page: some View {
            Group {
                if let model {
                    content(model)
                } else {
                    loading
                }
            }
            .navigationTitle(L10n.string("products.title"))
            // The business's pill, opening its nav (where the host has one):
            // the shop sits under Home.
            .businessNavTitle(.shop, pageTitle: L10n.string("products.title"), hasBackButton: embedded, barActions: 0)
            .background(brand.surfaceSecondaryBackground)
            .task(id: session.handle) {
                let model = BusinessCatalogModel(
                    client: session.client,
                    handle: session.handle
                )
                self.model = model
                await model.load()
            }
            .onChange(of: router.pendingProduct, initial: true) { _, _ in applyPendingProduct() }
            .onChange(of: catalogLoaded) { _, _ in applyPendingProduct() }
            .sheet(item: $selectedProduct) { request in
                ProductPurchaseSheet(product: request.product, seller: seller, startsAtCheckout: request.atCheckout, signIn: { purpose in
                    AnyView(
                        session.signInView(purpose: purpose)
                            .brandTheme(brand)
                            .tint(brand.accentTextColor)
                    )
                }, onBook: router.offers(.schedule) ? { router.selection = .schedule } : nil) {
                    session.purchased(BuyerPurchaseEvent(productID: request.product.id, productName: request.product.name))
                    Task { await model?.load() }
                }
                .environment(host)
                .brandTheme(brand)
            }
    }

    private var catalogLoaded: Bool {
        if case .loaded = model?.status { return true }
        return false
    }

    /// Opens the product a home pricing-table "Select" asked for, once the
    /// catalog holds it.
    private func applyPendingProduct() {
        guard let id = router.pendingProduct,
              case .loaded(let payload) = model?.status else { return }
        let atCheckout = router.pendingProductAtCheckout
        router.pendingProduct = nil
        router.pendingProductAtCheckout = false
        if let product = payload.products.first(where: { $0.id == id }) {
            open(product, atCheckout: atCheckout)
        }
    }

    /// The board's own skeleton: section headings over grouped rows.
    private var loading: some View {
        ScrollView {
            PriceBoardSkeleton()
                .padding()
        }
        .scrollDisabled(true)
    }

    /// A root-relative (uploaded) or absolute section photo's URL.
    private static func assetURL(_ raw: String, base: URL) -> URL? {
        if let url = URL(string: raw), url.scheme != nil { return url }
        return URL(string: raw, relativeTo: base)?.absoluteURL
    }

    /// Opens a product's sheet — its price, terms and Buy — for anyone, as the
    /// web does. A signed-out viewer who needs an account is asked to sign in
    /// by Buy, from inside the sheet (`ProductCheckoutGate`).
    private func open(_ product: BusinessCatalogModel.ProductRow, atCheckout: Bool = false) {
        selectedProduct = ProductSheetRequest(product, atCheckout: atCheckout)
    }

    /// The business the sheet sells for: its name, time zone and guest policy.
    private var seller: ProductSeller {
        BusinessCatalogModel.seller(model?.status, chrome: chrome.chrome)
    }

    @ViewBuilder
    private func content(_ model: BusinessCatalogModel) -> some View {
        LoadingView(model.status, isEmpty: { $0.products.isEmpty }, retry: { Task { await model.load() } }) { payload in
            ScrollView {
                VStack(spacing: 0) {
                    PriceBoard(
                        items: ShopItem.catalogue(payload.products),
                        // Headed on the business's photos, in the home products
                        // block's heading style, as the web's board is.
                        sectionPhotos: payload.sectionImages.map {
                            ShopItem.Image(url: Self.assetURL($0.url, base: session.origin), thumbHash: $0.thumbHash)
                        },
                        headingStyle: payload.headingStyle,
                        currencyCode: payload.header.currency,
                        timeZone: TimeZone(identifier: payload.header.timezone) ?? .current,
                        taxAddedAtCheckout: payload.header.taxAddedAtCheckout
                    ) { item in
                        if let product = payload.products.first(where: { $0.id == item.id }) {
                            open(product)
                        }
                    }
                    .padding()
                    // Under the board, as at the foot of Home and the web's Shop
                    // page: redeem a gift card into this account.
                    if host.isSignedIn, let business = chrome.chrome, business.hasGiftCards {
                        ProductsRedeemGiftCard(client: session.client, businessId: business.id, handle: session.handle)
                            .padding(.top, SessionsSpacing.sm)
                            .padding(.bottom, SessionsSpacing.xl)
                    }
                }
            }
            .refreshable { await model.load() }
        } empty: {
            SessionsEmptyState(
                L10n.string("products.empty.title"),
                message: L10n.string("products.empty.description"),
                systemImage: "bag"
            )
        } skeleton: {
            loading
        }
    }
}
#endif

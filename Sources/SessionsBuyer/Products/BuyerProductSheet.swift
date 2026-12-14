#if canImport(UIKit)
import SwiftUI
import SessionsDesignSystem
import SessionsModels
import SessionsVerticals

public extension View {
    /// Presents one product's sheet — its price, terms and Buy, through to
    /// checkout — while `productID` names one of the business's products, as
    /// the products page opens it. `atCheckout` opens straight onto checkout.
    func buyerProductSheet(productID: Binding<ID?>, atCheckout: Bool = false) -> some View {
        modifier(BuyerProductSheet(productID: productID, atCheckout: atCheckout))
    }
}

/// Loads the business's catalog once a product is asked for, then presents
/// its sheet. An id the business doesn't sell clears the binding and opens
/// the products page instead, as Sessions Go's page does.
private struct BuyerProductSheet: ViewModifier {
    @Environment(BuyerHost.self) private var session
    @Environment(BusinessChromeModel.self) private var chrome
    @Environment(VerticalsHost.self) private var host
    @Environment(BuyerRouter.self) private var router
    @Environment(\.brandTheme) private var brand
    @Binding var productID: ID?
    let atCheckout: Bool
    @State private var model: BusinessCatalogModel?

    func body(content: Content) -> some View {
        content
            .task(id: productID) {
                guard productID != nil else { return }
                let catalog = model ?? BusinessCatalogModel(client: session.client, handle: session.handle)
                model = catalog
                if case .loaded = catalog.status {} else { await catalog.load() }
                if case .loaded(let payload) = catalog.status,
                   !payload.products.contains(where: { Self.matches($0.id, productID) }) {
                    productID = nil
                    router.showProducts()
                } else if case .failed = catalog.status {
                    productID = nil
                }
            }
            .sheet(item: request) { request in
                ProductPurchaseSheet(
                    product: request.product,
                    seller: BusinessCatalogModel.seller(model?.status, chrome: chrome.chrome),
                    startsAtCheckout: request.atCheckout,
                    signIn: { purpose in
                        AnyView(
                            session.signInView(purpose: purpose)
                                .brandTheme(brand)
                                .tint(brand.accentTextColor)
                        )
                    },
                    onBook: router.offers(.schedule) ? { router.selection = .schedule } : nil
                ) {
                    session.purchased(BuyerPurchaseEvent(productID: request.product.id, productName: request.product.name))
                    Task { await model?.load() }
                }
                .environment(host)
                .brandTheme(brand)
            }
    }

    /// Whether `product` is the one `wanted` names, by its global ID or the
    /// raw ID at its end.
    static func matches(_ product: ID, _ wanted: ID?) -> Bool {
        guard let wanted else { return false }
        return product == wanted || product.rawValue.hasSuffix("/\(wanted.rawValue)")
    }

    /// The asked-for product, once the catalog holds it.
    private var request: Binding<ProductSheetRequest?> {
        Binding(
            get: {
                guard let productID, case .loaded(let payload) = model?.status,
                      let product = payload.products.first(where: { Self.matches($0.id, productID) }) else { return nil }
                return ProductSheetRequest(product, atCheckout: atCheckout)
            },
            set: { if $0 == nil { productID = nil } }
        )
    }
}
#endif

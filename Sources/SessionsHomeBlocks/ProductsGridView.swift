import SwiftUI
import SessionsDesignSystem
import SessionsVerticals
import SessionsModels

/// The business's shop, drawn as the price board (``PriceBoard``): intro
/// offers to start, packs, memberships (a table when they have the allowance ×
/// term shape), gift cards and merchandise. A row opens its product when the
/// app handles `onSelectProduct`, else the products surface; the product's
/// sheet holds Buy, so no row carries one of its own.
struct ProductsGridView: View {
    let config: ProductsGridBlockConfig
    let context: HomeContext
    let onOpenProducts: @MainActor () -> Void
    var onSelectProduct: (@MainActor (ID) -> Void)? = nil

    var body: some View {
        let items = config.shopItems(base: context.assetBaseURL)
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                HomeBlockHeading(title: config.title ?? context.strings.productsTitle) {
                    HomeBlockHeadingAction(label: context.strings.productsAction, action: onOpenProducts)
                }
                PriceBoard(
                    items: items,
                    sectionPhotos: config.sectionPhotos(base: context.assetBaseURL),
                    headingStyle: config.boardHeadingStyle,
                    currencyCode: context.currencyCode,
                    timeZone: context.timeZone,
                    taxAddedAtCheckout: context.taxAddedAtCheckout
                ) { item in
                    if let onSelectProduct { onSelectProduct(item.id) } else { onOpenProducts() }
                }
            }
            .padding(.horizontal, SessionsSpacing.lg)
        }
    }
}

public extension ProductsGridBlockConfig {
    /// The photos the price board's section headings sit on, resolved
    /// against `base` — the products block's, which the whole products page
    /// heads its sections with too, as the web's does.
    func sectionPhotos(base: URL) -> [ShopItem.Image] {
        (sectionImages ?? []).map {
            ShopItem.Image(url: HomeAssetURL.resolve($0.url, base: base), thumbHash: $0.thumbhash)
        }
    }

    /// The board's heading look: the block's display style, else standard.
    var boardHeadingStyle: PriceBoard.HeadingStyle {
        headingStyle == .display ? .display : .standard
    }
}

public extension Array where Element == HomePageBlock {
    /// The page's products block, the one whose photos and heading style
    /// the products page borrows: the first shown, else the first at all.
    var productsGrid: ProductsGridBlockConfig? {
        first { $0.visible && $0.productsGrid != nil }?.productsGrid
            ?? first { $0.productsGrid != nil }?.productsGrid
    }
}

extension ProductsGridBlockConfig {
    /// The block's rows, as the web's price board lists them: every intro
    /// offer first, in place, then the rest. An intro offer the server lists
    /// in `introOffers` but leaves out of `items` is one this buyer can't buy
    /// (they've bought here before): it stays, marked for first-time visitors.
    func shopItems(base: URL) -> [ShopItem] {
        let itemIDs = Set(items.map(\.id))
        let intro = introOffers ?? items.filter { $0.introOffer == true }
        let introIDs = Set(intro.map(\.id))
        let introRows = intro.map { gridItem in
            var row = ShopItem(gridItem: gridItem, base: base)
            row.firstTimeOnly = !itemIDs.contains(gridItem.id)
            return row
        }
        return introRows + items.filter { !introIDs.contains($0.id) }.map { ShopItem(gridItem: $0, base: base) }
    }
}

extension ShopItem {
    /// A products-block item as the price board draws it; `base` resolves its
    /// root-relative photo.
    init(gridItem item: ProductsGridItem, base: URL) {
        let kind: ShopItem.Kind = switch item.kind {
        case .pass: .pass
        case .membership: .membership
        case .giftCard: .giftCard
        case .physicalProduct: .physicalProduct
        case .unknown: .other
        }
        self.init(
            id: item.id,
            name: item.name,
            kind: kind,
            priceCents: item.priceCents,
            effectivePriceCents: item.effectivePriceCents,
            introOffer: item.introOffer ?? false,
            sessionCount: item.sessionCount,
            billingCycle: item.billingCycle.map {
                ProductOffer.BillingCycle(interval: $0.interval.rawValue, count: $0.count)
            },
            minimumBillingIntervals: item.minimumBillingIntervals,
            expiresAfter: item.expiration?.after.map { ProductOffer.Expiration(value: $0.value, unit: $0.unit) },
            expiresAt: item.expiration?.at?.date,
            soldOut: item.soldOut ?? false,
            image: item.featuredImage.map {
                ShopItem.Image(url: HomeAssetURL.resolve($0.url, base: base), thumbHash: $0.thumbhash)
            }
        )
    }
}

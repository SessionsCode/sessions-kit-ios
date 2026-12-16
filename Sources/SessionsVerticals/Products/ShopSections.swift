import Foundation
import SessionsModels

/// One product as the shop's price board draws it — the fields both iPhone
/// shop surfaces have: the home page's products block (`ProductsGridItem`)
/// and the storefront catalogue (`ProductOffer`). Each maps its own model in.
public struct ShopItem: Identifiable, Sendable, Hashable {
    public enum Kind: String, Sendable, Hashable {
        case pass, membership, giftCard, physicalProduct, other
    }

    /// A photo: an absolute URL with its ThumbHash placeholder.
    public struct Image: Sendable, Hashable {
        public let url: URL?
        public let thumbHash: String?

        public init(url: URL?, thumbHash: String? = nil) {
            self.url = url
            self.thumbHash = thumbHash
        }

        /// The photo asked of the image CDN at `pixels` wide (WebP), as the
        /// web's `Image renderWidth` asks: `?w=…&format=webp` on an upload
        /// URL with no query of its own. Anything else passes through.
        public func resized(width pixels: Int) -> Image {
            guard let url, url.scheme == "https" || url.scheme == "http",
                  var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  components.query == nil
            else { return self }
            components.queryItems = [
                URLQueryItem(name: "w", value: String(pixels)),
                URLQueryItem(name: "format", value: "webp"),
            ]
            return Image(url: components.url ?? url, thumbHash: thumbHash)
        }
    }

    public let id: ID
    public let name: String
    public let kind: Kind
    /// List price in cents.
    public let priceCents: Int
    /// What this viewer pays; below `priceCents` when a rule applies.
    public let effectivePriceCents: Int
    /// A first-purchase-only offer.
    public let introOffer: Bool
    /// A pass's total or a membership's per-cycle allowance; nil = unlimited.
    public let sessionCount: Int?
    public let billingCycle: ProductOffer.BillingCycle?
    /// A membership's minimum commitment in billing intervals; nil = none.
    public let minimumBillingIntervals: Int?
    /// How long a purchase stays usable after it's bought.
    public let expiresAfter: ProductOffer.Expiration?
    /// A fixed last day of use.
    public let expiresAt: Date?
    public let soldOut: Bool
    /// The product's featured photo.
    public let image: Image?
    /// An intro offer the viewer can no longer buy: listed, marked "For
    /// first-time visitors".
    public var firstTimeOnly: Bool = false

    public init(
        id: ID,
        name: String,
        kind: Kind,
        priceCents: Int,
        effectivePriceCents: Int? = nil,
        introOffer: Bool = false,
        sessionCount: Int? = nil,
        billingCycle: ProductOffer.BillingCycle? = nil,
        minimumBillingIntervals: Int? = nil,
        expiresAfter: ProductOffer.Expiration? = nil,
        expiresAt: Date? = nil,
        soldOut: Bool = false,
        image: Image? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.priceCents = priceCents
        self.effectivePriceCents = effectivePriceCents ?? priceCents
        self.introOffer = introOffer
        self.sessionCount = sessionCount
        self.billingCycle = billingCycle
        self.minimumBillingIntervals = minimumBillingIntervals
        self.expiresAfter = expiresAfter
        self.expiresAt = expiresAt
        self.soldOut = soldOut
        self.image = image
    }
}

public extension ShopItem {
    /// A storefront catalogue product as the board draws it.
    init(offer: ProductOffer) {
        let kind: Kind = switch offer.kind {
        case .pass: .pass
        case .membership: .membership
        case .giftCard: .giftCard
        case .physical: .physicalProduct
        case .other: .other
        }
        self.init(
            id: offer.id,
            name: offer.name,
            kind: kind,
            priceCents: offer.price,
            effectivePriceCents: offer.effectivePrice,
            introOffer: offer.introOffer,
            sessionCount: offer.sessionCount,
            billingCycle: offer.billingCycle,
            minimumBillingIntervals: offer.minimumBillingIntervals,
            expiresAfter: offer.expiresAfter,
            expiresAt: offer.expiresAt,
            soldOut: offer.soldOut,
            image: offer.imageURL.map { Image(url: $0) }
        )
        firstTimeOnly = offer.isFirstTimeOnly
    }
}

public extension ShopItem {
    /// A storefront catalogue as the board lists it: intro offers first, then
    /// cheapest first — the order the home page's products block arrives in,
    /// so the Products tab and the business page agree. Stable for ties.
    static func catalogue(_ offers: [ProductOffer]) -> [ShopItem] {
        offers
            .map(ShopItem.init(offer:))
            .enumerated()
            .sorted { lhs, rhs in
                if lhs.element.introOffer != rhs.element.introOffer {
                    return lhs.element.introOffer
                }
                if lhs.element.effectivePriceCents != rhs.element.effectivePriceCents {
                    return lhs.element.effectivePriceCents < rhs.element.effectivePriceCents
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }
}

/// One row of the membership table: an allowance, one cell per term.
public struct ShopMembershipRow: Sendable, Hashable {
    /// Per-cycle allowance; nil for unlimited.
    public let sessionCount: Int?
    /// Aligned with ``ShopMembershipTable/terms``; nil where no plan exists.
    public let cells: [ShopItem?]
}

/// Memberships laid out by allowance (rows) and minimum term (columns).
public struct ShopMembershipTable: Sendable, Hashable {
    public let billingCycle: ProductOffer.BillingCycle
    /// Minimum billing intervals per column, ascending; 0 is no commitment.
    public let terms: [Int]
    public let rows: [ShopMembershipRow]

    /// Whether the cell at `index` of `row` is drawn filled with the accent:
    /// a committed term that costs less than the same allowance with no
    /// commitment. Otherwise it looks like the no-commitment cell.
    public func isFilled(_ row: ShopMembershipRow, at index: Int) -> Bool {
        guard index > 0, terms.first == 0,
              let base = row.cells.first ?? nil,
              index < row.cells.count, let cell = row.cells[index]
        else { return false }
        return cell.effectivePriceCents < base.effectivePriceCents
    }
}

/// How a business's shop is sectioned — the one layout the web's products
/// block, the embeds and the native shop screens all draw ("price board"). A
/// port of the web's shop sections; keep the two in step.
///
/// - **Start here** holds every intro offer, whatever its kind, so a new buyer
///   meets the first-visit price before the catalogue.
/// - **Packs** are the remaining passes, pay-once.
/// - **Memberships** become a small table when the catalogue has the common
///   "frequency × term" shape (4 / 8 / unlimited a month, each month-to-month
///   and on a 6-month commitment). Anything that doesn't fit the table stays a
///   plain row beneath it, in input order.
/// - **Gift cards** and **goods** keep their own sections.
///
/// An unknown kind is dropped, never shown as goods. A table never has more
/// than three term columns; past that every membership is a row.
///
/// Pure and order-preserving: callers pass items already in display order.
public struct ShopSections: Sendable, Hashable {
    public let start: [ShopItem]
    public let packs: [ShopItem]
    public let membershipTable: ShopMembershipTable?
    /// Memberships the table doesn't hold (or all of them, with no table).
    public let membershipRows: [ShopItem]
    public let giftCards: [ShopItem]
    public let goods: [ShopItem]

    /// A membership's commitment as a column key: 0 for none, else the count.
    public static func term(_ item: ShopItem) -> Int {
        let minimum = item.minimumBillingIntervals ?? 0
        return minimum > 1 ? minimum : 0
    }

    /// Every membership the section holds, table cells and rows alike.
    public var memberships: [ShopItem] {
        (membershipTable?.rows.flatMap { $0.cells.compactMap { $0 } } ?? []) + membershipRows
    }

    /// The billing cycle every membership in the section shares, for the
    /// "Billed monthly" note; nil when they differ or one has none.
    public var sharedMembershipCycle: ProductOffer.BillingCycle? {
        let all = memberships
        guard let first = all.first?.billingCycle else { return nil }
        return all.allSatisfy { $0.billingCycle == first } ? first : nil
    }

    /// `tables: false` lists every membership as a row — the board at
    /// accessibility text sizes, where a table's columns can't fit.
    public init(_ items: [ShopItem], tables: Bool = true) {
        var start: [ShopItem] = []
        var packs: [ShopItem] = []
        var memberships: [ShopItem] = []
        var giftCards: [ShopItem] = []
        var goods: [ShopItem] = []
        for item in items {
            if item.introOffer { start.append(item) }
            else if item.kind == .pass { packs.append(item) }
            else if item.kind == .membership { memberships.append(item) }
            else if item.kind == .giftCard { giftCards.append(item) }
            else if item.kind == .physicalProduct { goods.append(item) }
        }

        let (table, inTable) = tables ? Self.membershipTable(memberships) : (nil, [])
        self.start = start
        self.packs = packs
        self.membershipTable = table
        self.membershipRows = memberships.indices.filter { !inTable.contains($0) }.map { memberships[$0] }
        self.giftCards = giftCards
        self.goods = goods
    }

    private struct CellKey: Hashable {
        let count: Int?
        let term: Int
    }

    /// The frequency × term table (and the indices of the plans it holds), or
    /// nil when the memberships don't have that shape. A table needs at least
    /// two terms and two allowances that each come in two or more of those
    /// terms — anything thinner reads better as rows.
    private static func membershipTable(_ memberships: [ShopItem]) -> (ShopMembershipTable?, Set<Int>) {
        // One billing cadence per table: the most common one among the plans
        // (the first to reach that count on a tie, as the web's Map order).
        var groupOrder: [ProductOffer.BillingCycle] = []
        var byCycle: [ProductOffer.BillingCycle: [Int]] = [:]
        for (index, item) in memberships.enumerated() {
            guard let cycle = item.billingCycle else { continue }
            if byCycle[cycle] == nil { groupOrder.append(cycle) }
            byCycle[cycle, default: []].append(index)
        }
        var candidates: [Int] = []
        for cycle in groupOrder {
            let group = byCycle[cycle] ?? []
            if group.count > candidates.count { candidates = group }
        }
        guard candidates.count >= 4 else { return (nil, []) }

        // First plan wins a (allowance, term) cell; a duplicate stays a row.
        var cells: [CellKey: Int] = [:]
        var cellOrder: [CellKey] = []
        for index in candidates {
            let item = memberships[index]
            let key = CellKey(count: item.sessionCount, term: term(item))
            if cells[key] == nil {
                cells[key] = index
                cellOrder.append(key)
            }
        }

        // An allowance earns a row when it comes in at least two terms; a term
        // earns a column when at least two of those rows offer it.
        var countOrder: [Int?] = []
        var termsByCount: [Int?: Set<Int>] = [:]
        for key in cellOrder {
            if termsByCount[key.count] == nil { countOrder.append(key.count) }
            termsByCount[key.count, default: []].insert(key.term)
        }
        var rowCounts = countOrder.filter { (termsByCount[$0]?.count ?? 0) >= 2 }
        var termUse: [Int: Int] = [:]
        for count in rowCounts {
            for term in termsByCount[count] ?? [] { termUse[term, default: 0] += 1 }
        }
        let terms = termUse.filter { $0.value >= 2 }.map(\.key).sorted()
        // Two to three columns; more reads better as rows on any screen.
        guard terms.count >= 2, terms.count <= 3 else { return (nil, []) }
        // Re-check rows against the surviving columns.
        rowCounts = rowCounts.filter { count in
            terms.filter { cells[CellKey(count: count, term: $0)] != nil }.count >= 2
        }
        guard rowCounts.count >= 2 else { return (nil, []) }

        // Allowances ascending, unlimited last.
        rowCounts.sort { lhs, rhs in
            switch (lhs, rhs) {
            case (nil, _): return false
            case (_, nil): return true
            case let (lhs?, rhs?): return lhs < rhs
            }
        }

        var held: Set<Int> = []
        let rows = rowCounts.map { count in
            ShopMembershipRow(
                sessionCount: count,
                cells: terms.map { term in
                    guard let index = cells[CellKey(count: count, term: term)] else { return nil }
                    held.insert(index)
                    return memberships[index]
                }
            )
        }
        let table = ShopMembershipTable(
            billingCycle: memberships[candidates[0]].billingCycle!,
            terms: terms,
            rows: rows
        )
        return (table, held)
    }
}

extension ShopItem {
    /// A product the sheet holds, as the price board would list it — so the
    /// sheet can word its facts the way the board's row does.
    init(_ product: ProductOffer) {
        let kind: Kind = switch product.kind {
        case .pass: .pass
        case .membership: .membership
        case .giftCard: .giftCard
        case .physical: .physicalProduct
        case .other: .other
        }
        self.init(
            id: product.id,
            name: product.name,
            kind: kind,
            priceCents: product.price,
            effectivePriceCents: product.effectivePrice,
            introOffer: product.introOffer,
            sessionCount: product.sessionCount,
            billingCycle: product.billingCycle,
            minimumBillingIntervals: product.minimumBillingIntervals,
            expiresAfter: product.expiresAfter,
            expiresAt: product.expiresAt,
            soldOut: product.soldOut
        )
    }
}

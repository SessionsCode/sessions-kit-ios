import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// The shop drawn as a studio's price board — the web's `PriceBoard` and the
/// Android `PriceBoard`:
/// Start here (intro offers), passes, memberships, gift cards and
/// merchandise, each under its own heading as one grouped list: every
/// product a row led by its small card (goods by their photo), its facts
/// under its name and its price trailing, and the row itself opens the
/// product, where Buy lives. Memberships with the common allowance × term
/// shape become a small table whose every price is a button (see
/// ``ShopSections``).
///
/// When the business has a photo for every section shown, each heading sits
/// on one of them; otherwise every heading stays plain, so a photo never
/// repeats and one section never looks louder than the rest.
///
/// An intro offer the viewer has bought past (`ShopItem.firstTimeOnly`)
/// stays listed, subdued and marked "For first-time visitors"; pressing it
/// says why in a popover rather than opening it.
///
/// At accessibility text sizes the table's columns can't fit, so every
/// membership is a row, and a row stacks its price under its name.
///
/// Presentation only: a press hands the product to `onSelect`, which opens
/// whatever purchase flow the host already uses. A sold-out product can't be
/// pressed. The rows' small cards wear `\.productCardIssuer`, the business's
/// mark.
public struct PriceBoard: View {
    /// How section titles look. `standard` is an ordinary sub-heading, a step
    /// below the block title above it; `display` is the opt-in poster look —
    /// heavy, condensed, uppercase, over a thick accent rule — for a brand
    /// whose own type is built that way.
    public enum HeadingStyle: Sendable, Hashable {
        case standard, display
    }

    let items: [ShopItem]
    let sectionPhotos: [ShopItem.Image]
    let headingStyle: HeadingStyle
    let currencyCode: String
    let timeZone: TimeZone
    /// Whether checkout adds tax to these prices, so each reads "+ tax".
    let taxAddedAtCheckout: Bool
    let onSelect: @MainActor (ShopItem) -> Void

    @Environment(\.businessVocabulary) private var vocabulary
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(
        items: [ShopItem],
        sectionPhotos: [ShopItem.Image] = [],
        headingStyle: HeadingStyle = .standard,
        currencyCode: String,
        timeZone: TimeZone = .current,
        taxAddedAtCheckout: Bool = false,
        onSelect: @escaping @MainActor (ShopItem) -> Void
    ) {
        self.items = items
        self.sectionPhotos = sectionPhotos
        self.headingStyle = headingStyle
        self.currencyCode = currencyCode
        self.timeZone = timeZone
        self.taxAddedAtCheckout = taxAddedAtCheckout
        self.onSelect = onSelect
    }

    public var body: some View {
        let large = dynamicTypeSize.isAccessibilitySize
        let sections = ShopSections(items, tables: !large)
        let shown = Self.boardSections(sections, vocabulary: vocabulary)
        let photos = Self.headingPhotos(sectionPhotos, sectionCount: shown.count)
        let wording = ShopWording(
            vocabulary: vocabulary,
            currencyCode: currencyCode,
            timeZone: timeZone,
            taxAddedAtCheckout: taxAddedAtCheckout
        )
        VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
            ForEach(Array(shown.enumerated()), id: \.element.key) { index, section in
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    ShopSectionHeading(title: section.title, note: section.note, photo: photos[index], style: headingStyle)
                    if section.key == .memberships, let table = sections.membershipTable {
                        ShopMembershipTableView(table: table, wording: wording, onSelect: onSelect)
                    }
                    if !section.items.isEmpty {
                        ShopRowGroup(
                            items: section.items,
                            wording: wording,
                            stacked: large,
                            introOffers: section.key == .start,
                            onSelect: onSelect
                        )
                    }
                }
            }
        }
    }

    // MARK: Sections

    struct BoardSection {
        enum Key: String { case start, packs, memberships, giftCards, goods }
        let key: Key
        let title: String
        let note: String?
        let items: [ShopItem]
    }

    /// The photo each shown section's heading sits on: one per section, in
    /// order, when the business has at least that many; otherwise none at
    /// all, so plain and photo headings never mix.
    nonisolated static func headingPhotos(_ photos: [ShopItem.Image], sectionCount: Int) -> [ShopItem.Image?] {
        guard sectionCount > 0, photos.count >= sectionCount else {
            return Array(repeating: nil, count: sectionCount)
        }
        // About a phone's width at 2×, not the original upload.
        return photos.prefix(sectionCount).map { $0.resized(width: 800) }
    }

    /// The sections with something in them, in board order, with their
    /// headings and notes.
    nonisolated static func boardSections(_ sections: ShopSections, vocabulary: BusinessVocabulary) -> [BoardSection] {
        let noun = BusinessVocabulary.name(vocabulary.session.term, plural: false)
        let nouns = BusinessVocabulary.inSentence(vocabulary.session.term, plural: true)
        let all: [BoardSection] = [
            BoardSection(
                key: .start,
                title: L10n.string("shop.startHere", table: .commerce),
                note: L10n.string("shop.startHereNote", table: .commerce),
                items: sections.start
            ),
            BoardSection(
                key: .packs,
                title: L10n.string("shop.packs \(noun) \(nouns)", table: .commerce),
                note: L10n.string("shop.packsNote", table: .commerce),
                items: sections.packs
            ),
            BoardSection(
                key: .memberships,
                title: L10n.string("shop.memberships", table: .commerce),
                // Only when every plan here bills on the same cycle.
                note: sections.sharedMembershipCycle.map(ShopWording.billedNote),
                items: sections.membershipRows
            ),
            BoardSection(
                key: .giftCards,
                title: L10n.string("shop.giftCards", table: .commerce),
                note: nil,
                items: sections.giftCards
            ),
            BoardSection(
                key: .goods,
                title: L10n.string("shop.goods", table: .commerce),
                note: nil,
                items: sections.goods
            ),
        ]
        return all.filter { !$0.items.isEmpty || ($0.key == .memberships && sections.membershipTable != nil) }
    }
}

// MARK: - Validity

/// How long a pass stays usable once bought (`ProductExpiration`, as
/// `Pass.expiration` and `PricingTableColumn.expiration` answer it): a span
/// after purchase or first class, or a fixed date.
public struct ProductExpiration: Decodable, Sendable, Hashable {
    public let after: ProductOffer.Expiration?
    public let at: DateTime?

    public init(after: ProductOffer.Expiration?, at: DateTime?) {
        self.after = after
        self.at = at
    }

    /// "Use within 3 months" / "Use by Mar 1" — the price board's validity,
    /// which every surface selling a pass says the same way; nil when it never
    /// expires or lasts mere hours. A fixed date reads on the business's
    /// calendar, with its year only when it isn't this one.
    public func validity(timeZone: TimeZone, now: Date = .now) -> String? {
        if let at {
            return L10n.string("shop.validUntil \(Self.shortDate(at.date, timeZone: timeZone, now: now))", table: .commerce)
        }
        guard let after else { return nil }
        let duration: String
        switch after.unit {
        case "years": duration = ShopWording.duration(after.value, unit: .years)
        case "months": duration = ShopWording.duration(after.value, unit: .months)
        case "weeks": duration = ShopWording.duration(after.value, unit: .weeks)
        case "days": duration = L10n.string("shop.term.days \(after.value)", table: .commerce)
        default: return nil
        }
        return L10n.string("shop.validFor \(duration)", table: .commerce)
    }

    /// "Mar 1", with the year only when it isn't this one ("Mar 1, 2027").
    static func shortDate(_ date: Date, timeZone: TimeZone, now: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var style = SessionsDateFormat.style(timeZone: timeZone).month(.abbreviated).day()
        if calendar.component(.year, from: date) != calendar.component(.year, from: now) {
            style = style.year()
        }
        return date.formatted(style)
    }
}

// MARK: - Wording

/// The board's words, as the web's shop labels word them. Never an inferred
/// frequency ("twice a week"): only what the business sells.
struct ShopWording {
    let vocabulary: BusinessVocabulary
    let currencyCode: String
    /// The business's zone, which a fixed "Use by" date is read in.
    let timeZone: TimeZone
    /// Whether checkout adds tax to the board's prices.
    var taxAddedAtCheckout = false
    var now: Date = .now

    enum Unit { case weeks, months, years }

    static func unit(_ interval: String) -> Unit {
        switch interval {
        case "weeks", "week": .weeks
        case "years", "year": .years
        default: .months
        }
    }

    /// A price on the board as every product surface says it: "$30" for a
    /// whole amount, "$33.80" otherwise, "Free" for nothing — the web's
    /// `shopPrice`, Kotlin's `shopPrice` and ``ProductSeller/listPrice(_:)``.
    func money(_ cents: Int) -> String {
        cents == 0 ? L10n.string("common.free") : Money.format(cents, currencyCode: currencyCode, precision: .trimmed)
    }

    /// "/month", "/2 weeks" — nil for anything but a membership.
    func cadence(_ item: ShopItem) -> String? {
        guard item.kind == .membership, let cycle = item.billingCycle else { return nil }
        return switch Self.unit(cycle.interval) {
        case .weeks: L10n.string("shop.cadence.weeks \(cycle.count)", table: .commerce)
        case .years: L10n.string("shop.cadence.years \(cycle.count)", table: .commerce)
        case .months: L10n.string("shop.cadence.months \(cycle.count)", table: .commerce)
        }
    }

    /// "+ tax" after the price when checkout adds it; never for a free
    /// product, nor a gift card, which is taxed when it's spent — the
    /// product sheet's `ProductSeller.taxNote(for:)`.
    func taxNote(_ item: ShopItem) -> String? {
        guard taxAddedAtCheckout, item.effectivePriceCents > 0, item.kind != .giftCard else { return nil }
        return L10n.string("sessionPrice.plusTax")
    }

    /// "$33.80/class" under a pack's price: what each visit comes to. Never
    /// for a single visit or a free pack.
    func unitPrice(_ item: ShopItem) -> String? {
        guard item.kind == .pass, let count = item.sessionCount, count > 1, item.effectivePriceCents > 0 else { return nil }
        let each = Int((Double(item.effectivePriceCents) / Double(count)).rounded())
        return vocabulary.productPerSessionPrice(money(each))
    }

    /// "$159.00 per month, plus tax" — the price as VoiceOver says it, never
    /// "slash month".
    func spokenPrice(_ item: ShopItem) -> String {
        var price = money(item.effectivePriceCents)
        if item.kind == .membership, let cycle = item.billingCycle {
            let period = ProductFormat.period(cycle)
            price = "\(price) \(L10n.string("shop.perPeriod \(period)", table: .commerce))"
        }
        guard let tax = taxNote(item) else { return price }
        return "\(price) \(tax)"
    }

    /// "was $120.00" when this viewer pays less than the list price.
    func spokenWas(_ item: ShopItem) -> String? {
        guard item.effectivePriceCents < item.priceCents else { return nil }
        return L10n.string("shop.was \(money(item.priceCents))", table: .commerce)
    }

    /// "Billed monthly", "Billed every 2 weeks" — under the memberships heading.
    static func billedNote(_ cycle: ProductOffer.BillingCycle) -> String {
        switch unit(cycle.interval) {
        case .weeks: L10n.string("shop.billed.weeks \(cycle.count)", table: .commerce)
        case .years: L10n.string("shop.billed.years \(cycle.count)", table: .commerce)
        case .months: L10n.string("shop.billed.months \(cycle.count)", table: .commerce)
        }
    }

    /// A table column heading: "Month to month" for no commitment, else the
    /// minimum term in the cycle's unit ("6 months").
    static func termLabel(_ minimumBillingIntervals: Int, cycle: ProductOffer.BillingCycle) -> String {
        let unit = unit(cycle.interval)
        if minimumBillingIntervals <= 1 {
            return switch unit {
            case .weeks: L10n.string("shop.noMinimum.weeks", table: .commerce)
            case .years: L10n.string("shop.noMinimum.years", table: .commerce)
            case .months: L10n.string("shop.noMinimum.months", table: .commerce)
            }
        }
        return duration(minimumBillingIntervals * cycle.count, unit: unit)
    }

    static func duration(_ count: Int, unit: Unit) -> String {
        switch unit {
        case .weeks: L10n.string("shop.term.weeks \(count)", table: .commerce)
        case .years: L10n.string("shop.term.years \(count)", table: .commerce)
        case .months: L10n.string("shop.term.months \(count)", table: .commerce)
        }
    }

    /// "Use within 3 months" / "Use by Mar 1"; nil when it never expires or
    /// lasts mere hours.
    func validity(_ item: ShopItem) -> String? {
        ProductExpiration(after: item.expiresAfter, at: item.expiresAt.map(DateTime.init))
            .validity(timeZone: timeZone, now: now)
    }

    /// "4 classes per month" / "Unlimited classes" — a membership's allowance.
    func allowance(_ item: ShopItem, cycle: ProductOffer.BillingCycle) -> String {
        guard let count = item.sessionCount else { return vocabulary.productUnlimitedSessions }
        if cycle.count != 1 {
            return String(localized: "products.creditsPerCycle \(count)", bundle: .module)
        }
        return vocabulary.productSessionsPerPeriod(count, period: ProductFormat.period(cycle))
    }

    /// The facts under a row's name: a pass's count and validity ("5
    /// classes", "Use within 3 months"; an unlimited pass says so and keeps
    /// its time limit), a membership's allowance and any minimum term. What
    /// each visit comes to sits under the price instead (``unitPrice(_:)``),
    /// as the web's board draws it.
    func metaParts(_ item: ShopItem) -> [String] {
        var parts: [String] = []
        if item.kind == .membership, let cycle = item.billingCycle {
            parts.append(allowance(item, cycle: cycle))
            let term = ShopSections.term(item)
            if term > 0 {
                let label = Self.termLabel(term, cycle: cycle)
                parts.append(L10n.string("shop.minimumTerm \(label)", table: .commerce))
            }
        } else if item.kind == .pass {
            parts.append(item.sessionCount.map { vocabulary.productSessionCount($0) } ?? vocabulary.productUnlimitedSessions)
            if let validity = validity(item) { parts.append(validity) }
        }
        return parts
    }

    /// The facts as one plain line ("5 classes · Use within 3 months"), for
    /// VoiceOver and tests.
    func meta(_ item: ShopItem) -> String {
        metaParts(item).joined(separator: " · ")
    }

    /// The facts as the row draws them: each kept whole, never a line that
    /// ends on its "·" (``FactLine``).
    func displayMeta(_ item: ShopItem) -> String {
        FactLine.join(metaParts(item))
    }

    /// "4 classes" / "Unlimited" — a membership table row's label.
    func allowanceRowLabel(_ sessionCount: Int?) -> String {
        guard let sessionCount else { return L10n.string("shop.unlimited", table: .commerce) }
        return vocabulary.productSessionCount(sessionCount)
    }

    var soldOutLabel: String { L10n.string("shop.soldOut", table: .commerce) }
    var firstTimeOnlyLabel: String { L10n.string("products.firstTimeOnly") }

    /// Why an intro offer isn't the viewer's to buy: "Intro offers are for
    /// your first purchase at Harbour Yoga Downtown. You've bought here before, so
    /// this one isn't available." Without the business's name, the general
    /// line.
    static func firstTimeOnlyReason(businessName: String?) -> String {
        guard let name = businessName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            return L10n.string("products.firstTimeOnly.reason")
        }
        return L10n.format("products.firstTimeOnly.reasonAt %@", name)
    }

    /// What VoiceOver reads for a row: "5 Class Pack, 5 classes · Use within
    /// 3 months · $33.80/class, $169.00 plus tax, was $199.00" — then "Sold
    /// out", or for an intro offer the viewer can't buy, who it's for and why.
    func rowAccessibilityLabel(_ item: ShopItem, businessName: String? = nil) -> String {
        let facts = (metaParts(item) + [unitPrice(item)].compactMap { $0 }).joined(separator: " · ")
        let status: [String?] = if item.soldOut {
            [soldOutLabel]
        } else if item.firstTimeOnly {
            [firstTimeOnlyLabel, Self.firstTimeOnlyReason(businessName: businessName)]
        } else {
            []
        }
        return Self.join([item.name, facts, spokenPrice(item), spokenWas(item)] + status)
    }

    /// What VoiceOver reads for a table cell, which stands for its row and
    /// column headings: "8 classes, 6 months, $199.00 per month".
    func cellAccessibilityLabel(_ item: ShopItem, sessionCount: Int?, term: Int, cycle: ProductOffer.BillingCycle) -> String {
        Self.join([
            allowanceRowLabel(sessionCount),
            Self.termLabel(term, cycle: cycle),
            spokenPrice(item),
            spokenWas(item),
            item.soldOut ? soldOutLabel : nil,
        ])
    }

    static func join(_ parts: [String?]) -> String {
        parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

// MARK: - Heading

/// A section's heading with its note at the trailing end — or, on a photo,
/// at the foot of a short band. Standard is a plain sub-heading; display is
/// condensed uppercase over a thick accent rule.
private struct ShopSectionHeading: View {
    let title: String
    let note: String?
    let photo: ShopItem.Image?
    let style: PriceBoard.HeadingStyle

    @Environment(\.brandTheme) private var brand
    @ScaledMetric(relativeTo: .title) private var displaySize: CGFloat = 26
    // A step over a row's 17pt name and under the block's 20pt title.
    @ScaledMetric(relativeTo: .headline) private var standardSize: CGFloat = 18
    @ScaledMetric(relativeTo: .title) private var bandHeight: CGFloat = 96

    var body: some View {
        if let photo {
            // The band is as tall as its heading (at least `bandHeight`); the
            // photo fills behind it. Drawn in the band's own frame, a photo
            // in a ZStack would size the band to the picture: nearly the
            // screen's height for a tall one.
            content(ink: .sessionsOnMedia, noteInk: Color.sessionsOnMedia.opacity(0.82))
                .padding(.horizontal, SessionsSpacing.lg)
                .padding(.vertical, SessionsSpacing.md)
                .frame(maxWidth: .infinity, minHeight: bandHeight, alignment: .bottomLeading)
                .background {
                    ZStack {
                        Color(white: 0)
                        AsyncImage(url: photo.url) { phase in
                            if let image = phase.image {
                                image.resizable().scaledToFill()
                            } else {
                                ThumbHash.averageColor(fromBase64: photo.thumbHash) ?? brand.placeholderFill
                            }
                        }
                        .opacity(0.78)
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                        .clipped()
                        LinearGradient(
                            stops: [
                                .init(color: Color(white: 0).opacity(0.72), location: 0),
                                .init(color: .clear, location: 0.75),
                            ],
                            startPoint: .bottom,
                            endPoint: .top
                        )
                    }
                    .clipped()
                    // A filled photo overflows the band; clipping hides
                    // the overflow but doesn't stop it taking taps, which
                    // left the heading's See all above it dead.
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                .clipShape(RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous))
        } else if style == .display {
            content(ink: brand.surfacePrimaryText, noteInk: brand.surfacePrimaryTextSubdued)
                .padding(.bottom, SessionsSpacing.sm)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(brand.accentColor)
                        .frame(height: 3)
                        .accessibilityHidden(true)
                }
        } else {
            content(ink: brand.surfacePrimaryText, noteInk: brand.surfacePrimaryTextSubdued)
        }
    }

    @ViewBuilder
    private func titleText(ink: Color) -> some View {
        switch style {
        case .display:
            Text(title)
                // Condensed through the brand's font, never `.fontWidth`,
                // which drops a loaded webfont (TREMBLE's Archivo) for the
                // regular system font.
                .font(brand.condensedHeadingFont(size: displaySize, weight: .heavy))
                .textCase(.uppercase)
                .foregroundStyle(ink)
        case .standard:
            Text(title)
                .font(brand.headingFont(size: standardSize, weight: .semibold))
                .foregroundStyle(ink)
        }
    }

    private func content(ink: Color, noteInk: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.md) {
            titleText(ink: ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if let note {
                Text(note)
                    .font(SessionsTypography.caption)
                    .foregroundStyle(noteInk)
                    .multilineTextAlignment(.trailing)
            }
        }
    }
}

// MARK: - Rows

/// A section's products as one grouped list, the web's ledger: rows under
/// one rounded surface, hairlines between them inset past the lead. Start
/// here's group wears a faint accent wash and border.
private struct ShopRowGroup: View {
    let items: [ShopItem]
    let wording: ShopWording
    let stacked: Bool
    let introOffers: Bool
    let onSelect: @MainActor (ShopItem) -> Void

    @Environment(\.brandTheme) private var brand

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Rectangle()
                        .fill(brand.surfacePrimaryBorder)
                        .frame(height: 1)
                        .padding(.leading, SessionsSpacing.lg + (ShopRow.hasLead(item) ? ShopRow.leadWidth + SessionsSpacing.md : 0))
                        .accessibilityHidden(true)
                }
                ShopRow(item: item, wording: wording, stacked: stacked) { onSelect(item) }
            }
        }
        .background {
            shape.fill(brand.surfacePrimaryBackground)
            if introOffers {
                shape.fill(brand.accentColor.opacity(0.09))
            }
        }
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                introOffers ? brand.accentColor.opacity(0.45) : brand.surfacePrimaryBorder,
                lineWidth: 1
            )
        )
    }
}

/// One product as a pressable row: its small card (goods: their photo), the
/// name with its facts under it, the price — "$149.00/month + tax" on one
/// line, what each visit comes to under it — then a quiet chevron. The row
/// opens the product, where Buy lives. `stacked` (accessibility text sizes)
/// puts the price under the name.
///
/// An intro offer the viewer has bought past is subdued, says "For
/// first-time visitors" (with an info mark) under its facts and drops the
/// chevron, and pressing it explains why in a popover; VoiceOver reads the
/// reason with the row.
private struct ShopRow: View {
    let item: ShopItem
    let wording: ShopWording
    let stacked: Bool
    let action: @MainActor () -> Void

    @Environment(\.brandTheme) private var brand
    @Environment(\.productCardIssuer) private var issuer
    @Environment(VerticalsHost.self) private var host: VerticalsHost?
    @ScaledMetric(relativeTo: .body) private var minHeight: CGFloat = 60
    @State private var showsReason = false

    /// A ``ProductMiniCard`` at its list size; a goods photo is as wide.
    static let leadWidth = ProductMiniCard.Size.list.width

    static func hasLead(_ item: ShopItem) -> Bool {
        item.kind != .physicalProduct || item.image != nil
    }

    private var unavailable: Bool { item.firstTimeOnly && !item.soldOut }
    private var reason: String { ShopWording.firstTimeOnlyReason(businessName: issuer?.name) }

    var body: some View {
        Button {
            if unavailable {
                showsReason = true
            } else {
                action()
            }
        } label: {
            Group {
                if stacked {
                    VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                        HStack(spacing: SessionsSpacing.md) {
                            lead
                            text
                        }
                        HStack(spacing: SessionsSpacing.md) {
                            price
                            Spacer(minLength: 0)
                            trailing
                        }
                    }
                } else {
                    HStack(spacing: SessionsSpacing.md) {
                        lead
                        text
                        price
                        trailing
                    }
                }
            }
            .padding(.leading, SessionsSpacing.lg)
            .padding(.trailing, SessionsSpacing.md)
            .padding(.vertical, SessionsSpacing.md)
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(ShopRowPressStyle())
        .disabled(item.soldOut)
        .opacity(item.soldOut ? 0.55 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(wording.rowAccessibilityLabel(item, businessName: issuer?.name))
        .accessibilityAddTraits(.isButton)
        .popover(isPresented: $showsReason) {
            Text(reason)
                .font(SessionsTypography.rowSubtitle)
                .foregroundStyle(brand.surfacePrimaryText)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 280, alignment: .leading)
                .padding(SessionsSpacing.lg)
                .presentationCompactAdaptation(.popover)
                // An opaque surface, not the system's glass.
                .presentationBackground(brand.surfacePrimaryBackground)
                .brandTheme(brand)
        }
    }

    @ViewBuilder private var lead: some View {
        Group {
            if item.kind == .physicalProduct {
                if let photo = item.image?.resized(width: 168) {
                    ShopThumbnail(image: photo, host: host)
                        .frame(width: Self.leadWidth, height: Self.leadWidth)
                        .clipShape(RoundedRectangle(cornerRadius: brand.radii.nested.md, style: .continuous))
                }
            } else {
                ProductMiniCard(
                    kind: cardKind,
                    issuer: issuer,
                    artURL: resolved(item.image?.url),
                    size: .list
                )
            }
        }
        .opacity(unavailable ? 0.5 : 1)
    }

    private var cardKind: ProductCardKind {
        switch item.kind {
        case .membership: .membership
        case .giftCard: .giftCard
        case .pass: .pass
        case .physicalProduct, .other: .other
        }
    }

    private func resolved(_ url: URL?) -> URL? {
        guard let url else { return nil }
        return host?.absolute(url) ?? url
    }

    private var text: some View {
        let parts = wording.metaParts(item)
        return VStack(alignment: .leading, spacing: 2) {
            Text(item.name)
                .font(SessionsTypography.rowTitleStrong)
                .foregroundStyle(unavailable ? brand.surfacePrimaryTextSubdued : brand.surfacePrimaryText)
            if !parts.isEmpty {
                // Wraps between facts with no "·" left at a line's end.
                FactsLineView(parts)
                    .font(SessionsTypography.caption)
                    .foregroundStyle(brand.surfacePrimaryTextSubdued)
            }
            if unavailable {
                Label(wording.firstTimeOnlyLabel, systemImage: "info.circle")
                    .labelStyle(ShopCueLabelStyle())
                    .font(SessionsTypography.caption.weight(.semibold))
                    .foregroundStyle(brand.surfacePrimaryTextSubdued)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .multilineTextAlignment(.leading)
    }

    private var price: some View {
        ShopPrice(
            item: item,
            wording: wording,
            ink: unavailable ? brand.surfacePrimaryTextSubdued : brand.surfacePrimaryText,
            secondaryInk: brand.surfacePrimaryTextSubdued,
            alignment: stacked ? .leading : .trailing
        )
    }

    @ViewBuilder private var trailing: some View {
        if item.soldOut {
            Text(wording.soldOutLabel)
                .font(SessionsTypography.caption.weight(.bold))
                .foregroundStyle(brand.surfacePrimaryTextSubdued)
                .fixedSize()
        } else if !unavailable {
            // The row opens the product: a quiet chevron, not a button.
            Image(systemName: "chevron.right")
                .font(SessionsTypography.caption.weight(.semibold))
                .foregroundStyle(brand.surfacePrimaryTextSubdued)
        }
    }
}

/// "For first-time visitors" with a small info mark before it, the cue that
/// pressing the row says more.
private struct ShopCueLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.xs) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

/// A board price: the struck list price first when this viewer pays less,
/// then the price in the heading face, its "/month" a step smaller and a
/// muted "+ tax" a step smaller again, on one line that never wraps. A
/// row's price says what each visit comes to under it; a table cell's
/// carries "/month + tax" under the amount, the only way it fits the cell.
private struct ShopPrice: View {
    enum Placement { case row, cell }

    let item: ShopItem
    let wording: ShopWording
    let ink: Color
    let secondaryInk: Color
    var alignment: HorizontalAlignment = .trailing
    var placement: Placement = .row

    @Environment(\.brandTheme) private var brand
    @ScaledMetric(relativeTo: .headline) private var priceSize: CGFloat = 18

    var body: some View {
        let amount = wording.money(item.effectivePriceCents)
        let cadence = wording.cadence(item)
        let tax = wording.taxNote(item)
        let struck = item.effectivePriceCents < item.priceCents ? wording.money(item.priceCents) : nil
        Group {
            switch placement {
            case .row:
                VStack(alignment: alignment, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.xs) {
                        if let struck { struckText(struck) }
                        Text("\(amountText(amount, size: priceSize))\(suffix(cadence: cadence, tax: tax, spaced: true))")
                    }
                    if let unit = wording.unitPrice(item) {
                        Text(unit)
                            .font(SessionsTypography.captionSmall)
                            .foregroundStyle(secondaryInk)
                    }
                }
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
            case .cell:
                VStack(spacing: 0) {
                    if let struck { struckText(struck) }
                    amountText(amount, size: priceSize - 1)
                    if cadence != nil || tax != nil {
                        suffix(cadence: cadence, tax: tax, spaced: cadence != nil)
                    }
                }
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
        }
        .accessibilityHidden(true)
    }

    private func struckText(_ struck: String) -> Text {
        Text(struck)
            .font(SessionsTypography.caption)
            .strikethrough()
            .foregroundStyle(secondaryInk)
    }

    private func amountText(_ amount: String, size: CGFloat) -> Text {
        Text(amount)
            .font(brand.headingFont(size: size, weight: .heavy))
            .foregroundStyle(ink)
    }

    /// "/month + tax": the unit a step under the amount, the tax note a step
    /// under the unit and muted, held to what's before it by a no-break
    /// space (`spaced`; a cell's line that starts with the note has none).
    private func suffix(cadence: String?, tax: String?, spaced: Bool) -> Text {
        let unit = Text(cadence ?? "")
            .font(SessionsTypography.caption.weight(.medium))
            .foregroundStyle(secondaryInk)
        guard let tax else { return unit }
        let note = Text((spaced ? "\u{00A0}" : "") + FactLine.whole(tax))
            .font(SessionsTypography.captionSmall)
            .foregroundStyle(secondaryInk)
        return Text("\(unit)\(note)")
    }
}

private struct ShopThumbnail: View {
    let image: ShopItem.Image
    let host: VerticalsHost?
    @Environment(\.brandTheme) private var brand

    var body: some View {
        AsyncImage(url: image.url.flatMap { host?.absolute($0) ?? $0 }) { phase in
            if let loaded = phase.image {
                loaded.resizable().scaledToFill()
            } else {
                ThumbHash.averageColor(fromBase64: image.thumbHash) ?? brand.placeholderFill
            }
        }
        .accessibilityHidden(true)
    }
}

/// A row's press: the row's surface darkens a hair, as the web's hover and
/// `:active`; a disabled (sold-out) row never changes.
private struct ShopRowPressStyle: ButtonStyle {
    @Environment(\.brandTheme) private var brand
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(brand.surfacePrimaryText.opacity(configuration.isPressed && isEnabled ? 0.06 : 0))
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

// MARK: - Membership table

/// Memberships by allowance (rows) and minimum term (columns). Every price is
/// a button that says its row and column to VoiceOver, so the headings
/// themselves are hidden from it. A committed price is filled with the
/// accent only when it's cheaper than going month to month.
private struct ShopMembershipTableView: View {
    let table: ShopMembershipTable
    let wording: ShopWording
    let onSelect: @MainActor (ShopItem) -> Void

    @Environment(\.brandTheme) private var brand
    @ScaledMetric(relativeTo: .body) private var scaledCellWidth: CGFloat = 100
    @ScaledMetric(relativeTo: .body) private var cellHeight: CGFloat = 52

    /// About 100pt, narrower when three terms share a phone's width.
    private var cellWidth: CGFloat {
        min(scaledCellWidth, table.terms.count >= 3 ? 84 : 120)
    }

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: SessionsSpacing.sm, verticalSpacing: SessionsSpacing.sm) {
            GridRow(alignment: .bottom) {
                Color.clear
                    .gridCellUnsizedAxes([.horizontal, .vertical])
                ForEach(table.terms, id: \.self) { term in
                    Text(ShopWording.termLabel(term, cycle: table.billingCycle))
                        .font(SessionsTypography.captionSmall.weight(.bold))
                        .textCase(.uppercase)
                        .tracking(0.6)
                        .foregroundStyle(brand.surfacePrimaryTextSubdued)
                        .multilineTextAlignment(.center)
                        .frame(width: cellWidth)
                        .accessibilityHidden(true)
                }
            }
            ForEach(table.rows, id: \.sessionCount) { row in
                GridRow(alignment: .center) {
                    Text(wording.allowanceRowLabel(row.sessionCount))
                        .font(SessionsTypography.rowSubtitle.weight(.semibold))
                        .foregroundStyle(brand.surfacePrimaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityHidden(true)
                    ForEach(Array(row.cells.enumerated()), id: \.offset) { index, item in
                        if let item {
                            cell(item, row: row, term: table.terms[index], filled: table.isFilled(row, at: index))
                        } else {
                            Color.clear.frame(width: cellWidth, height: 1)
                        }
                    }
                }
            }
        }
    }

    private func cell(_ item: ShopItem, row: ShopMembershipRow, term: Int, filled: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: brand.radii.nested.card, style: .continuous)
        return Button { onSelect(item) } label: {
            ShopPrice(
                item: item,
                wording: wording,
                ink: filled ? brand.accentOnColor : brand.surfacePrimaryText,
                secondaryInk: filled ? brand.accentOnColor : brand.surfacePrimaryTextSubdued,
                alignment: .center,
                placement: .cell
            )
            .padding(.horizontal, SessionsSpacing.xs)
            .padding(.vertical, SessionsSpacing.sm)
            .frame(width: cellWidth)
            .frame(minHeight: cellHeight)
            .background(filled ? brand.accentColor : brand.surfacePrimaryBackground, in: shape)
            .overlay(shape.strokeBorder(filled ? brand.accentColor : brand.surfacePrimaryBorder, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(ShopPressStyle())
        .disabled(item.soldOut)
        .opacity(item.soldOut ? 0.55 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(wording.cellAccessibilityLabel(
            item,
            sessionCount: row.sessionCount,
            term: term,
            cycle: table.billingCycle
        ))
        .accessibilityAddTraits(.isButton)
    }
}

/// A press that sinks a hair, as the web's `:active` scale; Reduce Motion
/// keeps it still, and a disabled (sold-out) control never moves.
private struct ShopPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let sinks = configuration.isPressed && isEnabled && !reduceMotion
        return configuration.label
            .scaleEffect(sinks ? 0.99 : 1)
            .animation(.easeOut(duration: 0.1), value: sinks)
    }
}

// MARK: - Skeleton

/// A loading price board in the board's own geometry: a section heading,
/// then a group of rows — the small card, a name over its facts, a price and
/// the chevron — so the page doesn't jump when the board arrives.
public struct PriceBoardSkeleton: View {
    let sections: Int
    let rows: Int

    @Environment(\.brandTheme) private var brand
    @ScaledMetric(relativeTo: .headline) private var standardSize: CGFloat = 18
    @ScaledMetric(relativeTo: .body) private var minHeight: CGFloat = 60

    public init(sections: Int = 2, rows: Int = 3) {
        self.sections = sections
        self.rows = rows
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
        VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
            ForEach(0..<sections, id: \.self) { _ in
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    SkeletonText(characters: 10, font: brand.headingFont(size: standardSize, weight: .semibold))
                    VStack(spacing: 0) {
                        ForEach(0..<rows, id: \.self) { index in
                            if index > 0 {
                                Rectangle()
                                    .fill(brand.surfacePrimaryBorder)
                                    .frame(height: 1)
                                    .padding(.leading, SessionsSpacing.lg + ProductMiniCard.Size.list.width + SessionsSpacing.md)
                            }
                            row
                        }
                    }
                    .background(shape.fill(brand.surfacePrimaryBackground))
                    .overlay(shape.strokeBorder(brand.surfacePrimaryBorder, lineWidth: 1))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.string("common.loading"))
    }

    private var row: some View {
        HStack(spacing: SessionsSpacing.md) {
            SkeletonView(cornerRadius: \.sm)
                .frame(width: ProductMiniCard.Size.list.width, height: ProductMiniCard.Size.list.width / 1.586)
            VStack(alignment: .leading, spacing: 2) {
                SkeletonText(characters: 16, font: SessionsTypography.rowTitleStrong)
                SkeletonText(characters: 24, font: SessionsTypography.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            SkeletonText(characters: 6, font: brand.headingFont(size: standardSize, weight: .heavy))
            Image(systemName: "chevron.right")
                .font(SessionsTypography.caption.weight(.semibold))
                .foregroundStyle(brand.placeholderFill)
        }
        .padding(.leading, SessionsSpacing.lg)
        .padding(.trailing, SessionsSpacing.md)
        .padding(.vertical, SessionsSpacing.md)
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
    }
}

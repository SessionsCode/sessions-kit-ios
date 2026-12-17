import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// A product's sheet: the product first, then its checkout stacked over it.
///
/// - **The product** — its card, large, on a stage lit in the business's
///   accent that runs edge to edge across the sheet's top (goods lead with
///   their photo instead), as a session's page leads with its photo; the
///   name and whose it is under it, then the price, big, with a quiet line
///   under it; the description; what it includes as the session sheet's
///   icon rows; its photos. A glass close button floats over the hero, and
///   once the heading has scrolled under it the session card's floating
///   header takes over: close, and the product in the business's pill.
///   Buy (Subscribe for a membership) carries no amount: the price is said
///   once, above it.
/// - **Checkout** — a sheet of its own stacked over the product, as a
///   session's booking stacks over its page, titled "Checkout": a summary
///   card, For me / As a gift as an inline chip, the order's fields,
///   payment, and a bar holding the total and Pay. The bar's total raises
///   the itemized order summary as a tray. Its X closes it back onto the
///   product.
/// - **Bought** — the checkout closes back onto the product, which now says
///   so: a Purchased tag, the booked row's check with what paid and the
///   confirmation code, "What's next" on its rail, and an "About this pass"
///   row folding the details into a sheet of their own.
///
/// The app decides who may open it (a signed-in viewer, or a guest where
/// `ProductSeller.guestCheckout(for:)` allows) and presents it as a sheet.
/// `startsAtCheckout` opens it with the checkout already stacked, for a
/// caller that has already shown the product. (A price list row opens the
/// product, where Buy lives.)
public struct ProductPurchaseSheet: View {
    @State private var model: ProductPurchaseModel?
    /// The sign-in sheet, over the product (Buy) or over the checkout (Pay).
    @State private var signingIn: SignInOver?
    @State private var showsCheckout = false
    let product: ProductOffer
    let seller: ProductSeller
    let startsAtCheckout: Bool
    let signIn: ((SignInPurpose) -> AnyView)?
    let onBook: (() -> Void)?
    let onPurchased: () -> Void

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary

    private enum SignInOver { case product, checkout }

    /// `signIn` is the app's sign-in screen, stacked over this sheet when a
    /// signed-out viewer who needs an account taps Buy: the app's own sign-in
    /// sheet hangs off its root and can't present while this one is up.
    /// `onBook` takes a buyer from the bought view to the schedule.
    public init(
        product: ProductOffer,
        seller: ProductSeller,
        startsAtCheckout: Bool = false,
        signIn: ((SignInPurpose) -> AnyView)? = nil,
        onBook: (() -> Void)? = nil,
        onPurchased: @escaping () -> Void = {}
    ) {
        self.product = product
        self.seller = seller
        self.startsAtCheckout = startsAtCheckout
        self.signIn = signIn
        self.onBook = onBook
        self.onPurchased = onPurchased
    }

    public var body: some View {
        Group {
            if let model {
                ProductDetailPage(model: model, onBuy: beginCheckout, onBook: onBook)
            } else {
                Color.clear
            }
        }
        .brandedSheetSurface(brand)
        // The business's accent on every control, whichever app presents
        // it: Go's own tint is Sessions purple, Blueprint's the brand.
        .tint(brand.accentTextColor)
        .sheet(isPresented: $showsCheckout) {
            if let model {
                checkout(model)
            }
        }
        .sheet(isPresented: signingInBinding(.product)) {
            // Signing in dismisses this onto the product sheet, now with the
            // checkout for the account.
            signIn?(.buy(product.name, from: seller.name))
        }
        .onChange(of: host.isSignedIn) { _, signedIn in
            if signedIn {
                model?.viewerSignedIn()
                Task { await model?.refreshPreview() }
            }
        }
        // Bought: the checkout closes onto the product, which now shows the
        // purchase.
        .onChange(of: model?.phase == .completed) { _, done in
            if done {
                showsCheckout = false
                onPurchased()
            }
        }
        // The gift is part of the basket the preview prices, so choosing it,
        // or finishing its recipient, re-prices.
        .onChange(of: model?.isGift) { Task { await model?.refreshPreview() } }
        .onChange(of: model?.giftComplete) { Task { await model?.refreshPreview() } }
        .onChange(of: model?.giftSendTiming) { Task { await model?.refreshPreview() } }
        .task(id: model == nil) { await model?.refreshPreview() }
        // The gift cards the buyer holds here, read for whoever is signed in
        // (again after a sign-in from Buy): the best of them is offered first.
        .task(id: [model != nil, host.isSignedIn]) {
            await model?.loadHeldGiftCards()
        }
        .onAppear {
            if model == nil {
                model = ProductPurchaseModel(host: host, product: product, seller: seller)
            }
        }
        // A storefront Buy opens straight onto the checkout, stacked over
        // the product's details: its X is the way to them. Presented once
        // the product's own sheet has settled, since a sheet asked for
        // mid-presentation is dropped.
        .task {
            guard startsAtCheckout, !product.isUnavailable else { return }
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled, !showsCheckout else { return }
            showsCheckout = true
        }
    }

    /// The checkout, a sheet of its own over the product, in the product's
    /// brand: what a session's booking is over its page.
    private func checkout(_ model: ProductPurchaseModel) -> some View {
        NavigationStack {
            ProductCheckoutPage(
                model: model,
                requestSignIn: { requestSignIn(over: .checkout) },
                // The card goes back to the product beneath, as the X does —
                // never while paying.
                onBack: { if model.phase != .submitting { showsCheckout = false } }
            )
                .brandedSheetSurface(brand)
        }
        .environment(host)
        .environment(\.businessVocabulary, vocabulary)
        .brandTheme(brand)
        .tint(brand.accentTextColor)
        .presentationBackground(brand.surfaceSecondaryBackground)
        .interactiveDismissDisabled(model.phase == .submitting)
        .sheet(isPresented: signingInBinding(.checkout)) {
            signIn?(.buy(product.name, from: seller.name))
        }
    }

    private func signingInBinding(_ over: SignInOver) -> Binding<Bool> {
        Binding(
            get: { signingIn == over },
            set: { if !$0, signingIn == over { signingIn = nil } }
        )
    }

    private func beginCheckout() {
        guard let model, !product.isUnavailable else { return }
        if model.gate == .signIn {
            requestSignIn(over: .product)
        } else {
            showsCheckout = true
        }
    }

    private func requestSignIn(over: SignInOver) {
        if signIn != nil {
            signingIn = over
        } else {
            host.requestSignIn(for: .buy(product.name, from: seller.name)) { beginCheckout() }
        }
    }
}

/// A product's sheet to open, and whether straight onto its checkout — one
/// value, so the sheet never reads a flag
/// set a moment after the product.
public struct ProductSheetRequest: Identifiable, Hashable, Sendable {
    public let product: ProductOffer
    public let atCheckout: Bool
    public var id: ProductOffer.ID { product.id }

    public init(_ product: ProductOffer, atCheckout: Bool = false) {
        self.product = product
        self.atCheckout = atCheckout
    }
}

// MARK: - The product

struct ProductDetailPage: View {
    let model: ProductPurchaseModel
    let onBuy: () -> Void
    let onBook: (() -> Void)?
    @Environment(VerticalsHost.self) private var host

    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showsMore = false
    /// The heading under the hero is in view; once it has gone under the
    /// close button, the floating header names the product instead.
    @State private var headingVisible = true
    /// The sheet's height and the hero's, for the scroll's runway.
    @State private var viewportHeight: CGFloat = 0
    @State private var heroHeight: CGFloat = 0
    /// The heading's top in the page, unscrolled.
    @State private var headingTop: CGFloat = 0
    /// The heading's height: at accessibility sizes it runs to several
    /// screens' worth of lines, and fades over all of them.
    @State private var headingHeight: CGFloat = 0

    private var product: ProductOffer { model.product }
    private var bought: Bool { model.phase == .completed }

    /// A good's lead photo — its featured image, else its first photo, as
    /// the web picks it — which leads its sheet as a session's photo leads
    /// its page. A card product leads with its card instead.
    private var photoURL: URL? {
        guard product.kind == .physical else { return nil }
        return host.absolute(product.imageURL ?? product.galleryURLs.first)
    }


    /// Where the floating header's foot sits: what the heading hands over to.
    private static let barBottom = CardFloatingHeaderMetrics.height
    /// How far the heading climbs as it fades under the header: short, so
    /// it has gone by the time the header's pill names the product.
    private static let headingFadeSpan: CGFloat = 56

    /// The span the heading fades over: the short one, except at
    /// accessibility text sizes, where the heading is many lines tall and a
    /// short fade would clear all of it while most was still on screen,
    /// leaving a blank band under the header. There it fades over its own
    /// height, so the words go as they reach the header.
    private var fadeSpan: CGFloat {
        typeSize.isAccessibilitySize ? max(headingHeight, Self.headingFadeSpan) : Self.headingFadeSpan
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                hero
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heroHeight = $0 }
                VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                    header
                    if bought {
                        ProductPurchasedArea(model: model, onBook: bookAction)
                            .transition(.sessionsCollapse)
                        // A guest's Sessions account, offered once they've paid.
                        if let offer = model.guestAccountOffer {
                            GuestAccountOfferCard(offer: offer)
                        }
                        aboutSection
                            .transition(.opacity)
                    } else {
                        ProductDetailPrice(model: model)
                        // What it is, then what it includes, as the web's
                        // sheet reads.
                        description
                        ProductIncludes(product: product, seller: model.seller)
                        ProductGallery(urls: product.openableGalleryURLs)
                    }
                }
                .padding(.horizontal, SessionsSpacing.lg)
                // Under the hero; without one, clear of the close button.
                .padding(.top, hasHero ? SessionsSpacing.lg : Self.barBottom)
                .padding(.bottom, SessionsSpacing.xl)
            }
            // Room for the heading to reach the header on a short product,
            // so the header always takes the name over, as a session's page
            // does — and no more: the sheet's height, plus the heading's
            // distance to the header's foot and the span it fades over.
            .frame(minHeight: viewportHeight + max(0, headingTop - Self.barBottom + fadeSpan), alignment: .top)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewportHeight = $0 }
        #if os(iOS)
        // The hero runs up to the sheet's edge, under its own buttons.
        .scrollEdgeEffectHidden(true, for: .top)
        #endif
        .sessionsAnimation(value: bought)
        .sessionsAnimation(value: model.guestAccountOffer?.isVisible)
        .overlay(alignment: .top) { topBar }
        .sessionsAnimation(.smooth(duration: 0.3), value: headingVisible)
        .safeAreaInset(edge: .bottom, spacing: 0) { actionBar }
        .sheet(isPresented: $showsMore) {
            ProductMoreSheet(model: model)
        }
    }

    private var hasHero: Bool { product.kind != .physical || photoURL != nil }

    /// The product, large, edge to edge across the sheet's top: its card on
    /// the accent's stage, or a good's photo at the session page's 4:3.
    @ViewBuilder private var hero: some View {
        if product.kind != .physical {
            ProductCardStage(edgeToEdge: true, topInset: Self.barBottom - SessionsSpacing.xl) {
                ProductOfferCard(product: product, seller: model.seller)
            }
            // A picture of what the heading under it names: VoiceOver
            // starts at the heading, as the web's stage is hidden from it.
            .accessibilityHidden(true)
        } else if let photoURL {
            SessionPhotoCover(url: photoURL, thumbHash: nil, stretches: !reduceMotion, drifts: !reduceMotion)
        }
    }

    /// Over the hero, the close button alone, in glass; once the heading
    /// has gone under it, the session card's floating header: close, and
    /// the product in the business's pill with its kind under it.
    @ViewBuilder private var topBar: some View {
        if headingVisible {
            HStack {
                #if canImport(UIKit)
                CardHeaderButton(SessionsCloseButton.label, systemImage: "xmark") { dismiss() }
                #endif
                Spacer(minLength: 0)
            }
            .padding(.horizontal, SessionsSpacing.lg)
            .padding(.top, SessionsSpacing.md)
            .transition(.opacity)
        } else {
            floatingHeader
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
        }
    }

    /// The pill leads with the product itself in small — its mini card, or
    /// a good's photo — as the web's and Android's sheets do; a good with no
    /// photo falls back to the business's mark.
    @ViewBuilder private var floatingHeader: some View {
        #if canImport(UIKit)
        let subtitle = ProductOverview.subheading(product, sellerName: model.seller.name)
        if product.kind != .physical {
            CardFloatingHeader(businessName: model.seller.name, title: product.name, subtitle: subtitle, onClose: { dismiss() }) {
                ProductMiniCard(
                    kind: product.kind.cardKind,
                    issuer: ProductCardIssuer(name: model.seller.name, iconURL: host.absolute(model.seller.iconURL)),
                    artURL: host.absolute(product.imageURL),
                    size: .row
                )
            }
        } else if let photoURL {
            CardFloatingHeader(businessName: model.seller.name, title: product.name, subtitle: subtitle, onClose: { dismiss() }) {
                AsyncImage(url: photoURL) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() } else { brand.placeholderFill }
                }
                .frame(width: 44, height: 44 / 1.586)
                .clipShape(RoundedRectangle(cornerRadius: brand.radii.sm, style: .continuous))
            }
        } else {
            CardFloatingHeader(
                businessName: model.seller.name,
                iconURL: host.absolute(model.seller.iconURL),
                title: product.name,
                subtitle: subtitle,
                onClose: { dismiss() }
            )
        }
        #endif
    }

    /// Its name, whose it is ("Pass for Harbour Yoga Downtown"), and once bought,
    /// the Purchased tag; sold out before then. Under the
    /// hero, it lifts off as it nears the floating header, which takes the
    /// name over once it is half gone.
    private var header: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
            Text(product.name)
                .font(SessionsTypography.heroTitle)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            // One line where it fits; the tag drops under a long name's
            // line at large text sizes rather than squeezing it.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: SessionsSpacing.sm) {
                    subheading
                    tag
                }
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    subheading
                    tag
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .coverWordsScrollFade(enabled: true, fadeOnly: reduceMotion, barBottom: Self.barBottom, span: fadeSpan)
        // Once the pill has the name, the faded heading isn't read again.
        .accessibilityHidden(!headingVisible)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.frame(in: .scrollView(axis: .vertical)).minY
        } action: { top in
            // Measured at rest: the runway is the unscrolled distance.
            if top > headingTop { headingTop = top }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headingHeight = $0 }
        .onGeometryChange(for: Bool.self) { [fadeSpan] proxy in
            coverWordsFadeProgress(proxy.frame(in: .scrollView(axis: .vertical)), barBottom: Self.barBottom, span: fadeSpan) < 0.5
        } action: { visible in
            headingVisible = visible
        }
    }

    private var subheading: some View {
        ProductSellerLine(text: ProductOverview.subheading(product, sellerName: model.seller.name), seller: model.seller)
    }

    @ViewBuilder private var tag: some View {
        if bought, let completed = model.completed {
            StatusBadge(Self.boughtTag(product, completed: completed), tone: .positive)
                .transition(.opacity)
        } else if product.soldOut {
            StatusBadge(L10n.string("products.soldOut"))
        }
        // An intro offer says so once, beside its price.
    }

    static func boughtTag(_ product: ProductOffer, completed: CompletedProductPurchase) -> String {
        if completed.wasGift { return L10n.string("tag.giftSent", table: .products) }
        return product.isRecurring
            ? L10n.string("tag.subscribed", table: .products)
            : L10n.string("tag.purchased", table: .products)
    }

    @ViewBuilder private var description: some View {
        // A product's description is Markdown, as the web renders it.
        if let text = product.description?.nilIfBlank {
            MarkdownBlocksView(markdown: text, scale: .document)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Bought, the details step back behind one row, as a booked class's do
    /// (`BookingAboutRow`), between hairlines above and below: "About this
    /// pass", the start of its description under it, and a chevron into the
    /// sheet holding the card, what it includes, the whole description and
    /// the photos. One VoiceOver stop.
    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            hairline
            BookingAboutRow(
                title: product.kind.aboutHeading,
                instructor: nil,
                line: Self.aboutLine(product, seller: model.seller, vocabulary: vocabulary),
                lineLimit: 2
            ) { showsMore = true }
            hairline
        }
    }

    /// The About row's secondary text, as a booked class's About row carries
    /// its facts — the web's `aboutSubtitle`: the description as one plain
    /// run, or, without one, the shop's own facts for it ("5 classes · Use
    /// within 3 months · $2.00/class", a membership's allowance and minimum
    /// term), else what it is ("Gift card", "Product"), so the row is never a bare
    /// heading. The facts are the price board's (``ShopWording/metaParts(_:)``);
    /// what each visit comes to is in checkout's money, as the web's is.
    static func aboutLine(_ product: ProductOffer, seller: ProductSeller, vocabulary: BusinessVocabulary) -> String? {
        if let text = product.description?.nilIfBlank { return plain(text) }
        let wording = ShopWording(vocabulary: vocabulary, currencyCode: seller.currencyCode, timeZone: seller.timeZone)
        var parts = wording.metaParts(ShopItem(product))
        if product.kind == .pass, let count = product.sessionCount, count > 1, product.effectivePrice > 0 {
            let each = Int((Double(product.effectivePrice) / Double(count)).rounded())
            parts.append(vocabulary.productPerSessionPrice(seller.money(each)))
        }
        return parts.isEmpty ? product.kind.aboutFallback : FactLine.join(parts)
    }

    private var hairline: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.1))
            .frame(height: 1 / 3)
            .accessibilityHidden(true)
    }

    /// Book with what was just bought — the bar's button, and the What's
    /// next step that names it: closes the sheet onto the schedule. Nil for
    /// a gift, or a product nothing is booked with.
    private var bookAction: (() -> Void)? {
        guard let onBook, product.kind == .pass || product.kind == .membership, model.completed?.wasGift != true else { return nil }
        return {
            dismiss()
            onBook()
        }
    }

    /// Markdown as one plain run, for the About row's two-line preview.
    /// Inline-only parsing leaves a list's markers as text, so they go first
    /// ("- Mats" reads "Mats"), as Android's `plainMarkdown` does.
    static func plain(_ markdown: String) -> String {
        let unlisted = markdown.replacing(#/^[ \t]*[-*+][ \t]+/#.anchorsMatchLineEndings(), with: "")
        let attributed = (try? AttributedString(markdown: unlisted, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(unlisted)
        return String(attributed.characters)
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "#", with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    private var actionBar: some View {
        SessionsActionBar {
            if bought {
                if let bookAction {
                    Button(ProductPurchasedArea.bookLabel(vocabulary), action: bookAction)
                    .buttonStyle(.sessions(.primary))
                } else {
                    Button(L10n.string("common.done")) { dismiss() }
                        .buttonStyle(.sessions(.primary))
                }
            } else if product.soldOut {
                Button(L10n.string("products.soldOut")) {}
                    .buttonStyle(.sessions(.primary))
                    .disabled(true)
            } else if product.isFirstTimeOnly {
                // Why there's no Buy: intro offers are first-purchase-only.
                Text(ShopWording.firstTimeOnlyReason(businessName: model.seller.name))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                // Just the verb: the price is set large above, and Pay says
                // the amount at checkout.
                Button(product.isRecurring && !model.isGiftedMembership
                    ? L10n.string("products.subscribe")
                    : L10n.string("products.overview.buy"), action: onBuy)
                    .buttonStyle(.sessions(.primary))
            }
        }
        .sessionsAnimation(value: bought)
    }
}

/// The price, large, under the product: the effective price with its
/// cadence and, when checkout adds tax, "+ tax" — "$149.00/month + tax" on
/// one line, the unit a step under the amount and the tax note a step under
/// the unit, muted (the list price struck before it when an offer lowered
/// it). Then quietly what it means — "$39.50/class", "Minimum 4 months",
/// the intro-offer tag.
struct ProductDetailPrice: View {
    let model: ProductPurchaseModel
    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary

    var body: some View {
        let product = model.product
        let facts = ProductSheetFacts(product, seller: model.seller, vocabulary: vocabulary)
        let tax = model.seller.taxNote(for: product)
        let cadence = product.isRecurring ? product.billingCycle.map { "/" + ProductFormat.period($0) } : nil
        let notes = facts.priceNotes.filter { $0 != tax }
            + (product.minimumTerm.map { [L10n.string("shop.minimumTerm \($0)", table: .commerce)] } ?? [])
        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
                if product.isOnSale {
                    Text(model.seller.listPrice(product.price))
                        .font(SessionsTypography.sectionTitle)
                        .strikethrough()
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                Self.priceLine(
                    amount: model.seller.listPriceOrFree(product.effectivePrice),
                    cadence: cadence,
                    tax: tax
                )
                .monospacedDigit()
                // One line, always: a long amount shrinks rather than leave
                // "+ tax" on a line of its own.
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            }
            if product.introOffer || !notes.isEmpty {
                // The tag beside the notes where they fit; above them at
                // large text sizes, so the notes keep the line's width.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: SessionsSpacing.sm) { introTag; priceNotes(notes) }
                    VStack(alignment: .leading, spacing: SessionsSpacing.xs) { introTag; priceNotes(notes) }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var introTag: some View {
        if model.product.introOffer {
            StatusBadge(L10n.string("products.introOffer"), tone: .positive)
        }
    }

    @ViewBuilder private func priceNotes(_ notes: [String]) -> some View {
        if !notes.isEmpty {
            FactsLineView(notes)
                .font(SessionsTypography.rowSubtitle)
                .foregroundStyle(Color.sessionsSubduedText)
        }
    }

    /// "$149.00" large, "/month" at the section title's size, then "+ tax"
    /// at the subtitle's, held to the unit by a no-break space.
    static func priceLine(amount: String, cadence: String?, tax: String?) -> Text {
        let price = Text(amount).font(SessionsTypography.numberLarge)
        let unit = Text(cadence ?? "")
            .font(SessionsTypography.sectionTitle)
            .foregroundStyle(Color.sessionsSubduedText)
        guard let tax else { return Text("\(price)\(unit)") }
        let note = Text("\u{00A0}" + FactLine.whole(tax))
            .font(SessionsTypography.rowSubtitle)
            .foregroundStyle(Color.sessionsSubduedText)
        return Text("\(price)\(unit)\(note)")
    }
}

/// What the product includes beyond what its card and name already say, in
/// the session sheet's icon rows: the allowance when the name doesn't carry
/// it, guests, the activities it covers, challenges, member prices, a fixed
/// end, when the sale closes. A pass's count and expiry are on its stub.
struct ProductIncludes: View {
    let product: ProductOffer
    let seller: ProductSeller
    @Environment(\.businessVocabulary) private var vocabulary

    var body: some View {
        let facts = Self.facts(product, seller: seller, vocabulary: vocabulary)
        if !facts.isEmpty {
            SessionFactList(facts: facts)
        }
    }

    static func facts(_ product: ProductOffer, seller: ProductSeller, vocabulary: BusinessVocabulary, now: Date = .now) -> [SessionFact] {
        let card = ProductSheetFacts(product, seller: seller, vocabulary: vocabulary, now: now)
        var facts: [SessionFact] = []
        if product.kind == .membership, !card.nameCarriesCount,
           let sessions = ProductOverview.sessionsValue(product, vocabulary: vocabulary) {
            facts.append(SessionFact(id: "sessions", systemImage: "ticket", title: Text(sessions)))
        }
        if product.kind == .pass, let count = product.sessionCount, count > 1 {
            facts.append(SessionFact(
                id: "guests", systemImage: "person.2",
                title: Text(L10n.string("products.terms.guestsValue")),
                subtitle: L10n.string("products.terms.guests")
            ))
        }
        if let activities = product.coveredActivities, !activities.isEmpty {
            facts.append(SessionFact(
                id: "activities", systemImage: "square.grid.2x2",
                title: Text(activities.formatted(.list(type: .and))),
                subtitle: L10n.string("products.terms.goodFor")
            ))
        }
        for challenge in product.challenges {
            facts.append(SessionFact(
                id: "challenge:\(challenge.name)", systemImage: "trophy",
                title: Text(challenge.name),
                subtitle: L10n.string("products.terms.challengeDetail \(challenge.sessionCount) \(ProductTerms.date(challenge.endsAt, timeZone: seller.timeZone, now: now))")
            ))
        }
        if product.kind == .membership, let at = product.expiresAt {
            facts.append(SessionFact(
                id: "expiry", systemImage: "calendar",
                title: Text(ProductTerms.date(at, timeZone: seller.timeZone, now: now)),
                subtitle: L10n.string("products.terms.expiry")
            ))
        }
        if let endsAt = product.saleEndsAt, endsAt > now {
            facts.append(SessionFact(
                id: "saleEnds", systemImage: "calendar",
                title: Text(ProductTerms.date(endsAt, timeZone: seller.timeZone, now: now)),
                subtitle: L10n.string("products.terms.saleEnds")
            ))
        }
        let fixed = product.memberPrices.filter { $0.mode == .fixed }.sorted { $0.amount > $1.amount }
        for price in fixed + product.memberPrices.filter({ $0.mode != .fixed }) {
            let value: String = switch price.mode {
            case .fixed: seller.listPrice(price.amount)
            case .amountOff: String(format: L10n.string("products.terms.amountOff %@"), seller.listPrice(price.amount))
            case .percentOff: String(format: L10n.string("products.terms.percentOff %lld"), price.amount)
            }
            // A member price needs its name: the icon can't tell two apart.
            facts.append(SessionFact(id: "memberPrice:\(price.name)", systemImage: "tag", title: Text(FactLine.join([price.name, value], keepingPartsWhole: false))))
        }
        return facts
    }
}

extension ProductOffer {
    /// The photos to open: a good's all of them, its lead photo (featured,
    /// else first) leading; a card product's those beyond its card, whose
    /// face is already the featured image.
    var openableGalleryURLs: [URL] {
        guard kind == .physical, let lead = imageURL ?? galleryURLs.first else { return galleryURLs }
        return [lead] + galleryURLs.filter { $0 != lead }
    }
}

/// The product's photos after the description: a card product's beyond its
/// card, every one of a good's, its lead photo first (the hero above is
/// only the picture, not something to open). Each opens full screen, where
/// it can be pinched and paged, as the web's gallery opens.
struct ProductGallery: View {
    let urls: [URL]
    @Environment(\.brandTheme) private var brand
    @Environment(VerticalsHost.self) private var host
    @State private var opened: OpenedPhoto?

    var body: some View {
        if !urls.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: SessionsSpacing.sm) {
                    ForEach(Array(urls.enumerated()), id: \.offset) { index, url in
                        Button {
                            opened = OpenedPhoto(index: index)
                        } label: {
                            AsyncImage(url: host.absolute(url)) { phase in
                                if let image = phase.image {
                                    image.resizable().scaledToFill()
                                } else {
                                    brand.placeholderFill
                                }
                            }
                            .frame(width: 240, height: 180)
                            .clipShape(RoundedRectangle(cornerRadius: brand.radii.md, style: .continuous))
                            .contentShape(RoundedRectangle(cornerRadius: brand.radii.md, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L10n.string("gallery.photo \(index + 1) \(urls.count)", table: .products))
                        .accessibilityHint(L10n.string("gallery.openHint", table: .products))
                        .accessibilityAddTraits(.isImage)
                    }
                }
            }
            .scrollClipDisabled()
            #if os(iOS)
            .fullScreenCover(item: $opened) { photo in
                ProductPhotoViewer(urls: urls.map { host.absolute($0) ?? $0 }, startIndex: photo.index)
            }
            #else
            .sheet(item: $opened) { photo in
                ProductPhotoViewer(urls: urls.map { host.absolute($0) ?? $0 }, startIndex: photo.index)
            }
            #endif
        }
    }

    struct OpenedPhoto: Identifiable {
        let index: Int
        var id: Int { index }
    }
}

/// A product's photos full screen, on black: paged side to side, pinched or
/// double-tapped to zoom, closed by the × at the top leading edge.
struct ProductPhotoViewer: View {
    let urls: [URL]
    @Environment(\.dismiss) private var dismiss
    @State private var index: Int
    @AccessibilityFocusState private var closeFocused: Bool

    init(urls: [URL], startIndex: Int) {
        self.urls = urls
        _index = State(initialValue: startIndex)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(Array(urls.enumerated()), id: \.offset) { offset, url in
                    ZoomablePhoto(url: url)
                        .accessibilityLabel(L10n.string("gallery.photo \(offset + 1) \(urls.count)", table: .products))
                        .tag(offset)
                }
            }
            #if os(iOS)
            .tabViewStyle(.page(indexDisplayMode: urls.count > 1 ? .automatic : .never))
            #endif
        }
        .overlay(alignment: .topLeading) {
            SessionsCloseButton { dismiss() }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .environment(\.colorScheme, .dark)
                .padding(SessionsSpacing.lg)
                .accessibilityFocused($closeFocused)
        }
        .onAppear { closeFocused = true }
    }
}

/// One photo, fitted to the screen; pinch to zoom (1× to 4×), drag around
/// while zoomed, double-tap to zoom in or back out.
private struct ZoomablePhoto: View {
    let url: URL
    @State private var scale: CGFloat = 1
    @State private var settledScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var settledOffset: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit()
            } else {
                ProgressView().tint(.white)
            }
        }
        .scaleEffect(scale)
        .offset(offset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .gesture(
            MagnifyGesture()
                .onChanged { scale = min(max(settledScale * $0.magnification, 1), 4) }
                .onEnded { _ in
                    settledScale = scale
                    if scale == 1 { reset() }
                }
        )
        .simultaneousGesture(
            DragGesture()
                .onChanged { value in
                    guard settledScale > 1 else { return }
                    offset = CGSize(
                        width: settledOffset.width + value.translation.width,
                        height: settledOffset.height + value.translation.height
                    )
                }
                .onEnded { _ in settledOffset = offset },
            including: settledScale > 1 ? .all : .subviews
        )
        .onTapGesture(count: 2) {
            withAnimation(SessionsMotion.animation(.smooth(duration: 0.3), reduceMotion: reduceMotion)) {
                if settledScale > 1 {
                    reset()
                } else {
                    scale = 2.5
                    settledScale = 2.5
                }
            }
        }
        .accessibilityAddTraits(.isImage)
        .accessibilityZoomAction { action in
            switch action.direction {
            case .zoomIn: scale = min(scale + 1, 4)
            case .zoomOut: scale = max(scale - 1, 1)
            }
            settledScale = scale
            if scale == 1 { reset() }
        }
    }

    private func reset() {
        scale = 1
        settledScale = 1
        offset = .zero
        settledOffset = .zero
    }
}

/// See more, bought: the card again, the whole description, what it
/// includes and its photos.
struct ProductMoreSheet: View {
    let model: ProductPurchaseModel
    @Environment(\.brandTheme) private var brand

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                    VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                        Text(model.product.name).font(SessionsTypography.heroTitle)
                        ProductSellerLine(text: ProductOverview.subheading(model.product, sellerName: model.seller.name), seller: model.seller)
                    }
                    if model.product.kind != .physical {
                        ProductCardStage { ProductOfferCard(product: model.product, seller: model.seller) }
                    }
                    if let text = model.product.description?.nilIfBlank {
                        MarkdownBlocksView(markdown: text, scale: .document)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ProductIncludes(product: model.product, seller: model.seller)
                    ProductGallery(urls: model.product.openableGalleryURLs)
                }
                .padding(SessionsSpacing.lg)
            }
            .brandedSheetSurface(brand)
            .navigationTitle(model.product.name)
            #if os(iOS)
            .toolbar(removing: .title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(brand.surfaceSecondaryBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            #endif
            .toolbar { SessionsCloseToolbarItem() }
        }
        .tint(brand.accentTextColor)
    }
}

/// The purchase, where the buyer came from — as a booked session shows its
/// booking: the check ("Purchase confirmed"), then what paid and the
/// confirmation code on the booked step's payment chip (``BookedPaymentChip``),
/// then "What's next" on the same rail: the confirmation sent, and the one
/// thing to do — "Book a class with your pass" — as a row that taps through
/// to the schedule, the bar's own action, behind a trailing chevron.
struct ProductPurchasedArea: View {
    let model: ProductPurchaseModel
    /// The sheet's primary action, which the Book step also runs.
    let onBook: (() -> Void)?
    @Environment(\.businessVocabulary) private var vocabulary
    @Environment(\.brandTheme) private var brand
    @State private var landed = false

    private var books: Bool {
        (model.product.kind == .pass || model.product.kind == .membership) && model.completed?.wasGift != true
    }

    var body: some View {
        let completed = model.completed
        VStack(alignment: .leading, spacing: 0) {
            BookingTimelineStep(systemImage: "checkmark", emphasized: true, continues: true) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string("purchased.title", table: .products))
                        .font(SessionsTypography.sectionTitle)
                        .accessibilityAddTraits(.isHeader)
                    if let completed {
                        let lines = paymentLines(completed)
                        if !lines.isEmpty || completed.confirmationCode != nil {
                            BookedPaymentChip(lines: lines, code: completed.confirmationCode, receiptLink: nil)
                                .padding(.top, SessionsSpacing.md)
                                .transition(.opacity)
                        }
                    }
                }
                .sessionsAnimation(value: completed?.confirmationCode)
            }
            .lead()
            .bookingAssemblyStep(1)
            BookingTimelineStep(systemImage: "envelope", continues: books) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string(completed?.wasGift == true ? "purchased.giftSent" : "purchased.confirmationSent", table: .products))
                        .font(SessionsTypography.rowTitleStrong)
                    Text(L10n.string(completed?.wasGift == true ? "purchased.giftSentDetail" : "purchased.confirmationSentDetail", table: .products))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
            .bookingAssemblyStep(2)
            if books {
                BookingTimelineStep(systemImage: "calendar", continues: false, ringed: true) {
                    Text(Self.bookWithLabel(vocabulary, membership: model.product.isRecurring))
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(brand.surfacePrimaryText)
                }
                .opens(onBook)
                .bookingAssemblyStep(3)
            }
        }
        // Drawn only once the purchase has landed in front of the buyer: it
        // arrives step by step, with the tap the booked page gives.
        .environment(\.bookingAssemblyPlays, true)
        .sensoryFeedback(.success, trigger: landed)
        .onAppear { landed = true }
    }

    /// What paid, as the payment chip's one line — the web's
    /// `purchasedPaymentLines`: the card that paid — its tile, "•••• 4242"
    /// and what it was charged (gift-card credit came off first) — or, where
    /// this client doesn't know the card or no card was charged (a gift card
    /// covered it), one "Paid" line with the order's total; nothing for a
    /// free purchase, where the chip carries the code alone.
    private func paymentLines(_ completed: CompletedProductPurchase) -> [BookedPaymentChipLine] {
        guard completed.total > 0 else { return [] }
        if completed.amount > 0, let brand = completed.cardBrand, let last4 = completed.cardLast4 {
            return [.card(brand: brand, last4: last4, wallet: nil, amount: model.seller.money(completed.amount))]
        }
        return [BookedPaymentChipLine(id: "paid", method: nil, label: L10n.string("booking.payment.paidLabel"), amount: model.seller.money(completed.total))]
    }

    /// "Book a class", in the business's own word ("Get tickets" for shows).
    static func bookLabel(_ vocabulary: BusinessVocabulary) -> String {
        L10n.string(forKey: "book.\(vocabulary.session.rawValue)", table: .products)
    }

    /// "Book a class with your pass" / "… with your membership".
    static func bookWithLabel(_ vocabulary: BusinessVocabulary, membership: Bool) -> String {
        L10n.string(forKey: "bookWith\(membership ? "Membership" : "Pass").\(vocabulary.session.rawValue)", table: .products)
    }
}

// MARK: - Checkout

struct ProductCheckoutPage: View {
    @Bindable var model: ProductPurchaseModel
    /// Pay, for a viewer who has to sign in first.
    let requestSignIn: () -> Void
    /// Back to the product's sheet beneath, from the summary card.
    var onBack: (() -> Void)? = nil
    @Environment(\.brandTheme) private var brand
    @Environment(VerticalsHost.self) private var host
    @State private var showsSummary = false

    private var product: ProductOffer { model.product }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                ProductCheckoutSummaryCard(product: product, seller: model.seller, onBack: onBack)
                if model.showsGiftChoice {
                    giftChoice
                }
                checkoutFields
                if let error = model.error {
                    SessionsInlineError(error)
                }
            }
            .padding(SessionsSpacing.lg)
            .sessionsAnimation(value: model.isGift)
            .sessionsAnimation(value: model.error)
        }
        .scrollDismissesKeyboard(.interactively)
        // The session checkout's bar: the total on one line over a
        // full-width Pay, the total raising the itemized order as a tray
        // out of the bar.
        .sessionsSummaryTray(
            isPresented: $showsSummary,
            // The purchase being made, never behind Stripe's own sheet.
            isBusy: model.phase == .submitting && !host.isPresentingPayment,
            trayLabel: L10n.string("checkout.orderSummary", table: .products)
        ) {
            ProductOrderSummary(model: model)
        } bar: {
            // No hairline while the order summary stands on the bar: the two
            // are one surface.
            SessionsActionBar(showsHairline: !showsSummary && model.phase != .submitting) {
                SessionsSummaryToggle(
                    L10n.string("booking.total"),
                    // What renews after a reduced first charge, never hidden;
                    // otherwise why Subscribe is off, over it, when the buyer
                    // can fix it.
                    detail: recurringLine ?? model.submitBlockedReason,
                    value: totalText,
                    isPresented: $showsSummary,
                    accessibilityHint: L10n.string("checkout.showSummary", table: .products),
                    spokenLabel: spokenTotal,
                    // Until it is priced with its tax, a placeholder of its size.
                    isValuePending: model.isPricingTax
                )
            } action: {
                payButton
            }
        }
        // A refusal is said in the page under the order summary: put it
        // away so the buyer reads it.
        .onChange(of: model.error) { _, error in
            if error != nil { showsSummary = false }
        }
        .navigationTitle(L10n.string("checkout.title", table: .products))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        // Solid, as the session checkout's: a long contract scrolls under
        // the bar and its close button, never showing through around them.
        .toolbarBackground(brand.surfaceSecondaryBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        #endif
        .toolbar { SessionsCloseToolbarItem(isEnabled: model.phase != .submitting) }
    }

    /// For me / As a gift: the inline mode chip the session checkout uses
    /// for You / Guest.
    private var giftChoice: some View {
        Menu {
            Picker(selection: $model.isGift) {
                if model.giftChoiceFirst {
                    Text(L10n.string("products.gift.asGift")).tag(true)
                    Text(L10n.string("products.gift.forMe")).tag(false)
                } else {
                    Text(L10n.string("products.gift.forMe")).tag(false)
                    Text(L10n.string("products.gift.asGift")).tag(true)
                }
            } label: {
                EmptyView()
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: SessionsSpacing.xs) {
                Text(L10n.string(model.isGift ? "products.gift.asGift" : "products.gift.forMe"))
                    .font(SessionsTypography.caption.weight(.bold))
                    .textCase(.uppercase)
                    .kerning(0.6)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
            }
            .foregroundStyle(brand.surfacePrimaryText)
            .padding(.horizontal, SessionsSpacing.sm)
            .padding(.vertical, SessionsSpacing.xs)
            .background(brand.surfaceTertiaryBackground, in: Capsule())
            .overlay(Capsule().strokeBorder(brand.surfacePrimaryBorder, lineWidth: 1))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(L10n.string("checkout.giftMode", table: .products))
        .accessibilityValue(L10n.string(model.isGift ? "products.gift.asGift" : "products.gift.forMe"))
    }

    /// The gift's recipient, purchase-page blocks, codes, payment, the
    /// renewal consent and a guest's details.
    @ViewBuilder
    private var checkoutFields: some View {
        if model.isGift {
            giftFields.transition(.sessionsCollapse)
        }
        if model.showsLeaderboardAlias {
            SessionsFormSection(
                L10n.string("products.leaderboard.heading"),
                footer: model.aliasChallengeName.map {
                    L10n.format("products.leaderboard.helpNamed", $0)
                } ?? L10n.string("products.leaderboard.help")
            ) {
                SessionsFieldGroup([
                    SessionsField(id: "leaderboard.alias", label: L10n.string("products.leaderboard.label"), kind: .name, text: $model.leaderboardAlias),
                ])
            }
            .transition(.sessionsCollapse)
        }
        if !model.blocks.isEmpty {
            PurchaseBlocksView(responses: model.blocks, businessName: model.seller.name)
        }
        if model.isGiftedMembership {
            Text(L10n.string("products.gift.membershipNote"))
                .font(SessionsTypography.caption)
                .foregroundStyle(Color.sessionsSubduedText)
        }
        if let held = model.heldGiftCard {
            // A gift card the buyer holds here leads the ways to pay, as on a
            // session's checkout. Short of the total, it pays what it can and
            // the card form for the rest sits under it.
            PaymentOptionList(
                rows: [
                    PaymentOptionRow(
                        value: ProductPurchaseModel.Funding.heldGiftCard,
                        method: .giftCard(businessName: model.seller.name, iconURL: model.seller.iconURL),
                        primary: L10n.string("checkout.giftCard"),
                        secondary: model.heldGiftCardDetail
                    ),
                    PaymentOptionRow(
                        value: ProductPurchaseModel.Funding.card,
                        method: .card(brand: model.isTestMode ? model.testCard.brand : nil),
                        primary: L10n.string("payment.card"),
                        tagsTestMode: model.isTestMode
                    ),
                ],
                selection: Binding(
                    get: { model.funding },
                    set: { funding in Task { await model.chooseFunding(funding) } }
                )
            ) { funding in
                VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                    if funding == .card || model.paysByCard {
                        CardPaymentDetails(testMode: model.isTestMode, testCard: $model.testCard)
                    }
                    if showsCodes { ProductCodesView(model: model) }
                }
            }
            .id(held.id)
            .disabled(model.phase == .submitting)
            .transition(.sessionsCollapse)
        } else if model.paysByCard {
            CheckoutPaymentSection(
                testMode: model.isTestMode,
                testCard: $model.testCard,
                tagsCardRow: true,
                cardExtra: showsCodes ? AnyView(ProductCodesView(model: model)) : nil
            )
            .disabled(model.phase == .submitting)
            .transition(.sessionsCollapse)
        }
        // The codes sit in the card's row, as they take money off what the
        // card pays. A code that covers the whole price takes the card away
        // with it, so then an applied one stays in its place, removable.
        if showsCodes, !model.showsPayment, model.appliedDiscountCode != nil || model.appliedGiftCardCode != nil {
            ProductCodesView(model: model)
                .transition(.sessionsCollapse)
        }
        if model.showsRecurringToggle {
            Toggle(isOn: $model.recurringConsent) {
                Text(PurchaseBlock.billingConsentDefault(minimumTerm: product.minimumTerm))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
            .tint(brand.accentTextColor)
        }
        if model.checksOutAsGuest, let guest = model.guest {
            GuestBuyerForm(guest: guest)
        }
    }

    /// The discount and gift-card codes are offered on this product.
    private var showsCodes: Bool { model.showsCodes && model.gate != .signIn }

    private var giftFields: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            SessionsFormSection(L10n.string("products.gift.heading")) {
                SessionsFieldGroup([
                    SessionsField(id: "gift.name", label: L10n.string("products.gift.recipientName"), kind: .name, text: $model.recipientName),
                    SessionsField(id: "gift.email", label: L10n.string("products.gift.recipientEmail"), kind: .email, text: $model.recipientEmail),
                    SessionsField(id: "gift.message", label: L10n.string("products.gift.message"), text: $model.giftMessage),
                ])
            }
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                Picker(L10n.string("gift.sendAt", table: .commerce), selection: $model.giftSendTiming) {
                    Text(L10n.string("gift.sendNow", table: .commerce)).tag(GiftSendTiming.now)
                    Text(L10n.string("gift.schedule", table: .commerce)).tag(GiftSendTiming.scheduled)
                }
                .pickerStyle(.segmented)
                if model.giftSendTiming == .scheduled {
                    VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                        Text(L10n.string("gift.sendAt", table: .commerce))
                            .font(SessionsTypography.rowTitle)
                        DatePicker(
                            L10n.string("gift.sendAt", table: .commerce),
                            selection: $model.giftSendAt,
                            in: model.giftSendRange,
                            displayedComponents: [.date, .hourAndMinute]
                        )
                        .labelsHidden()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(SessionsSpacing.md)
                        .sessionsCardSurface(padding: 0, cornerRadius: \.field)
                        Text(L10n.string("gift.timeZone \(Self.zoneName)", table: .commerce))
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                    .transition(.sessionsCollapse)
                }
            }
            .sessionsAnimation(value: model.giftSendTiming)
        }
    }

    /// "Eastern Time" — the device zone's generic name, or its identifier.
    static var zoneName: String {
        let zone = TimeZone.current
        return zone.localizedName(for: .generic, locale: .current) ?? zone.identifier
    }

    // MARK: Pay

    private var payButton: some View {
        Button {
            if model.gate == .signIn {
                showsSummary = false
                requestSignIn()
            } else {
                // The order summary stays up while it is paid for, the
                // progress line running along its top.
                Task { await model.submit() }
            }
        } label: {
            // The amount is on the bar's total line above.
            Text(payVerb)
                .lineLimit(1)
                .contentTransition(.opacity)
        }
        .buttonStyle(.sessions(.primary, isLoading: model.phase == .submitting))
        .disabled(!model.canSubmit)
        // A dimmed Subscribe says why, to VoiceOver as on the bar.
        .accessibilityHint(model.submitBlockedReason.map { Text($0) } ?? Text(""))
        .sessionsAnimation(value: model.preview)
        .sessionsAnimation(value: model.submitBlockedReason)
    }

    /// Subscribe for a membership the buyer takes themselves (the web's
    /// checkout says it, and the product page's button before it); Pay for
    /// anything else, and for a membership bought as a gift, which is paid
    /// once.
    private var payVerb: String {
        if model.preview != nil, model.amountDue == 0 { return L10n.string("checkout.confirm") }
        if product.isRecurring && !model.isGiftedMembership { return L10n.string("products.subscribe") }
        return L10n.string("checkout.pay", table: .products)
    }

    /// "+ tax" after the list price until the server has priced the basket;
    /// its amount due already holds the tax.
    private var payTaxNote: String? {
        guard model.preview == nil, payAmount != nil else { return nil }
        return model.seller.taxNote(for: product)
    }

    /// The server's amount due once it has priced the basket, with its
    /// cents; the list price before that, as the product says it ("$45").
    /// Nil when nothing is due.
    private var payAmount: String? {
        let due = model.preview == nil ? product.effectivePrice : model.amountDue
        guard due > 0 else { return nil }
        let money = model.preview == nil ? model.seller.listPrice(due) : model.seller.money(due)
        return ProductFormat.checkoutAmountCarriesPeriod(product, isGift: model.isGiftedMembership, preview: model.preview)
            ? ProductFormat.priceWithCadence(money, product)
            : money
    }

    /// "Then $50/month" under Total once a gift card or discount took
    /// today's charge below what renews; nil while the total itself says
    /// "$168.37/month".
    private var recurringLine: String? {
        ProductFormat.checkoutRecurringLine(
            product,
            isGift: model.isGiftedMembership,
            preview: model.preview,
            renewalPrice: model.seller.listPrice(product.effectivePrice),
            taxNote: model.seller.taxNote(for: product)
        )
    }

    /// The bar as VoiceOver says it: the amount once, "per month" spoken,
    /// and today's charge before what renews: "Total, $30.00, Then $50
    /// per month".
    private var spokenTotal: String {
        let carries = ProductFormat.checkoutAmountCarriesPeriod(product, isGift: model.isGiftedMembership, preview: model.preview)
        let amount: String? = {
            // Nothing to say until it is priced: the placeholder is silent.
            if model.isPricingTax { return nil }
            let due = model.preview == nil ? product.effectivePrice : model.amountDue
            guard due > 0 else { return model.seller.moneyOrFree(0) }
            let money = model.preview == nil ? model.seller.listPrice(due) : model.seller.money(due)
            let said = carries ? ProductFormat.spokenWithCadence(money, product) : money
            return payTaxNote.map { "\(said) \($0)" } ?? said
        }()
        let renewal = recurringLine == nil ? nil : String(
            format: L10n.string("checkout.renewsThen %@", table: .products),
            [ProductFormat.spokenWithCadence(model.seller.listPrice(product.effectivePrice), product), model.seller.taxNote(for: product)]
                .compactMap { $0 }.joined(separator: " ")
        )
        // Then why Subscribe is off, while it is.
        return [L10n.string("booking.total"), amount, renewal, model.submitBlockedReason].compactMap { $0 }.joined(separator: ", ")
    }

    /// The bar's total: "$149.00/month", "$45 + tax" before the basket is
    /// priced, "Free" when nothing is due.
    private var totalText: String {
        // Still being priced: a stand-in as wide as the taxed figure will be
        // (a total with tax has cents), only ever drawn redacted.
        if model.isPricingTax {
            let standIn = model.seller.money(product.effectivePrice)
            return ProductFormat.checkoutAmountCarriesPeriod(product, isGift: model.isGiftedMembership, preview: nil)
                ? ProductFormat.priceWithCadence(standIn, product)
                : standIn
        }
        guard let amount = payAmount else { return model.seller.moneyOrFree(0) }
        return payTaxNote.map { "\(amount) \($0)" } ?? amount
    }
}

/// The checkout's head: the product as its small card, its name, and
/// "Pass · Harbour Yoga Downtown".
struct ProductCheckoutSummaryCard: View {
    let product: ProductOffer
    let seller: ProductSeller
    /// The card as the way back to the product's sheet beneath: a trailing
    /// chevron, and a tap closes the checkout onto it, as a class's booking
    /// step goes back to its session. Nil draws only the card.
    var onBack: (() -> Void)? = nil
    @Environment(\.brandTheme) private var brand
    @Environment(VerticalsHost.self) private var host
    @Environment(\.dynamicTypeSize) private var typeSize

    @ViewBuilder private var content: some View {
        // The card beside its name; at accessibility text sizes, above it,
        // so the name keeps the card's whole width.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: SessionsSpacing.sm))
            : AnyLayout(HStackLayout(spacing: SessionsSpacing.md))
        layout {
            if product.kind == .physical {
                AsyncImage(url: host.absolute(product.imageURL)) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() } else { brand.placeholderFill }
                }
                .frame(width: 64, height: 64 / 1.586)
                .clipShape(RoundedRectangle(cornerRadius: brand.radii.sm, style: .continuous))
            } else {
                ProductMiniCard(
                    kind: product.kind.cardKind,
                    issuer: ProductCardIssuer(name: seller.name, iconURL: host.absolute(seller.iconURL)),
                    artURL: host.absolute(product.imageURL),
                    size: .large
                )
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(product.name)
                    .font(SessionsTypography.rowTitleStrong)
                ProductSellerLine(
                    text: FactLine.join([product.kind.cardLabel, seller.name], keepingPartsWhole: false),
                    seller: seller,
                    font: SessionsTypography.caption
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        if let onBack {
            Button(action: onBack) {
                HStack(spacing: SessionsSpacing.md) {
                    content
                    Image(systemName: "chevron.right")
                        .font(SessionsTypography.caption.weight(.semibold))
                        .foregroundStyle(brand.surfacePrimaryTextSubdued)
                        .accessibilityHidden(true)
                }
                .sessionsCardSurface(padding: SessionsSpacing.md, cornerRadius: \.md)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(L10n.string("session.summaryBack"))
        } else {
            content
                .sessionsCardSurface(padding: SessionsSpacing.md, cornerRadius: \.md)
                .accessibilityElement(children: .combine)
        }
    }
}

/// The order itemized: the product's line with its small card, then what
/// the server priced the basket at.
struct ProductOrderSummary: View {
    let model: ProductPurchaseModel
    @Environment(VerticalsHost.self) private var host
    @Environment(\.businessVocabulary) private var vocabulary

    var body: some View {
        let product = model.product
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            HStack(spacing: SessionsSpacing.md) {
                ProductMiniCard(
                    kind: product.kind.cardKind,
                    issuer: ProductCardIssuer(name: model.seller.name, iconURL: host.absolute(model.seller.iconURL)),
                    artURL: host.absolute(product.imageURL)
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(product.name).font(SessionsTypography.rowTitleStrong)
                    if let detail = ProductFormat.detail(product, vocabulary: vocabulary) {
                        Text(detail)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                }
                Spacer(minLength: 0)
                Text(model.seller.moneyOrFree(model.preview?.subtotal ?? product.effectivePrice))
                    .font(SessionsTypography.rowTitleStrong)
                    .monospacedDigit()
            }
            // What adjusts the price, under a rule, only when something
            // does. The amount due is the bar's, right under the tray: never
            // said twice.
            if let preview = model.preview, preview.discount > 0 || preview.tax > 0 || preview.giftCard > 0 {
                Divider()
                VStack(spacing: SessionsSpacing.xs) {
                        row(L10n.string("checkout.subtotal"), preview.subtotal)
                        if preview.discount > 0 { row(L10n.string("checkout.discount"), -preview.discount) }
                        ForEach(checkoutTaxRows(lines: preview.taxLines, taxCents: preview.tax, fallbackLabel: L10n.string("checkout.tax"))) { line in
                            row(line.label, line.cents)
                        }
                        if preview.giftCard > 0 { row(L10n.string("checkout.giftCard"), -min(preview.giftCard, preview.total)) }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func row(_ label: String, _ amount: Int) -> some View {
        SessionsSummaryRow(
            label,
            value: amount < 0 ? "−\(model.seller.money(-amount))" : model.seller.moneyOrFree(amount),
            emphasis: .adjustment
        )
    }
}

/// Label/value term rows in one card, the label column fixed so values align.
/// The value is what the buyer reads, so it takes the row's body type and
/// the label steps back; each row is one VoiceOver element ("Price,
/// $149.00/month, was $169.00").
struct ProductTermsCard: View {
    let rows: [ProductTerms.Row]
    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                if index > 0 { Divider() }
                HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.md) {
                    Text(row.label)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .frame(maxWidth: 120, alignment: .leading)
                    VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                        HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
                            if let struck = row.struckValue {
                                Text(struck)
                                    .font(SessionsTypography.rowSubtitle)
                                    .strikethrough()
                                    .foregroundStyle(Color.sessionsSubduedText)
                            }
                            // "+ tax" rides the value's line, muted and at the
                            // struck price's size, held to "/month" by a
                            // no-break space so it never wraps alone.
                            if let note = row.note {
                                Text("\(Text(row.value).font(SessionsTypography.rowTitle).foregroundStyle(brand.surfacePrimaryText))\(Text("\u{00A0}" + FactLine.whole(note)).font(SessionsTypography.rowSubtitle).foregroundStyle(Color.sessionsSubduedText))")
                            } else {
                                Text(row.value)
                                    .font(SessionsTypography.rowTitle)
                                    .foregroundStyle(brand.surfacePrimaryText)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        if let detail = row.detail {
                            Text(detail)
                                .font(SessionsTypography.caption)
                                .foregroundStyle(Color.sessionsSubduedText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, SessionsSpacing.sm)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Self.spokenLabel(row))
            }
        }
        .padding(.horizontal, SessionsSpacing.md)
        .background(
            RoundedRectangle(cornerRadius: brand.radii.md, style: .continuous)
                .fill(brand.surfacePrimaryBackground)
        )
    }

    /// "Price, $149.00/month, was $169.00": the label, then the value with
    /// the struck price after it as words (VoiceOver doesn't read a
    /// strikethrough), then the detail.
    nonisolated static func spokenLabel(_ row: ProductTerms.Row) -> String {
        let shown = row.note.map { "\(row.value) \($0)" } ?? row.value
        let value = row.struckValue.map { L10n.format("products.overview.wasPrice %@ %@", shown, $0) } ?? shown
        return [row.label, value, row.detail].compactMap { $0 }.joined(separator: ", ")
    }
}

/// Optional discount and gift-card codes, folded behind a disclosure so they
/// don't crowd checkout for the common case. Each applies through the
/// preview: one the server doesn't credit is refused here, with its message,
/// before Stripe ever opens.
struct ProductCodesView: View {
    @Bindable var model: ProductPurchaseModel
    @State private var expanded = false
    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            if let code = model.appliedDiscountCode {
                appliedRow(L10n.string("checkout.discountCode"), code) { await model.removeDiscountCode() }
            }
            if let code = model.appliedGiftCardCode {
                appliedRow(L10n.string("checkout.giftCardCode"), code) { await model.removeGiftCardCode() }
            }
            if model.appliedDiscountCode == nil || model.appliedGiftCardCode == nil {
                Button {
                    withAnimation { expanded.toggle() }
                } label: {
                    Label(L10n.string("checkout.addCode"), systemImage: expanded ? "chevron.down" : "chevron.right")
                        .font(SessionsTypography.caption.weight(.semibold))
                }
                .buttonStyle(.plain)
            }
            if expanded {
                if model.appliedDiscountCode == nil {
                    codeField(
                        id: "code.discount",
                        label: L10n.string("checkout.discountCode"),
                        text: $model.discountCode,
                        error: model.discountCodeError
                    ) { await model.applyDiscountCode() }
                }
                if model.appliedGiftCardCode == nil {
                    codeField(
                        id: "code.giftCard",
                        label: L10n.string("checkout.giftCardCode"),
                        text: $model.giftCardCode,
                        error: model.giftCardCodeError
                    ) { await model.applyGiftCardCode() }
                }
            }
        }
        .sessionsAnimation(value: model.appliedDiscountCode)
        .sessionsAnimation(value: model.appliedGiftCardCode)
        .sessionsAnimation(value: model.discountCodeError)
        .sessionsAnimation(value: model.giftCardCodeError)
    }

    private func codeField(
        id: String,
        label: String,
        text: Binding<String>,
        error: String?,
        apply: @escaping () async -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
            HStack(spacing: SessionsSpacing.sm) {
                SessionsFieldGroup([SessionsField(id: id, label: label, kind: .code, text: text)])
                Button(L10n.string("checkout.applyCode")) { Task { await apply() } }
                    .buttonStyle(.sessions(.secondary, isLoading: model.isApplyingCode, fullWidth: false))
                    .disabled(text.wrappedValue.nilIfBlank == nil || model.isApplyingCode)
            }
            if let error { SessionsInlineError(error) }
        }
        .transition(.opacity)
    }

    private func appliedRow(_ label: String, _ code: String, remove: @escaping () async -> Void) -> some View {
        HStack {
            Label {
                Text(FactLine.join([label, code], keepingPartsWhole: false)).font(SessionsTypography.rowSubtitle)
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.sessionsPositiveText)
            }
            Spacer()
            Button(L10n.string("checkout.removeCode")) { Task { await remove() } }
                .font(SessionsTypography.caption.weight(.semibold))
                .tint(brand.accentTextColor)
        }
        .transition(.sessionsCollapse)
    }
}


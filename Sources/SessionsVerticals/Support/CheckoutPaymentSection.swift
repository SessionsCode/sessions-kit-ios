import SwiftUI
import SessionsDesignSystem

/// The checkout's **Payment** section — the web's, in the same place: after
/// the order's own fields, above the codes, add-ons and Pay.
///
/// - The heading carries a **Test mode** tag when the business is in test
///   mode (its publishable key is a test key; see ``TestCard``).
/// - With only a card to pay with it is one row of ``PaymentOptionList``,
///   **Pay with card**, its radio chosen, as the web draws it; a flow that
///   also offers passes or credits passes its own list as `options`, whose
///   first choice is the card.
/// - With the card chosen: in test mode the test card chooser, which
///   stands in for the card form, so a demo business never shows a field for
///   a real card; in live mode the line that says the card comes next, on
///   Stripe's sheet. Both sit inside the card's row (``CardPaymentDetails``);
///   an `options` list that draws them itself sets `cardFormInOptions`.
/// - `cardExtra` closes the card's row, under its form: the discount and
///   gift-card codes, which only ever take money off what the card pays. An
///   `options` list puts them in its own card row.
struct CheckoutPaymentSection<Options: View>: View {
    let testMode: Bool
    @Binding var testCard: TestCard
    /// Whether the card is the chosen way to pay (false while a pass or
    /// credit is chosen in `options`).
    var cardSelected = true
    /// The product checkout's form: no heading, the Test mode tag on the
    /// card's own row and the test card chooser inside it.
    var tagsCardRow = false
    /// The `options` list holds the card's form inside the card's row, so
    /// the section doesn't draw it under the list.
    var cardFormInOptions = false
    /// The card's form in its row: false while nothing is left for the card
    /// to charge (a gift card paying the whole order), leaving `cardExtra`.
    var showsCardForm = true
    /// Last in the card's row, under its form (the codes).
    var cardExtra: AnyView? = nil
    /// The section's own "Payment" heading and its Test mode tag. Off where
    /// the sheet's heading already says Payment and carries the tag, once
    /// for the whole checkout (the session checkout sheet), as on the web.
    var showsTestTag = true
    @ViewBuilder var options: () -> Options

    @Environment(\.brandTheme) private var brand

    var body: some View {
        if tagsCardRow, Options.self == EmptyView.self {
            taggedCardRow
        } else {
            sectioned
        }
    }

    /// The product checkout's: the one row, "Pay with card" with its Test
    /// mode tag, and no heading.
    private var taggedCardRow: some View {
        cardList(tagsTestMode: testMode)
    }

    /// "Pay with card" as the list's one row, chosen, holding the card's form.
    private func cardList(tagsTestMode: Bool) -> some View {
        PaymentOptionList(
            rows: [PaymentOptionRow(value: 0, method: .card(brand: testMode ? testCard.brand : nil), primary: L10n.string("payment.card"), tagsTestMode: tagsTestMode)],
            selection: .constant(0)
        ) { _ in
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                if showsCardForm {
                    CardPaymentDetails(testMode: testMode, testCard: $testCard)
                }
                if let cardExtra { cardExtra }
            }
        }
    }

    private var sectioned: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            if showsTestTag {
                header
            }
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                if Options.self == EmptyView.self {
                    cardList(tagsTestMode: false)
                } else {
                    options()
                }
                if cardSelected, Options.self != EmptyView.self, !cardFormInOptions {
                    if testMode {
                        TestCardChooser(selection: $testCard)
                            .transition(.sessionsCollapse)
                    } else {
                        Text(L10n.string("payment.cardNext"))
                            .font(SessionsTypography.rowSubtitle)
                            .foregroundStyle(Color.sessionsSubduedText)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, SessionsSpacing.xs)
                            .transition(.sessionsCollapse)
                    }
                }
            }
            .sessionsAnimation(value: cardSelected)
        }
    }

    /// Whether the Payment heading carries the Test mode tag: in test mode,
    /// only while Pay charges the card, and never where the sheet's own
    /// heading already says it for the whole checkout.
    static func headingTagsTestMode(testMode: Bool, cardSelected: Bool, sheetHeadingTags: Bool) -> Bool {
        testMode && cardSelected && !sheetHeadingTags
    }

    private var header: some View {
        HStack(alignment: .center, spacing: SessionsSpacing.sm) {
            Text(L10n.string("payment.heading"))
                .font(SessionsTypography.caption)
                .fontWeight(.medium)
                .foregroundStyle(Color.sessionsSubduedText)
                .textCase(.uppercase)
                .kerning(0.4)
                .accessibilityAddTraits(.isHeader)
            // Only while Pay charges the card: a pass or credit charges
            // nothing, test mode or not.
            if Self.headingTagsTestMode(testMode: testMode, cardSelected: cardSelected, sheetHeadingTags: !showsTestTag) {
                TestModeTag()
                    .transition(.opacity)
            }
        }
        .padding(.leading, SessionsSpacing.xs)
    }
}

extension CheckoutPaymentSection where Options == EmptyView {
    init(testMode: Bool, testCard: Binding<TestCard>, tagsCardRow: Bool = false, showsCardForm: Bool = true, cardExtra: AnyView? = nil, showsTestTag: Bool = true) {
        self.showsTestTag = showsTestTag
        self.showsCardForm = showsCardForm
        self.testMode = testMode
        self._testCard = testCard
        self.cardSelected = true
        self.tagsCardRow = tagsCardRow
        self.showsCardForm = showsCardForm
        self.cardExtra = cardExtra
        self.options = { EmptyView() }
    }
}

/// The caution "Test mode" tag beside the Payment heading, or after the
/// card's name: a flask and the words, the same flask the web and Android
/// draw. Tapping it opens ``TestModeExplainer``, which says what test mode
/// means.
struct TestModeTag: View {
    @State private var explaining = false

    var body: some View {
        Button {
            explaining = true
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "flask.fill")
                    .imageScale(.small)
                Text(L10n.string("payment.testModeTag"))
            }
            .font(SessionsTypography.caption.weight(.semibold))
            .foregroundStyle(Color.sessionsWarningText)
            .padding(.leading, SessionsSpacing.xs)
            .padding(.trailing, SessionsSpacing.sm)
            .padding(.vertical, 2)
            .background(Color.sessionsWarningText.opacity(0.14), in: Capsule())
            // The chip is small; its target reaches the 44pt the guidelines
            // ask, without making the heading it sits in any taller.
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -12)
        .accessibilityLabel(L10n.string("payment.testMode.help.accessibilityLabel"))
        .sheet(isPresented: $explaining) {
            TestModeExplainer()
        }
    }
}

/// What test mode means, opened from its tag: no real payment is made, by
/// card or any other method (the business hasn't finished connecting
/// payments, or is previewing), how the test cards work, and that no payment
/// details are kept. The web's
/// `PaymentOptionTag` sheet, in the same words.
struct TestModeExplainer: View {
    @Environment(\.brandTheme) private var brand

    private let points: [(symbol: String, key: String)] = [
        ("wallet.bifold", "payment.testMode.help.noCharge"),
        ("flask", "payment.testMode.help.testCards"),
        ("lock", "payment.testMode.help.nothingSaved"),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                    TestModeIllustration()
                    ForEach(points, id: \.key) { point in
                        HStack(alignment: .center, spacing: SessionsSpacing.md) {
                            // Each point's icon on a soft accent tile, as the
                            // web's sheet sets it.
                            Image(systemName: point.symbol)
                                .font(.body.weight(.medium))
                                .foregroundStyle(brand.accentTextColor)
                                .frame(width: 40, height: 40)
                                .background(
                                    brand.accentColor.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous)
                                )
                                .accessibilityHidden(true)
                            Text(L10n.string(forKey: point.key))
                                .font(SessionsTypography.body)
                                .foregroundStyle(brand.surfacePrimaryText)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.horizontal, SessionsSpacing.xl)
                .padding(.vertical, SessionsSpacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(brand.surfacePrimaryBackground)
            .navigationTitle(L10n.string("payment.testMode.help.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                SessionsConfirmToolbarItem(.done)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

/// The explainer's picture: the shared spot illustration of test mode (our
/// own generic cards, a phone's wallet and the tag's flask, no real brands,
/// since test mode covers every way to pay) on a soft accent band, as the
/// business home's Test mode sheet draws it. The web's and Android's sheets
/// draw the same picture. Decorative.
struct TestModeIllustration: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ConfirmIllustration(kind: .testMode, accent: brand.accentColor, surface: brand.surfacePrimaryBackground)
            .frame(height: 104)
            .frame(maxWidth: .infinity)
            .padding(.vertical, SessionsSpacing.md)
            .background(
                brand.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.12),
                in: RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
            )
            .accessibilityHidden(true)
    }
}

/// The web's `TestModeCardChooser`: a field whose value leads with the
/// outcome and carries the card — its brand's mark and "•••• 4242" — as
/// subdued detail, opening a menu of the test cards. What test mode means
/// is behind the Test mode tag (``TestModeExplainer``), not under the field.
struct TestCardChooser: View {
    @Binding var selection: TestCard

    @Environment(\.brandTheme) private var brand

    var body: some View {
        Menu {
            // Each outcome over its card, the chosen one checked — the web
            // menu's rows.
            Picker(selection: $selection) {
                ForEach(TestCard.allCases) { card in
                    Label {
                        Text(card.outcome)
                        Text(verbatim: "•••• \(card.last4)")
                    } icon: {
                        PaymentCardMark.image(card.brand)
                    }
                    .accessibilityLabel("\(card.outcome), \(card.spokenCardLine)")
                    .tag(card)
                }
            } label: {
                EmptyView()
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: SessionsSpacing.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(selection.outcome)
                        .font(SessionsTypography.rowTitle)
                        .foregroundStyle(brand.surfacePrimaryText)
                        .multilineTextAlignment(.leading)
                    PaymentCardLabel(brand: selection.brand, last4: selection.last4, colored: true)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                Spacer(minLength: SessionsSpacing.sm)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.sessionsSubduedText)
                    .accessibilityHidden(true)
            }
            .padding(SessionsSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .sessionsCardSurface(padding: 0, cornerRadius: \.md)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.string("payment.testCard.label"))
        .accessibilityValue("\(selection.outcome), \(selection.spokenCardLine)")
    }
}

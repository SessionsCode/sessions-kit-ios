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
/// - With the card chosen: in test mode the **Test card** chooser, which
///   stands in for the card form, so a demo business never shows a field for
///   a real card; in live mode the line that says the card comes next, on
///   Stripe's sheet. Both sit inside the card's row (``CardPaymentDetails``);
///   an `options` list that draws them itself sets `cardFormInOptions`.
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
            rows: [PaymentOptionRow(value: 0, method: .card, primary: L10n.string("payment.card"), tagsTestMode: tagsTestMode)],
            selection: .constant(0)
        ) { _ in
            CardPaymentDetails(testMode: testMode, testCard: $testCard)
        }
    }

    private var sectioned: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            header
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
            if testMode, cardSelected {
                TestModeTag()
                    .transition(.opacity)
            }
        }
        .padding(.leading, SessionsSpacing.xs)
    }
}

extension CheckoutPaymentSection where Options == EmptyView {
    init(testMode: Bool, testCard: Binding<TestCard>, tagsCardRow: Bool = false) {
        self.testMode = testMode
        self._testCard = testCard
        self.cardSelected = true
        self.tagsCardRow = tagsCardRow
        self.options = { EmptyView() }
    }
}

/// The caution "Test mode" pill beside the Payment heading.
struct TestModeTag: View {
    var body: some View {
        Text(L10n.string("payment.testModeTag"))
            .font(SessionsTypography.caption.weight(.semibold))
            .foregroundStyle(Color.sessionsWarningText)
            .padding(.horizontal, SessionsSpacing.sm)
            .padding(.vertical, 2)
            .background(Color.sessionsWarningText.opacity(0.14), in: Capsule())
            .accessibilityLabel(L10n.string("payment.testModeTag"))
    }
}

/// The web's `TestModeCardChooser`: a labelled field whose value leads with
/// the outcome and carries the card ("Visa •••• 4242") as subdued detail,
/// opening a menu of the four outcomes; the help line under it.
struct TestCardChooser: View {
    @Binding var selection: TestCard

    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
            Menu {
                // Each outcome over its card, the chosen one checked — the
                // web menu's rows.
                ForEach(TestCard.allCases) { card in
                    Button {
                        selection = card
                    } label: {
                        if card == selection {
                            Label(card.outcome, systemImage: "checkmark")
                        } else {
                            Text(card.outcome)
                        }
                        Text(card.cardLine)
                    }
                }
            } label: {
                HStack(spacing: SessionsSpacing.sm) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.string("payment.testCard.label"))
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                        Text(selection.outcome)
                            .font(SessionsTypography.rowTitle)
                            .foregroundStyle(brand.surfacePrimaryText)
                            .multilineTextAlignment(.leading)
                        Text(selection.cardLine)
                            .font(SessionsTypography.rowSubtitle)
                            .foregroundStyle(Color.sessionsSubduedText)
                            .monospacedDigit()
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

            Text(L10n.string("payment.testCard.help"))
                .font(SessionsTypography.caption)
                .foregroundStyle(Color.sessionsSubduedText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, SessionsSpacing.xs)
        }
    }
}

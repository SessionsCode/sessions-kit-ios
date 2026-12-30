import SwiftUI

/// "Subscribe | $168.37/month": the verb, a hairline, the amount — the web's
/// buy button. Stacks the amount under the verb when the two don't fit on
/// one line (large text), and reads as one spoken label.
///
/// With `showsAmount` false (a checkout's order summary is up, ending on the
/// same amount) the hairline and the amount fade out as the verb glides to
/// the middle, and the label keeps the width it had with them, so the button
/// never changes size; they come back the same way.
///
/// Shared by every button that names what it charges: the buyer apps' Pay,
/// the staff app's Charge.
public struct SessionsAmountButtonLabel: View {
    let verb: String
    let amount: String?
    /// A muted "+ tax" after the amount.
    var note: String?
    var showsAmount: Bool
    /// The amount isn't priced yet (tax still being worked out): `amount` is
    /// a stand-in of the same shape, drawn as a placeholder of its size, so
    /// the button keeps its width when the real figure lands.
    var isAmountPending: Bool
    let spokenLabel: String

    public init(verb: String, amount: String?, note: String? = nil, showsAmount: Bool = true, isAmountPending: Bool = false, spokenLabel: String) {
        self.verb = verb
        self.amount = amount
        self.note = note
        self.showsAmount = showsAmount
        self.isAmountPending = isAmountPending
        self.spokenLabel = spokenLabel
    }

    @ScaledMetric(relativeTo: .body) private var hairlineHeight: CGFloat = 18

    public var body: some View {
        Group {
            if let amount {
                ViewThatFits(in: .horizontal) {
                    ZStack {
                        // Holds the full label's width while the amount is out.
                        inline(amount, showsAmount: true)
                            .hidden()
                        inline(amount, showsAmount: showsAmount)
                    }
                    VStack(spacing: 2) {
                        Text(verb)
                        amountText(amount)
                            .redacted(reason: isAmountPending ? .placeholder : [])
                            .opacity(showsAmount ? 1 : 0)
                    }
                    .multilineTextAlignment(.center)
                }
                .sessionsAnimation(SessionsMotion.swap, value: showsAmount)
            } else {
                Text(verb)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
    }

    /// "Pay | $150.00" on one line, or the verb alone.
    private func inline(_ amount: String, showsAmount: Bool) -> some View {
        HStack(spacing: 0) {
            Text(verb)
            if showsAmount {
                HStack(spacing: SessionsSpacing.md) {
                    Rectangle()
                        .frame(width: 1, height: hairlineHeight)
                        .opacity(0.35)
                    amountText(amount)
                        .redacted(reason: isAmountPending ? .placeholder : [])
                }
                .padding(.leading, SessionsSpacing.md)
                .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .leading)))
            }
        }
        .fixedSize()
    }

    /// "$150.00/month", then a muted "+ tax" a space after it.
    private func amountText(_ amount: String) -> Text {
        guard let note else { return Text(amount).monospacedDigit() }
        return Text("\(Text(amount).monospacedDigit()) \(Text(note).foregroundStyle(.secondary))")
    }
}

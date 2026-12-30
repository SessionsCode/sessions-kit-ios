import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// The booked session's Payment details, opened from the payment card's ⋯:
/// the bill the order was made of — each line before its fee, the subtotal,
/// the booking fee by its name, what came off, each tax by name with its
/// rate, the tip and donation, to the total — then what paid it, the card's
/// own lines, so the payments read as what settled that total. The receipt
/// is a tap away under it. The web's account booking page `PaymentSheet`
/// over `buildBookingBill`.
struct BookedPaymentDetailsSheet: View {
    let bill: BookingBill
    let lines: [BookedPaymentChipLine]
    let receiptLink: String?

    @Environment(\.brandTheme) private var brand
    @Environment(\.dismiss) private var dismiss
    @State private var receipt = ReceiptOpener()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                    VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                        ForEach(bill.items) { row in
                            line(row, font: SessionsTypography.rowTitle)
                        }
                        if bill.showsSubtotal {
                            rule
                            line(bill.subtotal, font: SessionsTypography.rowSubtitle)
                        }
                        ForEach(bill.adjustments) { row in
                            line(row, font: SessionsTypography.rowSubtitle)
                        }
                        rule
                        line(bill.total, font: SessionsTypography.rowTitleStrong)
                    }
                    if !lines.isEmpty {
                        // What settled the total: each way it was paid, as
                        // the payment card lists them.
                        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                            ForEach(lines) { paid in
                                paidLine(paid)
                            }
                        }
                        .padding(.top, SessionsSpacing.xs)
                    }
                    if let receiptLink {
                        Button {
                            receipt.open(receiptLink)
                        } label: {
                            Label(L10n.string("orders.viewReceipt", table: .account), systemImage: "doc.text")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.sessions(.secondary, isLoading: receipt.isOpening))
                        .disabled(receipt.isOpening)
                        .padding(.top, SessionsSpacing.sm)
                    }
                }
                .padding(.horizontal, SessionsSpacing.lg)
                .padding(.vertical, SessionsSpacing.md)
            }
            .brandedSheetSurface(brand)
            .navigationTitle(L10n.string("booking.payment.details"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                SessionsCloseToolbarItem { dismiss() }
            }
        }
        .receiptPreview(receipt)
        .presentationDetents([.medium, .large])
        .brandedSheet(brand)
    }

    private var rule: some View {
        Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
    }

    /// One row of the bill: its label (with "2 × $45.00" under it) and its
    /// amount, a discount in the positive colour.
    private func line(_ row: BookingBill.Row, font: Font) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.label)
                if let detail = row.detail {
                    Text(detail)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(row.amount)
                .monospacedDigit()
                .fixedSize()
                .foregroundStyle(row.cents < 0 ? brand.positiveColor : Color.primary)
        }
        .font(font)
        .accessibilityElement(children: .combine)
    }

    /// A way the booking was paid: its mark, "•••• 4242" or the pass's name,
    /// what is still owed or came back under it, and the amount.
    private func paidLine(_ paid: BookedPaymentChipLine) -> some View {
        HStack(alignment: .center, spacing: SessionsSpacing.sm) {
            BookedPaymentTile(method: paid.method)
                .frame(width: SessionsResourceCard.leadingColumn)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(paid.label)
                    .font(SessionsTypography.rowSubtitle.weight(.semibold))
                    .accessibilityLabel(paid.spokenLabel ?? paid.label)
                if let detail = paid.detail, !detail.isEmpty {
                    Text(detail)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let amount = paid.amount {
                Text(amount)
                    .font(SessionsTypography.rowSubtitle.weight(.semibold))
                    .monospacedDigit()
                    .fixedSize()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

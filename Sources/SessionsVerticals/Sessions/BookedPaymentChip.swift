import SwiftUI
import SessionsDesignSystem
#if canImport(UIKit)
import UIKit
#endif

/// What paid for a booking and the reference that goes with it, as one quiet
/// card on the booked step — the step's resource, drawn like the check-in's
/// place card: each method's tile, its name and what it has left or owes, and
/// the amount; the confirmation code under them; and a ⋯ on the trailing edge
/// with what can be done with the payment (View receipt, Copy confirmation
/// code). The web's `BookedPaymentCard`.
struct BookedPaymentChip: View {
    let lines: [BookedPaymentChipLine]
    let code: String?
    /// The order's receipt, host-relative, opened in Quick Look.
    let receiptLink: String?

    @Environment(\.brandTheme) private var brand
    @Environment(\.toastCenter) private var toasts
    @State private var receipt = ReceiptOpener()

    var body: some View {
        if !lines.isEmpty || code != nil {
            card.receiptPreview(receipt)
        }
    }

    /// With nothing that paid to name, the code is the card's one line.
    private var shown: [BookedPaymentChipLine] {
        lines.isEmpty
            ? [BookedPaymentChipLine(id: "code", method: nil, label: L10n.string("booking.confirmationCode.eyebrow"))]
            : lines
    }

    private var card: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, line in
                    row(line, showsCode: index == shown.count - 1)
                }
            }
            .padding(.vertical, SessionsSpacing.sm)
            .padding(.leading, SessionsSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            if receiptLink != nil || code != nil {
                menu
            }
        }
        .background(Color.primary.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
        .accessibilityElement(children: .contain)
    }

    private func row(_ line: BookedPaymentChipLine, showsCode: Bool) -> some View {
        HStack(alignment: .center, spacing: SessionsSpacing.sm) {
            tile(line.method)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(line.label)
                    .font(SessionsTypography.rowSubtitle.weight(.semibold))
                    .foregroundStyle(.primary)
                if let detail = line.detail, !detail.isEmpty {
                    Text(detail)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                if showsCode, let code {
                    HStack(spacing: 4) {
                        if !lines.isEmpty {
                            Text(L10n.string("booking.confirmationCode.eyebrow"))
                        }
                        Text(code)
                            .monospaced()
                            .textSelection(.enabled)
                            .speechSpellsOutCharacters()
                    }
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let amount = line.amount {
                Text(amount)
                    .font(SessionsTypography.rowSubtitle.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }
        }
        .frame(minHeight: 32)
    }

    @ViewBuilder private func tile(_ method: BookedPaymentChipLine.Method?) -> some View {
        switch method {
        case .pass:
            ProductMiniCard(kind: .pass, issuer: nil, size: .mark)
        case .membership:
            ProductMiniCard(kind: .membership, issuer: nil, size: .mark)
        case .later:
            // Nothing is paying yet: a blank card, drawn flat.
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                .frame(width: 24, height: 15)
        case nil:
            Image(systemName: "receipt")
                .font(SessionsTypography.rowSubtitle)
                .foregroundStyle(brand.accentTextColor)
                .frame(width: 28, height: 28)
                .background(brand.accentTextColor.opacity(0.14), in: Circle())
        }
    }

    private var menu: some View {
        Menu {
            if let receiptLink {
                Button { receipt.open(receiptLink) } label: {
                    Label(L10n.string("orders.viewReceipt", table: .account), systemImage: "doc.text")
                }
            }
            #if canImport(UIKit)
            if let code {
                Button {
                    UIPasteboard.general.string = code
                    toasts.show(L10n.string("booking.confirmationCode.copied"))
                } label: {
                    Label(L10n.string("booking.confirmationCode.copy"), systemImage: "doc.on.doc")
                }
            }
            #endif
        } label: {
            Group {
                if receipt.isOpening {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "ellipsis")
                        .font(SessionsTypography.rowSubtitle.weight(.semibold))
                        .foregroundStyle(brand.surfacePrimaryTextSubdued)
                }
            }
            .frame(width: 44, height: 48)
            .contentShape(Rectangle())
        }
        .disabled(receipt.isOpening)
        .accessibilityLabel(L10n.string("booking.payment.actions"))
    }
}

/// The check-in code on the check-in step, as a small ticket stub: the code
/// on its own white card, and what it is for — opening the full code. The
/// web's `CheckInTimelineAction`.
struct CheckInStub: View {
    let model: BookingManagementModel

    @Environment(\.brandTheme) private var brand

    var body: some View {
        if let url = model.checkInURL() {
            Button {
                model.sheet = .checkIn
            } label: {
                HStack(spacing: SessionsSpacing.md) {
                    CheckInQRCode(url: url, booking: model.booking, size: 64)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.string("checkIn.heading"))
                            .font(SessionsTypography.rowTitleStrong)
                            .foregroundStyle(.primary)
                        Text(L10n.string("checkIn.subheading"))
                            .font(SessionsTypography.rowSubtitle)
                            .foregroundStyle(Color.sessionsSubduedText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.sessionsSubduedText)
                        .accessibilityHidden(true)
                }
                .padding(SessionsSpacing.sm)
                .padding(.trailing, SessionsSpacing.xs)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.string("checkIn.heading"))
            .accessibilityHint(L10n.string("checkIn.subheading"))
        }
    }
}

import SwiftUI
import SessionsDesignSystem
import SessionsModels
#if canImport(UIKit)
import UIKit
#endif

// A press and hold on a pass, membership or gift card in a list (Purchases,
// an account's passes) shows its wallet card, risen on its stage as its own
// page opens on it, then what it has left and when it renews or runs out —
// the booked page's peek family (`SessionPeeks.swift`). Under it: View
// details (the row's tap), then what the purchase's page offers that needs
// no step of its own — Book with a usable pass, Copy code on a gift card.

public extension View {
    /// A press and hold shows ``PurchasePeek`` with `open` (View details,
    /// the row's own tap) leading its menu.
    func purchasePeek(_ purchase: OwnedProduct, showsBusiness: Bool = false, open: (() -> Void)?) -> some View {
        modifier(PurchasePeekModifier(purchase: purchase, showsBusiness: showsBusiness, open: open))
    }
}

private struct PurchasePeekModifier: ViewModifier {
    let purchase: OwnedProduct
    let showsBusiness: Bool
    let open: (() -> Void)?

    @Environment(VerticalsHost.self) private var host
    @Environment(\.productCardIssuer) private var appIssuer
    @Environment(\.openBusinessSchedule) private var openSchedule

    /// Book, as the wallet card's stub offers it: a pass still good for a
    /// session, where the app has the one schedule to go to.
    private var book: (@MainActor () -> Void)? {
        guard purchase.kind != .giftCard, purchase.isUsable() else { return nil }
        return openSchedule
    }

    func body(content: Content) -> some View {
        content.sessionsPeek {
            if let open {
                Button(action: open) {
                    Label(L10n.string("peek.viewDetails", table: .account), systemImage: purchase.kind == .giftCard ? "giftcard" : "ticket")
                }
            }
            if let book {
                Button(action: book) {
                    Label(L10n.string("card.book", table: .products), systemImage: "calendar.badge.plus")
                }
            }
            #if canImport(UIKit)
            if let code = purchase.giftCardCode?.nilIfBlank {
                Button {
                    UIPasteboard.general.string = code
                    Haptics.notify(.success)
                } label: {
                    Label(L10n.string("purchases.copyCode"), systemImage: "doc.on.doc")
                }
            }
            #endif
        } preview: {
            // The preview is hosted apart from the page: the host (for its
            // money) and the app's own issuer are handed on.
            PurchasePeek(purchase: purchase, issuer: purchase.cardIssuer(fallback: appIssuer), showsBusiness: showsBusiness)
                .environment(host)
                .environment(\.productCardIssuer, appIssuer)
        }
    }
}

/// The purchase, larger: its wallet card on the stage its page opens on,
/// then its name, what's left and the date that matters.
struct PurchasePeek: View {
    let purchase: OwnedProduct
    let issuer: ProductCardIssuer?
    let showsBusiness: Bool

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ProductCardStage(edgeToEdge: true) {
                purchase.walletCard(issuer: issuer, money: host.money, bookLabel: "", onBook: nil)
            }
            .accessibilityHidden(true)
            SessionsPeekCaption(
                eyebrow: showsBusiness ? purchase.businessName : nil,
                title: purchase.name,
                subtitle: left
            ) {
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    if PurchaseStatus.isTagged(purchase.status) {
                        StatusBadge(PurchaseStatus.label(purchase.status), tone: PurchaseStatus.tone(purchase.status))
                            .fixedSize()
                    }
                    if let issue = purchase.billingIssue {
                        Label(issue, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color.sessionsCriticalText)
                    } else if let line = PurchaseDates.renewal(purchase) {
                        Label(line, systemImage: purchase.hold == nil ? "calendar" : "pause.circle")
                            .foregroundStyle(brand.surfacePrimaryTextSubdued)
                    }
                    if let due = purchase.balanceDue, due > 0 {
                        Text(L10n.format("orders.balanceDue %@", table: .account, host.money(due)))
                            .fontWeight(.semibold)
                            .foregroundStyle(Color.sessionsWarningText)
                    }
                }
                .font(SessionsTypography.rowSubtitle)
                .padding(.top, SessionsSpacing.xs)
            }
        }
    }

    /// What's left, in words, as its page's summary says it.
    private var left: String? {
        if let remaining = purchase.sessionsRemaining, let total = purchase.totalSessions, remaining <= total {
            return L10n.string("purchases.sessionsOf \(remaining) \(total)")
        }
        if let remaining = purchase.sessionsRemaining {
            return String(localized: "purchases.sessionsLeft \(remaining)", bundle: .module)
        }
        if let unlimited = purchase.unlimitedLine { return unlimited }
        if let balance = purchase.balanceRemaining {
            return String(format: L10n.string("purchases.balance %@"), host.money(balance))
        }
        return nil
    }
}

/// An order, whole: who it's with and when, each thing it bought or booked
/// on its own line, how it was paid, any problem, and the total — what its
/// receipt says, before the receipt opens.
struct OrderPeek: View {
    let order: OrderSummary
    let showsBusiness: Bool

    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SessionsPeekCaption(
                eyebrow: showsBusiness ? order.business?.name : nil,
                title: order.title,
                subtitle: order.sessionLine(showsBusiness: false) ?? order.placedLine(showsBusiness: false)
            )
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                ForEach(Array(order.lines.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
                        Text(line.quantity > 1 ? "\(line.quantity) × \(line.name)" : line.name)
                            .font(SessionsTypography.rowSubtitle)
                            .foregroundStyle(brand.surfacePrimaryText)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                    }
                }
                if !order.payments.isEmpty {
                    OrderPaymentMarks(payments: order.payments)
                        .padding(.top, SessionsSpacing.xs)
                }
                HStack(alignment: .firstTextBaseline) {
                    HStack(spacing: SessionsSpacing.xs) {
                        ForEach(order.tags, id: \.self) { StatusBadge($0.label, tone: $0.tone).fixedSize() }
                    }
                    Spacer(minLength: SessionsSpacing.sm)
                    Text(order.total)
                        .font(SessionsTypography.sectionTitle)
                        .foregroundStyle(brand.surfacePrimaryText)
                        .monospacedDigit()
                }
                .padding(.top, SessionsSpacing.xs)
            }
            .padding(SessionsPeekCaption.inset)
            .padding(.top, -SessionsPeekCaption.inset)
        }
    }
}

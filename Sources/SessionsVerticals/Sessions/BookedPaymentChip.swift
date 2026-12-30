import SwiftUI
import SessionsDesignSystem
import SessionsModels
#if canImport(UIKit)
import UIKit
#endif

/// What paid for a booking, as one resource card on the booked step (the
/// surface the place card and the check-in stub share,
/// ``SessionsResourceCard``): each method's mark, its name and what it has
/// left or owes, and the amount tight beside a ⋯ on the first line's trailing
/// edge; the booking's confirmation code once, under the first line — or, on
/// a split payment, on its own row after the last method, so it never reads as
/// one pass's code; and an inset hairline between a split payment's methods. The ⋯ holds what can be
/// done with the payment (Payment details — the bill, in its own sheet —
/// View receipt, Copy code with the code under it).
///
/// Each line opens what paid: a pass or membership its purchase page (pushed,
/// as the account's Purchases does, with every booking made with it), a card
/// the order's receipt. The web's `BookedPaymentCard`.
struct BookedPaymentChip: View {
    let lines: [BookedPaymentChipLine]
    let code: String?
    /// The order's receipt, host-relative, opened in Quick Look.
    let receiptLink: String?
    /// What the order was made of, for the ⋯'s Payment details; nil where
    /// there is no bill to draw.
    var bill: BookingBill? = nil

    @Environment(\.brandTheme) private var brand
    @Environment(\.toastCenter) private var toasts
    /// The business's mark on each pass card, handed on to the peek, which
    /// is drawn apart from the page.
    @Environment(\.productCardIssuer) private var issuer
    @State private var receipt = ReceiptOpener()
    @State private var showsDetails = false

    var body: some View {
        if !lines.isEmpty || code != nil {
            card
                .sessionsPeek(isEnabled: hasMenu) {
                    menuItems
                } preview: {
                    BookedPaymentPeek(lines: lines, code: code)
                        .environment(\.productCardIssuer, issuer)
                }
                .receiptPreview(receipt)
                .sheet(isPresented: $showsDetails) {
                    if let bill {
                        BookedPaymentDetailsSheet(bill: bill, lines: lines, receiptLink: receiptLink)
                            .environment(\.productCardIssuer, issuer)
                    }
                }
        }
    }

    /// With nothing that paid to name, the code is the card's one line.
    private var shown: [BookedPaymentChipLine] {
        lines.isEmpty
            ? [BookedPaymentChipLine(id: "code", method: nil, label: L10n.string("booking.confirmationCode.eyebrow"))]
            : lines
    }

    private var hasMenu: Bool { bill != nil || receiptLink != nil || code != nil }

    /// A split payment's code belongs to the booking, not to the first
    /// method: it takes its own row after the last one.
    private var isSplit: Bool { lines.count > 1 }

    private var card: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, line in
                    if index > 0 {
                        // Between a split payment's methods: a hairline from
                        // the text column, inset past the marks.
                        hairline
                    }
                    opening(line, first: index == 0)
                }
                if isSplit, let code {
                    hairline
                    codeLine(code)
                        .padding(.leading, SessionsResourceCard.leadingColumn + SessionsSpacing.sm)
                }
            }
            .padding(.vertical, SessionsResourceCard.verticalPadding)
            .padding(.leading, SessionsResourceCard.leadingPadding)
            .padding(.trailing, hasMenu ? 0 : SessionsResourceCard.leadingPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            if hasMenu {
                menu
            }
        }
        .sessionsResourceCard()
        .accessibilityElement(children: .contain)
    }

    /// A line that opens what paid: its pass's purchase page, pushed; or the
    /// order's receipt, in Quick Look. Other lines are plain.
    @ViewBuilder private func opening(_ line: BookedPaymentChipLine, first: Bool) -> some View {
        switch line.target {
        case .entitlement(let id):
            VerticalsLink(.purchase(id: id, name: line.label)) {
                row(line, first: first).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(String(format: L10n.string("booking.payment.opens %@"), line.label))
        case .receipt where receiptLink != nil:
            Button { if let receiptLink { receipt.open(receiptLink) } } label: {
                row(line, first: first).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(L10n.string("booking.payment.opensReceipt"))
        default:
            row(line, first: first)
        }
    }

    /// The method and its amount on one line the height of the leading
    /// column, so the mark centres on that line and never on a two-line row;
    /// what it has left right under the label, and on the first line the
    /// booking's code.
    private func row(_ line: BookedPaymentChipLine, first: Bool) -> some View {
        HStack(alignment: .top, spacing: SessionsSpacing.sm) {
            tile(line.method)
                .frame(width: SessionsResourceCard.leadingColumn, height: SessionsResourceCard.lineHeight)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
                    Text(line.label)
                        .font(SessionsTypography.rowSubtitle.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .accessibilityLabel(line.spokenLabel ?? line.label)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let amount = line.amount {
                        Text(amount)
                            .font(SessionsTypography.rowSubtitle.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                            .fixedSize()
                    }
                    if lines.isEmpty, let code {
                        // A booking nothing paid for: the code where an
                        // amount would be, never broken or truncated.
                        Text(code)
                            .font(SessionsTypography.rowSubtitle)
                            .monospacedDigit()
                            .foregroundStyle(Color.sessionsSubduedText)
                            .fixedSize()
                            .textSelection(.enabled)
                            .speechSpellsOutCharacters()
                    }
                }
                .frame(minHeight: SessionsResourceCard.lineHeight)
                if let detail = line.detail, !detail.isEmpty {
                    Text(detail)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if first, lines.count == 1, let code {
                    codeLine(code)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Between a split payment's methods, and before its code: a hairline
    /// from the text column, inset past the marks.
    private var hairline: some View {
        Divider()
            .overlay(Color.primary.opacity(0.1))
            .padding(.leading, SessionsResourceCard.leadingColumn + SessionsSpacing.sm)
            .padding(.vertical, 6)
    }

    /// A reference, not the news: the booking's code once, a step quieter
    /// than what paid. The word gives way before the code, which is never cut.
    private func codeLine(_ code: String) -> some View {
        HStack(spacing: 4) {
            Text(L10n.string("booking.confirmationCode.eyebrow"))
                .lineLimit(1)
            Text(code)
                .monospacedDigit()
                .fixedSize()
                .speechSpellsOutCharacters()
        }
        .font(SessionsTypography.caption)
        .foregroundStyle(Color.sessionsSubduedText)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func tile(_ method: BookedPaymentChipLine.Method?) -> some View {
        BookedPaymentTile(method: method)
    }

    private var menu: some View {
        Menu {
            menuItems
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
            // On the first line, narrow so the amount sits tight beside it;
            // its hit area still the full 44 points.
            .frame(width: 32, height: SessionsResourceCard.lineHeight + 2 * SessionsResourceCard.verticalPadding)
            .contentShape(Rectangle().inset(by: -6))
        }
        .disabled(receipt.isOpening)
        .accessibilityLabel(L10n.string("booking.payment.actions"))
    }

    /// The ⋯'s items, and the press-and-hold peek's: Payment details, View
    /// receipt, Copy confirmation code — the web's `PaymentRowMenuItems`.
    @ViewBuilder private var menuItems: some View {
        if bill != nil {
            Button { showsDetails = true } label: {
                Label(L10n.string("booking.payment.details"), systemImage: "creditcard")
            }
        }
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
                // "Copy code" with the code as the item's subtitle, the way
                // a menu draws a second Text, so it can be read off without
                // copying it.
                Text(L10n.string("purchases.copyCode"))
                Text(code)
                Image(systemName: "doc.on.doc")
            }
        }
        #endif
    }
}

/// The check-in code on the check-in step, as a small ticket stub: the code
/// on its own white card, its heading and, with guests' codes too, how many
/// ("3 codes") — opening the full code. Whose codes they are is the "Added"
/// step's to say, so the stub never repeats the names. Every code's spot
/// follows ("PLACES 4, 6, 9"), never cut short: when it and the spot map's
/// button don't share a line, the button moves under it. The web's
/// `CheckInTimelineAction`. The stub hugs its content, never narrower than a
/// ticket (``CheckInStubWidth``).
struct CheckInStub: View {
    let model: BookingManagementModel

    @Environment(\.brandTheme) private var brand

    var body: some View {
        if let url = model.checkInURL() {
            CheckInStubWidth(minWidth: 280) {
                HStack(alignment: .center, spacing: SessionsSpacing.md) {
                    Button {
                        model.sheet = .checkIn
                    } label: {
                        CheckInQRCode(url: url, booking: model.booking, size: 64)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(heading)
                    .accessibilityHint(caption ?? "")
                    VStack(alignment: .leading, spacing: 2) {
                        Button {
                            model.sheet = .checkIn
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(heading)
                                    .font(SessionsTypography.rowTitleStrong)
                                    .foregroundStyle(.primary)
                                if let caption {
                                    Text(caption)
                                        .font(SessionsTypography.caption)
                                        .foregroundStyle(Color.sessionsSubduedText)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHidden(true)
                        // Where the codes check in to, and the way to see it in
                        // the room: on one line while both fit, else the button
                        // under the spots — the spots are never cut short.
                        if !spots.isEmpty {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: SessionsSpacing.sm) {
                                    spotLine.fixedSize()
                                    spotMapButton
                                }
                                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                                    spotLine.fixedSize(horizontal: false, vertical: true)
                                    spotMapButton
                                }
                            }
                            .padding(.top, 2)
                        }
                    }
                    // Past a short stub's words, the chevron keeps to the
                    // stub's own trailing edge.
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.sessionsSubduedText)
                        .accessibilityHidden(true)
                }
                .padding(SessionsSpacing.sm)
                .padding(.trailing, SessionsSpacing.xs)
                // The booked page's resource-card surface, the payment and
                // place cards' own.
                .sessionsResourceCard()
                // Anywhere on the stub opens the code — the spot line, the
                // gaps and the chevron too, as the web's and Android's stubs
                // do. The QR, heading and Spot map buttons above keep their
                // own taps.
                .contentShape(Rectangle())
                .onTapGesture { model.sheet = .checkIn }
            }
        }
    }

    private var heading: String {
        L10n.string(model.hasGuestCodes ? "checkIn.headingPlural" : "checkIn.heading")
    }

    /// "3 codes" once guests' codes stack with this one; nothing for one code.
    private var caption: String? {
        model.hasGuestCodes ? L10n.string("checkIn.codesCount \(model.guestCodes.count + 1)") : nil
    }

    /// Every code's spot, in number order: this booking's and each guest's.
    private var spots: [String] {
        BookedGuestNames.sortedSpots([model.booking?.spotLabel] + model.guestCodes.map(\.spotLabel))
    }

    /// "PLACE 9", "PLACES 4, 6, 9": the noun small and spaced out, the spots
    /// wrapping between them when they run past the stub.
    private var spotLine: some View {
        let noun = spots.count > 1
            ? BusinessVocabulary.name(model.spotIsSeat ? .seat : .spot, plural: true)
            : L10n.string(model.spotIsSeat ? "tickets.seat" : "manage.spot")
        return HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.xs) {
            Text(noun.uppercased())
                .font(SessionsTypography.captionSmall.weight(.semibold))
                .tracking(0.6)
                .foregroundStyle(Color.sessionsSubduedText)
                .fixedSize()
            Text(spots.joined(separator: ", "))
                .font(SessionsTypography.rowTitleStrong)
                .foregroundStyle(.primary)
        }
        .accessibilityElement(children: .combine)
    }

    private var spotMapButton: some View {
        Button {
            model.showsSpotMap = true
        } label: {
            Label(L10n.string("bookedMap.heading"), systemImage: "map")
                .font(SessionsTypography.captionSmall.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, SessionsSpacing.sm)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// The stub's width: its content's own, never under `minWidth` (so a short
/// stub doesn't read as a chip) nor wider than the column, at its leading
/// edge — rather than stretching across the column because it can.
struct CheckInStubWidth: Layout {
    let minWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let width = width(proposal, child)
        let height = child.sizeThatFits(ProposedViewSize(width: width, height: proposal.height)).height
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }

    private func width(_ proposal: ProposedViewSize, _ child: LayoutSubview) -> CGFloat {
        let ideal = max(minWidth, child.sizeThatFits(.unspecified).width)
        guard let limit = proposal.width, limit.isFinite else { return ideal }
        return min(ideal, limit)
    }
}


/// The check-in step's heading buttons: the code as a QR button when the
/// booking has no spot for a stub to show (or the tickets, for a party), and
/// a ⋯ with what can be done at the door. The web's `CheckInRowActions`.
struct CheckInRowButtons: View {
    let model: BookingManagementModel

    @Environment(\.brandTheme) private var brand

    var body: some View {
        let action = model.doorAction
        HStack(spacing: 0) {
            if action == .tickets || (action == .checkIn && model.booking?.spotLabel == nil) {
                BookingDoorButton(model: model)
            }
            Menu {
                if action == .tickets {
                    Button {
                        model.sheet = .tickets
                    } label: {
                        Label(L10n.string("tickets.showTickets"), systemImage: "qrcode")
                    }
                } else {
                    Button {
                        model.sheet = .checkIn
                    } label: {
                        Label(L10n.string(model.hasGuestCodes ? "checkIn.menuPlural" : "checkIn.menu"), systemImage: "qrcode")
                    }
                }
                if model.onSpotMap {
                    Button {
                        model.showsSpotMap = true
                    } label: {
                        Label(L10n.string("bookedMap.heading"), systemImage: "map")
                    }
                }
                if model.canChangeSpot {
                    Button {
                        model.sheet = .changeSpot
                    } label: {
                        Label(L10n.string(model.spotIsSeat ? "changeSpot.heading.seat" : "changeSpot.heading.spot"), systemImage: "arrow.left.arrow.right")
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(L10n.string("checkIn.actions"))
        }
    }
}

/// What paid, as its mark: a pass's or membership's mini card, a card's
/// brand tile or wallet mark, a blank card for pay later, or the receipt in
/// a tinted circle when nothing is named. The payment card's and the
/// Payment details sheet's, so the two draw one payment alike.
struct BookedPaymentTile: View {
    let method: BookedPaymentChipLine.Method?

    @Environment(\.brandTheme) private var brand

    var body: some View {
        switch method {
        case .pass(let art):
            AppIssuerMiniCard(kind: .pass, artURL: art)
        case .membership(let art):
            AppIssuerMiniCard(kind: .membership, artURL: art)
        case .card(let brand, let wallet):
            if PaymentWalletMark.hasMark(wallet) {
                // Apple Pay's or Google Pay's own mark, as published, the
                // width of a card's tile; the 32-point column keeps its
                // clear space.
                PaymentWalletMark(wallet: wallet, width: 24)
            } else {
                // The card as its brand's own little card, the size of a pass's.
                SessionsCardBrandTile(brand: brand, width: 24, height: 24 / 1.586)
            }
        case .later:
            // Nothing is paying yet: a blank card, drawn flat.
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                .frame(width: 24, height: 15)
        case nil:
            Image(systemName: "receipt")
                .font(SessionsTypography.rowSubtitle)
                .foregroundStyle(brand.accentTextColor)
                .frame(width: SessionsResourceCard.lineHeight, height: SessionsResourceCard.lineHeight)
                .background(brand.accentTextColor.opacity(0.14), in: Circle())
        }
    }
}

import SwiftUI
import SessionsDesignSystem

// MARK: - Kinds

/// The two codes a checkout takes off what the card pays: a discount and a
/// gift card. Each has its own pill in the card's row, its own short sheet
/// (``CheckoutCodeSheet``) and, once it applies, its own row
/// (``AppliedCodeRow``) — the web's code triggers and Android's
/// `CheckoutCodeSheet`, in the same words.
public enum CheckoutCodeKind: String, Hashable, Sendable, Identifiable, CaseIterable {
    case discount
    case giftCard

    public var id: String { rawValue }

    /// The kinds a checkout offers, in pill order, from what the business has.
    static func offered(discounts: Bool, giftCards: Bool) -> [CheckoutCodeKind] {
        allCases.filter { $0 == .discount ? discounts : giftCards }
    }

    /// The pill's and the applied tile's glyph.
    var symbol: String {
        switch self {
        case .discount: "tag"
        case .giftCard: "giftcard"
        }
    }

    /// "Discount", "Gift card": the pill's words and the applied row's subtitle.
    var name: String {
        switch self {
        case .discount: L10n.string("codes.discount.name", table: .codes)
        case .giftCard: L10n.string("codes.giftCard.name", table: .codes)
        }
    }

    /// "Add discount": the sheet's heading and the pill's VoiceOver name.
    var addLabel: String {
        switch self {
        case .discount: L10n.string("codes.discount.add", table: .codes)
        case .giftCard: L10n.string("codes.giftCard.add", table: .codes)
        }
    }

    /// The pill's words, and its VoiceOver name and sheet heading, while a
    /// gift card the buyer holds is already paying: "Another gift card",
    /// "Use another gift card". An order spends one gift card, so a code
    /// typed here is used in the held card's place, not beside it.
    func name(besideHeldGiftCard: Bool) -> String {
        guard self == .giftCard, besideHeldGiftCard else { return name }
        return L10n.string("codes.giftCard.another", table: .codes)
    }

    func addLabel(besideHeldGiftCard: Bool) -> String {
        guard self == .giftCard, besideHeldGiftCard else { return addLabel }
        return L10n.string("codes.giftCard.useAnother", table: .codes)
    }

    /// "Discount code": the field's label.
    var fieldLabel: String {
        switch self {
        case .discount: L10n.string("codes.discount.field", table: .codes)
        case .giftCard: L10n.string("codes.giftCard.field", table: .codes)
        }
    }

    /// Where the code comes from, under the field.
    var help: String {
        switch self {
        case .discount: L10n.string("codes.discount.help", table: .codes)
        case .giftCard: L10n.string("codes.giftCard.help", table: .codes)
        }
    }
}

// MARK: - Entry: pills and applied rows

/// A code the checkout carries, as its row shows it.
struct AppliedCheckoutCode: Hashable, Identifiable {
    let kind: CheckoutCodeKind
    let code: String
    /// What it took off, formatted ("$18.00"), when the preview has said.
    let amount: String?

    var id: CheckoutCodeKind { kind }
}

/// The codes in the card's row: a row for each applied code, then a tinted
/// pill for each kind still on offer. A pill opens its kind's sheet through
/// `add`; a row's × calls `remove`. Rows and pills trade places animated.
///
/// A code that applies while the checkout is up takes VoiceOver's focus once
/// its sheet has gone, as the web moves focus to its Remove control. A
/// checkout that draws its codes in more than one place passes `arrival`, the
/// code still to take focus, so the entry drawn where it lands takes it. The
/// product sheet does this: a code that covers the whole price takes the
/// card's row away, and the applied code moves to where the card was.
struct CheckoutCodesEntry: View {
    let offered: [CheckoutCodeKind]
    let applied: [AppliedCheckoutCode]
    var isDisabled = false
    /// A gift card the buyer holds is paying: the gift card pill offers to
    /// use another in its place.
    var besideHeldGiftCard = false
    /// A code's sheet is up: focus waits for it to go.
    var isAdding = false
    /// The code that just applied and is still to take focus, when the
    /// checkout keeps it (see above). Without it, the entry keeps its own.
    var arrival: Binding<CheckoutCodeKind?>?
    let add: (CheckoutCodeKind) -> Void
    let remove: (CheckoutCodeKind) -> Void

    @AccessibilityFocusState private var focusedRow: CheckoutCodeKind?
    @State private var ownArrival: CheckoutCodeKind?

    private var pending: Binding<CheckoutCodeKind?> { arrival ?? $ownArrival }

    private var pills: [CheckoutCodeKind] {
        offered.filter { kind in !applied.contains { $0.kind == kind } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            ForEach(applied) { code in
                AppliedCodeRow(kind: code.kind, code: code.code, amount: code.amount) { remove(code.kind) }
                    .accessibilityFocused($focusedRow, equals: code.kind)
                    .disabled(isDisabled)
                    .transition(.sessionsCollapse)
            }
            if !pills.isEmpty {
                HStack(spacing: SessionsSpacing.sm) {
                    ForEach(pills) { kind in
                        CheckoutCodePill(kind: kind, besideHeldGiftCard: besideHeldGiftCard) { add(kind) }
                            .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }
                }
                .disabled(isDisabled)
                .transition(.sessionsCollapse)
            }
        }
        .sessionsAnimation(value: applied)
        .onChange(of: applied.map(\.kind)) { old, new in
            guard arrival == nil, let added = new.first(where: { !old.contains($0) }) else { return }
            ownArrival = added
        }
        .task(id: FocusWait(kind: pending.wrappedValue, isAdding: isAdding)) {
            guard let kind = pending.wrappedValue, !isAdding, applied.contains(where: { $0.kind == kind }) else { return }
            // VoiceOver can't move behind a sheet, and once one goes it puts
            // focus back on what opened it: the pill this row replaced. So
            // move it once the sheet is down and VoiceOver is back.
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            focusedRow = kind
            pending.wrappedValue = nil
        }
    }

    private struct FocusWait: Equatable {
        let kind: CheckoutCodeKind?
        let isAdding: Bool
    }
}

/// "Discount" with its tag, on the accent's wash: one kind of code to add.
struct CheckoutCodePill: View {
    let kind: CheckoutCodeKind
    var besideHeldGiftCard = false
    let action: () -> Void

    @Environment(\.brandTheme) private var brand

    var body: some View {
        Button(action: action) {
            Label(kind.name(besideHeldGiftCard: besideHeldGiftCard), systemImage: kind.symbol)
                .font(SessionsTypography.rowSubtitle.weight(.semibold))
                .foregroundStyle(brand.accentTextColor)
                .padding(.horizontal, SessionsSpacing.md)
                .padding(.vertical, SessionsSpacing.sm - 2)
                .background(brand.accentColor.opacity(0.12), in: brand.radii.roundShape)
                // The pill stays small; its target reaches 44pt.
                .padding(.vertical, 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -6)
        .accessibilityLabel(kind.addLabel(besideHeldGiftCard: besideHeldGiftCard))
        .sessionsAnimation(value: besideHeldGiftCard)
    }
}

/// An applied code in the card's row: its kind's glyph on a tile of the
/// brand's wash (as the pill it replaced), the code (a gift card's last four
/// only), the kind under it, what it took off on the trailing edge and a small × to take it back off. VoiceOver
/// reads it as one line, "Discount SPRING, minus $18.00", with a Remove
/// action.
public struct AppliedCodeRow: View {
    let kind: CheckoutCodeKind
    let code: String
    let amount: String?
    let remove: () -> Void

    @Environment(\.brandTheme) private var brand
    @Environment(\.isEnabled) private var isEnabled

    public init(kind: CheckoutCodeKind, code: String, amount: String?, remove: @escaping () -> Void) {
        self.kind = kind
        self.code = code
        self.amount = amount
        self.remove = remove
    }

    private var last4: String? { GiftCardCodeLabel.last4(code) }

    public var body: some View {
        HStack(spacing: SessionsSpacing.md) {
            Image(systemName: kind.symbol)
                .font(SessionsTypography.rowSubtitle.weight(.semibold))
                .foregroundStyle(brand.accentTextColor)
                .frame(width: 32, height: 32)
                .background(
                    brand.accentColor.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous)
                )
            VStack(alignment: .leading, spacing: 1) {
                codeText
                    .font(SessionsTypography.codeApplied)
                    .foregroundStyle(brand.surfacePrimaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(kind.name)
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
            Spacer(minLength: SessionsSpacing.sm)
            if let amount {
                Text(verbatim: "−\(amount)")
                    .font(SessionsTypography.rowTitleStrong)
                    .monospacedDigit()
                    .foregroundStyle(Color.sessionsPositiveText)
                    .transition(.opacity)
            }
            Button(action: remove) {
                Image(systemName: "xmark")
                    .font(SessionsTypography.captionSmall.weight(.bold))
                    .foregroundStyle(Color.sessionsSubduedText)
                    .frame(width: 24, height: 24)
                    .background(brand.surfaceTertiaryBackground, in: brand.radii.roundShape)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, -10)
            .opacity(isEnabled ? 1 : 0.5)
        }
        .frame(minHeight: 44)
        .sessionsAnimation(value: amount)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAction(named: L10n.string("codes.remove", table: .codes), remove)
    }

    @ViewBuilder
    private var codeText: some View {
        switch kind {
        case .discount:
            Text(verbatim: code.uppercased())
        case .giftCard:
            // The dots in the row's own face, as `GiftCardCodeLabel` sets
            // them: monospaced, they run wide.
            Text("\(Text(verbatim: "•••• ").font(SessionsTypography.rowSubtitle))\(Text(verbatim: last4 ?? ""))")
        }
    }

    /// "Discount SPRING, minus $18.00"; "Gift card ending in 32J4, minus $100.00".
    var spoken: String {
        let what: String = switch kind {
        case .discount: "\(kind.name) \(code.uppercased())"
        case .giftCard: "\(kind.name) \(L10n.format("codes.applied.endingIn %@", table: .codes, last4 ?? ""))"
        }
        guard let amount else { return what }
        return "\(what), \(L10n.format("codes.applied.minus %@", table: .codes, amount))"
    }
}

// MARK: - The sheet

/// One kind of code's sheet: a picture of what the code looks like, one big
/// field and a line saying where to find the code. The X closes it, the
/// checkmark applies (a spinner while the preview checks, disabled while the
/// field is empty), and so does Return. A refused code keeps the sheet up
/// with the server's reason under the field; an accepted one closes it.
/// Sized to its content.
public struct CheckoutCodeSheet: View {
    let kind: CheckoutCodeKind
    @Binding var text: String
    let error: String?
    let isApplying: Bool
    let issuer: ProductCardIssuer?
    /// Opened from the pill beside a held gift card: headed "Use another
    /// gift card".
    let besideHeldGiftCard: Bool
    /// Tries the code; true once it applied, which closes the sheet.
    let apply: () async -> Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @State private var height: CGFloat = 360

    public init(
        kind: CheckoutCodeKind,
        text: Binding<String>,
        error: String?,
        isApplying: Bool,
        issuer: ProductCardIssuer? = nil,
        besideHeldGiftCard: Bool = false,
        apply: @escaping () async -> Bool
    ) {
        self.kind = kind
        self._text = text
        self.error = error
        self.isApplying = isApplying
        self.issuer = issuer
        self.besideHeldGiftCard = besideHeldGiftCard
        self.apply = apply
    }

    private var canApply: Bool { text.nilIfBlank != nil && !isApplying }

    public var body: some View {
        NavigationStack {
            ScrollView {
                CheckoutCodeForm(kind: kind, text: $text, error: error, isEnabled: !isApplying, issuer: issuer) {
                    submit()
                }
                .padding(.horizontal, SessionsSpacing.lg)
                .padding(.top, SessionsSpacing.xs)
                .padding(.bottom, SessionsSpacing.lg)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(brand.surfaceSecondaryBackground)
            .navigationTitle(kind.addLabel(besideHeldGiftCard: besideHeldGiftCard))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                SessionsCloseToolbarItem(isEnabled: !isApplying)
                SessionsConfirmToolbarItem(
                    .custom(L10n.string("codes.apply", table: .codes)),
                    isLoading: isApplying,
                    isEnabled: canApply
                ) { submit() }
            }
        }
        .presentationDetents([.height(height + 64)])
        .presentationDragIndicator(.visible)
        .presentationBackground(brand.surfaceSecondaryBackground)
        .interactiveDismissDisabled(isApplying)
    }

    private func submit() {
        guard canApply else { return }
        Task {
            if await apply() { dismiss() }
        }
    }
}

/// The sheet's body, which the Redeem gift card sheet draws too: the hero
/// (a ticket stub for a discount, the business's gift card for a gift
/// card), the field, and the help line — or the refusal in its place.
public struct CheckoutCodeForm: View {
    let kind: CheckoutCodeKind
    @Binding var text: String
    let error: String?
    var isEnabled = true
    let issuer: ProductCardIssuer?
    let onSubmit: () -> Void

    public init(
        kind: CheckoutCodeKind,
        text: Binding<String>,
        error: String?,
        isEnabled: Bool = true,
        issuer: ProductCardIssuer? = nil,
        onSubmit: @escaping () -> Void
    ) {
        self.kind = kind
        self._text = text
        self.error = error
        self.isEnabled = isEnabled
        self.issuer = issuer
        self.onSubmit = onSubmit
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            Group {
                switch kind {
                case .discount: DiscountTicketIllustration()
                case .giftCard: GiftCardCodeFace(code: text, issuer: issuer)
                }
            }
            .padding(.bottom, SessionsSpacing.xs)
            CheckoutCodeField(kind: kind, text: $text, isError: error != nil, onSubmit: onSubmit)
                .disabled(!isEnabled)
            Group {
                if let error {
                    SessionsInlineError(error)
                } else {
                    Text(kind.help)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, SessionsSpacing.xs)
        }
        .sessionsAnimation(value: error)
        .onChange(of: error) { _, refusal in
            // The reason is read out, as the web's alert and Android's live
            // region say it: the shake and the buzz alone say only "no".
            guard let refusal else { return }
            AccessibilityNotification.Announcement(refusal).post()
        }
    }
}

/// The one big field: its label over the code in a monospaced face, capitals
/// on, no autocorrect. Focus lands in it as the sheet opens. A refusal turns
/// its border critical, shakes it once (not under Reduce Motion) and selects
/// what was typed, so typing replaces it. A gift card's has Paste inside its
/// trailing edge, as the code is usually copied from the email, and Scan
/// under it for the QR code on the card (``GiftCardScanSheet``).
struct CheckoutCodeField: View {
    let kind: CheckoutCodeKind
    @Binding var text: String
    let isError: Bool
    let onSubmit: () -> Void

    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    @State private var selection: TextSelection?
    @State private var shake: CGFloat = 0
    /// The Scan pill's sheet is up.
    @State private var scanning = false
    /// A code the scanner read, applied once its sheet has gone.
    @State private var scanned: String?
    /// "Type the code instead" closed the scanner: the field takes focus
    /// once its sheet has gone.
    @State private var typeInstead = false

    private var borderColor: Color {
        if isError { return Color.sessionsCriticalText }
        if focused { return brand.accentTextColor }
        return brand.surfacePrimaryBorder.opacity(0.6)
    }

    var body: some View {
        HStack(alignment: .center, spacing: kind == .giftCard ? SessionsSpacing.xs : SessionsSpacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.fieldLabel)
                    .font(SessionsTypography.caption.weight(.medium))
                    .foregroundStyle(isError ? Color.sessionsCriticalText : Color.sessionsSubduedText)
                    .accessibilityHidden(true)
                // The label above names the field, so no placeholder repeats it.
                TextField(kind.fieldLabel, text: $text, selection: $selection, prompt: Text(verbatim: ""))
                    .font(kind == .discount ? SessionsTypography.codeEntry : SessionsTypography.codeEntryCompact)
                    // A gift card's code runs to 19 characters beside
                    // Paste and Scan: set closer, it fits on a phone.
                    .kerning(kind == .discount ? 1.4 : 0)
                    .foregroundStyle(brand.surfacePrimaryText)
                    .tint(brand.accentTextColor)
                    .focused($focused)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.characters)
                    .keyboardType(.asciiCapable)
                    .textContentType(nil)
                    #endif
                    .submitLabel(.done)
                    .onSubmit(onSubmit)
            }
            if kind == .giftCard {
                // Icon-only and side by side, so a whole 19-character code
                // still fits beside them.
                HStack(spacing: SessionsSpacing.xs) {
                    PasteButton(payloadType: String.self) { strings in
                        guard let pasted = strings.first?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
                        // A copied gift card link pastes as its code, as a
                        // scan of it would.
                        let code = GiftCardScan.code(from: pasted)?.code ?? pasted
                        Task { @MainActor in text = code }
                    }
                    // The system draws Paste (a 41×34pt capsule, whatever
                    // size is asked for); Scan is drawn to match it.
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.capsule)
                    .tint(brand.accentColor)
                    #if canImport(UIKit)
                    // The card's QR code, or its email's: an app that can't
                    // ask for the camera (no usage description, as a
                    // business's own app through Sessions Kit may be) has
                    // no Scan, since asking would crash it.
                    if QRCameraAccess.isDeclared {
                        Button {
                            scanning = true
                        } label: {
                            Image(systemName: "qrcode.viewfinder")
                                .font(SessionsTypography.rowTitle.weight(.medium))
                                .foregroundStyle(brand.accentTextColor)
                                .frame(width: 41, height: 34)
                                .background(brand.accentColor.opacity(0.15), in: Capsule())
                                // The capsule stays small; its target reaches 44pt.
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        // Its target runs into the field's edge, not the code's room.
                        .padding(.vertical, -5)
                        .padding(.trailing, -3)
                        .accessibilityLabel(L10n.string("codes.scan", table: .codes))
                    }
                    #endif
                }
            }
        }
        .padding(.leading, SessionsSpacing.lg)
        // Paste and Scan sit nearer the edge than text would.
        .padding(.trailing, kind == .giftCard ? SessionsSpacing.sm : SessionsSpacing.lg)
        .padding(.vertical, SessionsSpacing.md)
        .background(brand.surfacePrimaryBackground, in: RoundedRectangle(cornerRadius: brand.radii.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: brand.radii.md, style: .continuous)
                .strokeBorder(borderColor, lineWidth: 1.5)
        )
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .modifier(ShakeEffect(travel: shake))
        .sessionsAnimation(value: isError)
        .sessionsAnimation(value: focused)
        .onChange(of: isError) { _, refused in
            guard refused else { return }
            Haptics.notify(.error)
            focused = true
            if !reduceMotion {
                // Up by one, so a second refusal shakes again.
                withAnimation(.linear(duration: 0.42)) { shake += 1 }
            }
            // What was typed stays, selected, so the next keystroke replaces
            // it. The field was disabled while the code was checked, which
            // gave up first responder, and taking it back puts the caret at
            // the end: so select once focus has landed, and again a beat
            // later in case it landed after the first try. Never over
            // something typed since.
            let refused = text
            Task { @MainActor in
                for delay in [80, 320] {
                    try? await Task.sleep(for: .milliseconds(delay))
                    guard text == refused, !refused.isEmpty else { return }
                    // Asked for while the field was still disabled, focus
                    // doesn't come back on its own: ask again now it's enabled.
                    focused = true
                    selection = TextSelection(range: text.startIndex..<text.endIndex)
                    #if canImport(UIKit)
                    // A selection set through the binding isn't always
                    // painted once focus comes back; Select All on the
                    // first responder (this field) always is.
                    UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil)
                    #endif
                }
            }
        }
        #if canImport(UIKit)
        // A scanned code fills the field and applies, as the checkmark
        // would — once the scanner is down, so a sheet that closes on
        // success isn't closing under it.
        .sheet(isPresented: $scanning, onDismiss: {
            if typeInstead {
                typeInstead = false
                // Focus may still read true from before the sheet took
                // the keyboard: drop it and take it back, so it lands.
                focused = false
                Task { @MainActor in
                    await Task.yield()
                    focused = true
                }
            }
            guard let code = scanned else { return }
            scanned = nil
            text = code
            Task { @MainActor in
                // A turn for the binding's owner to see the new code.
                await Task.yield()
                onSubmit()
            }
        }) {
            GiftCardScanSheet(onCode: { scanned = $0 }, onTypeInstead: { typeInstead = true })
        }
        #endif
        .onChange(of: text) { _, typed in
            // Codes are matched without case: show them as the card and
            // the poster print them, whatever the keyboard sent.
            let upper = typed.uppercased()
            if upper != typed { text = upper }
        }
        .task {
            // A beat for the sheet to rise, or the keyboard fights it.
            try? await Task.sleep(for: .milliseconds(320))
            focused = true
        }
    }
}

// MARK: - Heroes

/// The discount sheet's picture: a ticket stub on the accent's wash, turned
/// a little — a "%" in its stub past a dashed perforation with a notch at
/// each end, and two lines of print beside it. Decorative.
struct DiscountTicketIllustration: View {
    @Environment(\.brandTheme) private var brand

    var body: some View {
        let ticket = TicketShape(stubWidth: 52, notch: 6, cornerRadius: brand.radii.sm)
        ZStack {
            HStack(spacing: 0) {
                Text(verbatim: "%")
                    .font(SessionsTypography.sectionTitle.weight(.bold))
                    .foregroundStyle(brand.accentTextColor)
                    .frame(width: 52)
                VStack(alignment: .leading, spacing: 6) {
                    Capsule().fill(brand.accentColor.opacity(0.5)).frame(width: 72, height: 6)
                    Capsule().fill(brand.surfacePrimaryBorder).frame(width: 90, height: 6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, SessionsSpacing.md)
            }
            .frame(width: 168, height: 64)
            .background(brand.surfacePrimaryBackground, in: ticket)
            .overlay(alignment: .leading) {
                Line()
                    .stroke(brand.surfacePrimaryBorder, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .frame(width: 1, height: 44)
                    .offset(x: 52)
            }
            .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
            .rotationEffect(.degrees(-4))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 96)
        .background(
            brand.accentColor.opacity(0.12),
            in: RoundedRectangle(cornerRadius: brand.radii.lg, style: .continuous)
        )
        .accessibilityHidden(true)
    }

    /// A rounded ticket with a half-round notch cut from its top and bottom
    /// edges where the stub's perforation runs.
    private struct TicketShape: Shape {
        let stubWidth: CGFloat
        let notch: CGFloat
        let cornerRadius: CGFloat

        func path(in rect: CGRect) -> Path {
            var shape = Path(roundedRect: rect, cornerRadius: cornerRadius, style: .continuous)
            let top = Path(ellipseIn: CGRect(x: rect.minX + stubWidth - notch, y: rect.minY - notch, width: notch * 2, height: notch * 2))
            let bottom = Path(ellipseIn: CGRect(x: rect.minX + stubWidth - notch, y: rect.maxY - notch, width: notch * 2, height: notch * 2))
            shape = shape.subtracting(top).subtracting(bottom)
            return shape
        }
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.midX, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            }
        }
    }
}

/// The gift card sheet's picture: the business's own gift card, drawn as the
/// web's shop draws it in its surface-dominant blend, with the code filling
/// in along its foot as it is typed (``GiftCardCodeCard``). Decorative: the field is what VoiceOver
/// reads.
public struct GiftCardCodeFace: View {
    let code: String
    let issuer: ProductCardIssuer?

    @Environment(\.productCardIssuer) private var appIssuer

    public init(code: String, issuer: ProductCardIssuer? = nil) {
        self.code = code
        self.issuer = issuer
    }

    public var body: some View {
        GiftCardCodeCard(code: code, kindLabel: CheckoutCodeKind.giftCard.name, issuer: issuer ?? appIssuer)
            .frame(maxWidth: 320)
            // The web card's resting depth: a tight contact shadow and a
            // soft drop that seats it on the sheet.
            .shadow(color: .black.opacity(0.16), radius: 1, y: 1)
            .shadow(color: .black.opacity(0.22), radius: 12, y: 8)
            .frame(maxWidth: .infinity)
    }
}

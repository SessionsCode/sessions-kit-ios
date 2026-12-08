import Foundation
import Observation
import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// A product's `purchasePageBlocks { id kind order required config }` node.
public struct PurchaseBlockData: Decodable, Sendable, Hashable {
    public let id: ID
    public let kind: String
    public let order: Int
    public let required: Bool
    public let config: String

    public init(id: ID, kind: String, order: Int, required: Bool, config: String) {
        self.id = id
        self.kind = kind
        self.order = order
        self.required = required
        self.config = config
    }
}

/// One purchase-page block, read the way the web's `PurchaseBlocksModel.load`
/// reads it.
public struct PurchaseBlock: Identifiable, Sendable, Hashable {
    public enum Kind: String, Sendable, Hashable {
        case richText, contract, signature, acknowledgement, formField, recurringSummary, emailMarketing
    }

    /// A `formField` choice, which makes the field a dropdown.
    public struct Option: Sendable, Hashable, Identifiable {
        public let value: String
        public let label: String
        public var id: String { value }
    }

    public let id: ID
    public let kind: Kind
    public let order: Int
    public let required: Bool
    /// Markdown body for `richText` / `contract`.
    public let body: String
    /// Single-line label for `acknowledgement` / `formField` / `signature`.
    public let label: String
    /// A `formField`'s fixed choices; empty for a free-text field.
    public let options: [Option]
    /// Per-block descriptor for the `emailMarketing` opt-in.
    public let descriptor: String
    /// A membership's default billing-consent acknowledgement: the buyer's yes
    /// to its renewals. A business's own acknowledgement isn't.
    public let isRenewalConsent: Bool

    public init(data: PurchaseBlockData) {
        self.init(data: data, minimumTerm: nil)
    }

    /// `minimumTerm` is a membership's minimum commitment, already worded
    /// ("4 months"), or nil when it has none: the default contract and
    /// acknowledgements then name it rather than promising the buyer can
    /// cancel anytime.
    public init(data: PurchaseBlockData, minimumTerm: String?) {
        self.id = data.id
        // The web normalizes an unknown kind to `richText`.
        self.kind = Kind(rawValue: data.kind) ?? .richText
        self.order = data.order
        self.required = data.required
        let config = Self.parseConfig(data.config)
        // Default blocks carry a translation key so the seeded copy renders
        // in the buyer's language; a block the business edited carries
        // literal text, which wins. (The server serves migration 0083's
        // literal defaults as their key or its own wording —
        // `purchasePageBlocksToGraphQL`.)
        let markdownKey = config["markdownKey"] as? String
        let labelKey = config["labelKey"] as? String
        self.body = markdownKey.flatMap { Self.translate($0, minimumTerm: minimumTerm) }
            ?? (config["markdown"] as? String) ?? ""
        self.label = labelKey.flatMap { Self.translate($0, minimumTerm: minimumTerm) }
            ?? (config["label"] as? String) ?? ""
        self.descriptor = config["descriptor"] as? String ?? ""
        self.isRenewalConsent = config["labelKey"] as? String
            == "pages.businessPublic.products.modal.blocks.membershipBillingConsentDefault"
        self.options = (config["options"] as? [[String: Any]] ?? []).compactMap { entry in
            guard let value = entry["value"] as? String, !value.isEmpty,
                  let label = entry["label"] as? String, !label.isEmpty else { return nil }
            return Option(value: value, label: label)
        }
    }

    private static let contractKey = "pages.businessPublic.products.modal.blocks.membershipContractDefault"
    private static let billingConsentKey = "pages.businessPublic.products.modal.blocks.membershipBillingConsentDefault"

    /// The default-copy keys the server seeds on a new membership
    /// (`defaultMembershipBlocks` in `resolvers/products.ts`).
    private static func translate(_ key: String, minimumTerm: String?) -> String? {
        switch key {
        case contractKey:
            return minimumTerm.map { L10n.string("purchaseBlocks.membershipContractDefaultWithMinimum \($0)") }
                ?? L10n.string("purchaseBlocks.membershipContractDefault")
        case billingConsentKey:
            return billingConsentDefault(minimumTerm: minimumTerm)
        default:
            return nil
        }
    }

    /// The default renewal consent: "I authorize recurring charges … and I
    /// understand I can cancel anytime", or — with a minimum commitment —
    /// "… I commit to at least 4 months, then can cancel anytime".
    public static func billingConsentDefault(minimumTerm: String?) -> String {
        minimumTerm.map { L10n.string("purchaseBlocks.membershipBillingConsentDefaultWithMinimum \($0)") }
            ?? L10n.string("purchaseBlocks.membershipBillingConsentDefault")
    }

    private static func parseConfig(_ raw: String) -> [String: Any] {
        guard let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return object
    }
}

/// One `PurchaseBlockResponseInput`: what the web's `responsesForSubmit()`
/// produces for a block.
public struct PurchaseBlockResponse: Sendable, Hashable {
    public let blockId: String
    public let kind: String
    public let payload: String
}

/// The buyer's in-progress answers to a product's purchase-page blocks. Gates
/// the buy button on the required ones, and turns the answers into the
/// checkout's `formData` exactly as the web does.
@MainActor
@Observable
public final class PurchaseBlockResponses {
    private let allBlocks: [PurchaseBlock]
    /// Whether what is being bought renews. False for a membership bought as
    /// a gift — one prepaid period — and then the blocks that only speak to
    /// renewals (the renewal summary, the default billing consent) are left
    /// out, as on the web: there is nothing to consent to.
    public var renews = true
    public var checked: [ID: Bool] = [:]
    public var text: [ID: String] = [:]
    /// A drawn signature's strokes, normalised to 0…1.
    public var strokes: [ID: [[CGPoint]]] = [:]

    public init(blocks: [PurchaseBlock]) {
        self.allBlocks = blocks.sorted { $0.order < $1.order }
    }

    public var blocks: [PurchaseBlock] {
        renews ? allBlocks : allBlocks.filter { $0.kind != .recurringSummary && !$0.isRenewalConsent }
    }

    public var isEmpty: Bool { blocks.isEmpty }

    /// Whether the blocks ask for the buyer's yes to a membership's renewals:
    /// its default billing-consent acknowledgement, required. Only that one
    /// stands in for the sheet's own consent toggle, as on the web.
    public var carriesRenewalConsent: Bool {
        blocks.contains { $0.kind == .acknowledgement && $0.required && $0.isRenewalConsent }
    }

    public var allRequiredSatisfied: Bool {
        blocks.allSatisfy { !$0.required || isSatisfied($0) }
    }

    public func isSatisfied(_ block: PurchaseBlock) -> Bool {
        switch block.kind {
        case .contract, .acknowledgement:
            return checked[block.id] == true
        case .signature:
            return !(strokes[block.id] ?? []).isEmpty
        case .formField:
            return !(text[block.id] ?? "").trimmingCharacters(in: .whitespaces).isEmpty
        case .richText, .recurringSummary, .emailMarketing:
            return true
        }
    }

    /// The payloads the web's `responsesForSubmit()` builds, field for field.
    public func responses(now: Date = .now) -> [PurchaseBlockResponse] {
        let at = Self.isoTimestamp(now)
        var out: [PurchaseBlockResponse] = []
        for block in blocks {
            let id = block.id.rawValue
            switch block.kind {
            case .contract where checked[block.id] == true:
                out.append(.init(blockId: id, kind: "contract", payload: Self.json([
                    "acceptedText": block.body,
                    "acceptedAt": at,
                ])))
            case .acknowledgement where checked[block.id] == true:
                var object: [String: Any] = ["acknowledged": true, "acknowledgedAt": at]
                if !block.label.isEmpty { object["label"] = block.label }
                out.append(.init(blockId: id, kind: "acknowledgement", payload: Self.json(object)))
            case .signature:
                if let dataURL = SignaturePad.dataURL(strokes: strokes[block.id] ?? []) {
                    out.append(.init(blockId: id, kind: "signature", payload: Self.json([
                        "signatureDataUrl": dataURL,
                        "signedAt": at,
                    ])))
                }
            case .formField:
                let value = text[block.id] ?? ""
                if !value.trimmingCharacters(in: .whitespaces).isEmpty {
                    out.append(.init(blockId: id, kind: "formField", payload: Self.json(["value": value])))
                }
            default:
                break
            }
        }
        return out
    }

    /// Whether the buyer ticked an `emailMarketing` opt-in.
    public var emailMarketingConsent: Bool {
        blocks.contains { $0.kind == .emailMarketing && checked[$0.id] == true }
    }

    /// The answers as checkout `formData`, keyed as the web's
    /// `PublicPurchaseModel` keys them, or nil when there are none. Carried on
    /// the order so they are written with it, for a guest and a member alike.
    func formData(now: Date = .now) -> [RegistrationDataInput]? {
        var entries = responses(now: now).map {
            RegistrationDataInput(key: "website.sessions.purchaseBlock.\($0.kind).\($0.blockId)", value: $0.payload)
        }
        if emailMarketingConsent {
            entries.append(RegistrationDataInput(key: "website.sessions.emailMarketingConsent", value: "true"))
        }
        return entries.isEmpty ? nil : entries
    }

    /// `new Date().toISOString()`: UTC, milliseconds, `Z`.
    static func isoTimestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: date)
    }

    /// `JSON.stringify` of a flat object. Key order doesn't matter to the
    /// server, which parses the payload; `/` stays unescaped as in JS.
    static func json(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]),
              let string = String(data: data, encoding: .utf8) else { return "{}" }
        return string
    }
}

/// Renders a product's purchase-page blocks — rich text, contracts,
/// acknowledgements, a drawn signature, form fields and dropdowns, the email
/// opt-in — bound to a `PurchaseBlockResponses`.
public struct PurchaseBlocksView: View {
    @Bindable var responses: PurchaseBlockResponses
    /// For the email opt-in's "Email me news from {business}".
    let businessName: String
    @Environment(\.brandTheme) private var brand

    public init(responses: PurchaseBlockResponses, businessName: String) {
        self.responses = responses
        self.businessName = businessName
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
            ForEach(responses.blocks) { block in
                blockView(block)
            }
        }
    }

    @ViewBuilder
    private func blockView(_ block: PurchaseBlock) -> some View {
        switch block.kind {
        case .richText:
            markdown(block.body)
        case .contract:
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                markdown(block.body)
                toggle(block, label: L10n.string("purchaseBlocks.contractAccept"))
            }
        case .acknowledgement:
            toggle(block, label: block.label.isEmpty ? L10n.string("purchaseBlocks.acknowledgeFallback") : block.label)
        case .signature:
            signature(block)
        case .formField:
            formField(block)
        case .emailMarketing:
            Toggle(isOn: checkedBinding(block)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(format: L10n.string("registration.marketing.optIn %@"), businessName))
                        .font(SessionsTypography.rowTitle)
                    if !block.descriptor.isEmpty {
                        Text(block.descriptor)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                }
            }
        case .recurringSummary:
            // Folded into the recurring-charge disclosure by the pay button,
            // as on the web; older memberships may still carry one.
            EmptyView()
        }
    }

    private func signature(_ block: PurchaseBlock) -> some View {
        let strokes = Binding(
            get: { responses.strokes[block.id] ?? [] },
            set: { responses.strokes[block.id] = $0 }
        )
        return VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            Text(label(block.label.isEmpty ? L10n.string("purchaseBlocks.signatureLabel") : block.label, required: block.required))
                .font(SessionsTypography.rowTitleStrong)
            SignaturePad(strokes: strokes)
                .frame(height: 160)
        }
    }

    @ViewBuilder
    private func formField(_ block: PurchaseBlock) -> some View {
        let title = block.label.isEmpty ? L10n.string("purchaseBlocks.formFieldFallback") : block.label
        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
            Text(label(title, required: block.required))
                .font(SessionsTypography.rowTitle)
            if block.options.isEmpty {
                TextField(title, text: textBinding(block))
                    .textFieldStyle(.roundedBorder)
            } else {
                Picker(title, selection: textBinding(block)) {
                    Text(L10n.string("purchaseBlocks.choose")).tag("")
                    ForEach(block.options) { option in
                        Text(option.label).tag(option.value)
                    }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func label(_ text: String, required: Bool) -> String {
        required ? "\(text) *" : text
    }

    /// Headings, lists and quotes as blocks, emphasis and links inline — the
    /// web's `Markdown` in `PurchaseBlocks`, so a contract's "## Studio rules"
    /// reads as a heading rather than its hashes.
    private func markdown(_ body: String) -> some View {
        MarkdownBlocksView(markdown: body, scale: .inline)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func toggle(_ block: PurchaseBlock, label text: String) -> some View {
        Toggle(isOn: checkedBinding(block)) {
            Text(label(text, required: block.required))
                .font(SessionsTypography.rowSubtitle)
        }
        .tint(brand.accentTextColor)
    }

    private func checkedBinding(_ block: PurchaseBlock) -> Binding<Bool> {
        Binding(
            get: { responses.checked[block.id] ?? false },
            set: { responses.checked[block.id] = $0 }
        )
    }

    private func textBinding(_ block: PurchaseBlock) -> Binding<String> {
        Binding(
            get: { responses.text[block.id] ?? "" },
            set: { responses.text[block.id] = $0 }
        )
    }
}

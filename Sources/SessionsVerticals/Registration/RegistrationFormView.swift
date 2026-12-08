import SwiftUI
import SessionsDesignSystem
#if canImport(AppKit) && !canImport(UIKit)
import AppKit
#endif

/// Renders a `RegistrationForm` — every block kind the web registration sheets
/// render, in the operator's order, filtered to the registration type.
public struct RegistrationFormView: View {
    @Bindable var form: RegistrationForm
    /// Business name for the email-marketing disclosure.
    let businessName: String

    @State private var reviewingContract: RegistrationFormBlock?
    @Environment(\.brandTheme) private var brand

    public init(form: RegistrationForm, businessName: String) {
        self.form = form
        self.businessName = businessName
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
            ForEach(form.visibleBlocks) { block in
                blockView(block)
            }
        }
        .sheet(item: $reviewingContract) { block in
            ContractReviewSheet(block: block, form: form)
                .brandedSheet(brand)
        }
    }

    @ViewBuilder
    private func blockView(_ block: RegistrationFormBlock) -> some View {
        switch block.kind {
        case .sectionHeader(let title, let subtitle):
            SectionHeader(title, subtitle: subtitle)
                .padding(.top, SessionsSpacing.sm)

        case .text(let key, let label, let placeholder, let inputType, let required):
            field(label: label, required: required, helper: block.helperText) {
                let binding = Binding(get: { form.answer(key) }, set: { form.setAnswer($0, for: key) })
                if inputType == "textarea" {
                    TextField(placeholder ?? "", text: binding, axis: .vertical)
                        .lineLimit(3...8)
                        .textFieldStyle(.roundedBorder)
                } else {
                    TextField(placeholder ?? "", text: binding)
                        .textFieldStyle(.roundedBorder)
                        #if os(iOS)
                        .keyboardType(keyboard(for: inputType))
                        .textInputAutocapitalization(inputType == "email" ? .never : .sentences)
                        #endif
                        .autocorrectionDisabled(inputType == "email")
                }
            }

        case .select(let key, let label, let options, let required):
            field(label: label, required: required, helper: block.helperText) {
                Picker(label, selection: Binding(
                    get: { form.answer(key) },
                    set: { form.setAnswer($0, for: key) }
                )) {
                    Text(L10n.string("registration.select.placeholder")).tag("")
                    ForEach(options) { option in
                        Text(option.label).tag(option.value)
                    }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

        case .acknowledgement(let key, let prompt, let label, let required):
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                Text(prompt).font(SessionsTypography.rowSubtitle)
                Toggle(isOn: Binding(
                    get: { form.isAcknowledged(key) },
                    set: { form.setAcknowledged($0, for: key) }
                )) {
                    Text(required ? "\(label) *" : label)
                        .font(SessionsTypography.rowTitle)
                }
                helper(block.helperText)
            }

        case .contract(let title, _, let signatureRequired):
            let accepted = form.isAccepted(contract: block.index)
            Button {
                reviewingContract = block
            } label: {
                HStack(spacing: SessionsSpacing.md) {
                    Image(systemName: accepted ? "checkmark.seal.fill" : "doc.text")
                        .font(.title3)
                        .foregroundStyle(accepted ? Color.sessionsPositiveText : Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title ?? L10n.string("registration.contract.title"))
                            .font(SessionsTypography.rowTitleStrong)
                            .foregroundStyle(.primary)
                        Text(accepted
                            ? L10n.string("registration.contract.signed")
                            : signatureRequired
                                ? L10n.string("registration.contract.reviewAndSign")
                                : L10n.string("registration.contract.review"))
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                .sessionsCardSurface(padding: SessionsSpacing.md, cornerRadius: \.md)
            }
            .buttonStyle(.plain)

        case .emailMarketing(let descriptor):
            Toggle(isOn: $form.emailMarketingConsent) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(format: L10n.string("registration.marketing.optIn %@"), businessName))
                        .font(SessionsTypography.rowTitle)
                    if let descriptor, !descriptor.isEmpty {
                        Text(descriptor)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                }
            }
        }
    }

    private func field<Content: View>(
        label: String,
        required: Bool,
        helper text: String?,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
            Text(required ? "\(label) *" : label)
                .font(SessionsTypography.rowTitle)
            content()
            helper(text)
        }
    }

    @ViewBuilder
    private func helper(_ text: String?) -> some View {
        if let text, !text.isEmpty {
            Text(text)
                .font(SessionsTypography.caption)
                .foregroundStyle(Color.sessionsSubduedText)
        }
    }

    #if os(iOS)
    private func keyboard(for inputType: String) -> UIKeyboardType {
        switch inputType {
        case "email": return .emailAddress
        case "tel": return .phonePad
        case "number": return .numberPad
        default: return .default
        }
    }
    #endif
}

/// The contract text, an agree action and — when the contract asks for one —
/// a signature pad.
struct ContractReviewSheet: View {
    let block: RegistrationFormBlock
    let form: RegistrationForm

    @Environment(\.dismiss) private var dismiss
    @State private var strokes: [[CGPoint]] = []

    @Environment(\.brandTheme) private var brand

    var body: some View {
        if case .contract(let title, let content, let signatureRequired) = block.kind {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                        // Markdown, as the web's contract review renders it.
                        MarkdownBlocksView(markdown: content, scale: .document)
                            .textSelection(.enabled)
                        if signatureRequired {
                            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                                Text(L10n.string("registration.contract.signBelow"))
                                    .font(SessionsTypography.rowTitleStrong)
                                SignaturePad(strokes: $strokes)
                                    .frame(height: 180)
                            }
                        }
                    }
                    .padding()
                }
                .brandedSheetSurface(brand)
                .navigationTitle(title ?? L10n.string("registration.contract.title"))
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                // Solid, so the contract scrolls beneath the bar rather than
                // reading through the floating Cancel.
                .toolbarBackground(brand.surfaceSecondaryBackground, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.string("common.cancel")) { dismiss() }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    Button {
                        let signature = signatureRequired ? SignaturePad.dataURL(strokes: strokes) : nil
                        form.accept(contract: block.index, signature: signature)
                        dismiss()
                    } label: {
                        Text(L10n.string("registration.contract.agree"))
                    }
                    .buttonStyle(.sessions(.primary))
                    .disabled(signatureRequired && strokes.isEmpty)
                    .padding()
                    .background(.bar)
                }
            }
        }
    }
}

/// A finger-drawn signature. `dataURL(strokes:)` renders what was drawn to the
/// `data:image/png;base64,…` string the web's signature pad submits.
struct SignaturePad: View {
    @Environment(\.brandTheme) private var brand
    @Binding var strokes: [[CGPoint]]
    @State private var isDrawing = false
    static let canvasSize = CGSize(width: 600, height: 200)

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                RoundedRectangle(cornerRadius: brand.radii.md, style: .continuous)
                    .fill(Color.sessionsSecondaryBackground)
                RoundedRectangle(cornerRadius: brand.radii.md, style: .continuous)
                    .stroke(Color.sessionsSeparator, style: StrokeStyle(lineWidth: 1, dash: [4]))
                Self.path(strokes: strokes, scale: geometry.size)
                    .stroke(Color.primary, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            .contentShape(Rectangle())
            #if canImport(UIKit)
            // A UIKit recognizer rather than a `DragGesture`, which inside a
            // scroll view takes every touch that lands on the pad: this one
            // gives a quick vertical start back to the scroll view, so the
            // sheet scrolls past the pad, and draws a sideways stroke, a held
            // finger's, or a tap's dot.
            .gesture(SignatureStrokeGesture(
                began: { begin(at: normalized($0, in: geometry.size)) },
                moved: { extend(to: normalized($0, in: geometry.size)) },
                ended: { isDrawing = false }
            ))
            #else
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let point = normalized(value.location, in: geometry.size)
                        if isDrawing { extend(to: point) } else { begin(at: point) }
                    }
                    .onEnded { _ in isDrawing = false }
            )
            #endif
        }
        // Clear sits inset in the pad's top corner and fades in once
        // there's something to clear — the web's SignaturePad.
        .overlay(alignment: .topTrailing) {
            Button(L10n.string("registration.contract.clear")) {
                strokes = []
            }
            .font(SessionsTypography.caption.weight(.semibold))
            // The business's accent, not the app's: Go's own tint is
            // Sessions purple, which a sheet would otherwise fall back to.
            .foregroundStyle(brand.accentTextColor)
            .padding(.horizontal, SessionsSpacing.sm)
            .padding(.vertical, SessionsSpacing.xs)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: brand.radii.button, style: .continuous))
            .padding(SessionsSpacing.xs)
            .opacity(strokes.isEmpty ? 0 : 1)
            .allowsHitTesting(!strokes.isEmpty)
            .accessibilityHidden(strokes.isEmpty)
            .animation(.easeInOut(duration: 0.2), value: strokes.isEmpty)
        }
        .accessibilityLabel(L10n.string("registration.contract.signBelow"))
    }

    /// Stored normalised (0…1) so the render at export doesn't depend on the
    /// on-screen size.
    private func normalized(_ location: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(
            x: min(max(location.x / max(size.width, 1), 0), 1),
            y: min(max(location.y / max(size.height, 1), 0), 1)
        )
    }

    private func begin(at point: CGPoint) {
        isDrawing = true
        strokes.append([point])
    }

    private func extend(to point: CGPoint) {
        guard isDrawing, !strokes.isEmpty else { return begin(at: point) }
        strokes[strokes.count - 1].append(point)
    }

    static func path(strokes: [[CGPoint]], scale size: CGSize) -> Path {
        var path = Path()
        for stroke in strokes {
            guard let first = stroke.first else { continue }
            path.move(to: CGPoint(x: first.x * size.width, y: first.y * size.height))
            if stroke.count == 1 {
                path.addLine(to: CGPoint(x: first.x * size.width + 0.5, y: first.y * size.height))
            }
            for point in stroke.dropFirst() {
                path.addLine(to: CGPoint(x: point.x * size.width, y: point.y * size.height))
            }
        }
        return path
    }

    @MainActor
    static func dataURL(strokes: [[CGPoint]]) -> String? {
        guard !strokes.isEmpty else { return nil }
        // The exported signature is a document, not UI: black ink on paper
        // whatever the app's scheme or brand, so it reads on the signed
        // contract and the admin's PDF. The on-screen pad above follows the
        // theme.
        let renderer = ImageRenderer(
            content: path(strokes: strokes, scale: canvasSize)
                .stroke(Color.black, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                .frame(width: canvasSize.width, height: canvasSize.height)
                .background(Color.white)
        )
        #if canImport(UIKit)
        guard let data = renderer.uiImage?.pngData() else { return nil }
        #else
        guard let cgImage = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:])
        else { return nil }
        #endif
        return "data:image/png;base64," + data.base64EncodedString()
    }
}

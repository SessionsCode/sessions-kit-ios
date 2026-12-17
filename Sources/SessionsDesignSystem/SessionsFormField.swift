import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

/// A labelled text field inside a ``SessionsFieldGroup``.
///
/// The label stays on the row rather than standing in as a placeholder, so it
/// is still readable once the field has a value — a placeholder-only field
/// turns into an unlabelled box the moment someone types in it, which is
/// exactly when they most want to check what they put where. This mirrors the
/// inline-label `TextField` the web checkout uses.
public struct SessionsField: Identifiable {
    /// What the field collects, which decides autofill, keyboard, and
    /// capitalization together — the three always move as one, and letting
    /// them drift apart is how a form ends up autocapitalizing an email.
    public enum Kind: Sendable {
        case name
        case email
        case plain
        case code
    }

    public let id: String
    let label: String
    let placeholder: String?
    let kind: Kind
    let text: Binding<String>
    /// Draws the field as refused — a critical outline, and VoiceOver hears
    /// it as invalid — while the message under the group says why.
    let isInvalid: Bool
    /// What the return key says and does on this field, for a one-field
    /// sheet whose return key should submit it. Nil keeps the group's
    /// next / done chain.
    let submit: (label: SubmitLabel, action: () -> Void)?

    public init(
        id: String? = nil,
        label: String,
        placeholder: String? = nil,
        kind: Kind = .plain,
        text: Binding<String>,
        isInvalid: Bool = false,
        submit: (label: SubmitLabel, action: () -> Void)? = nil
    ) {
        self.id = id ?? label
        self.label = label
        self.placeholder = placeholder
        self.kind = kind
        self.text = text
        self.isInvalid = isInvalid
        self.submit = submit
    }
}

/// Stacks ``SessionsField``s into one inset-grouped block: a single card
/// surface, hairlines between rows, and a shared label column sized to the
/// longest label so every value starts at the same x.
///
/// The group also chains the keyboard's return key through its fields — `next`
/// down the stack, `done` on the last — which a set of loose `TextField`s
/// cannot do, because no one of them knows what follows it.
public struct SessionsFieldGroup: View {
    @Environment(\.brandTheme) private var brand
    @FocusState private var focused: String?
    @State private var labelWidth: CGFloat = 0

    private let fields: [SessionsField]
    /// Called with a field's id as focus leaves it, so a missing or mistyped
    /// value can say so once the buyer has left the field, never while they
    /// type.
    private let onLeave: ((String) -> Void)?

    public init(_ fields: [SessionsField], onLeave: ((String) -> Void)? = nil) {
        self.fields = fields
        self.onLeave = onLeave
    }

    public var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(fields.enumerated()), id: \.element.id) { index, field in
                row(field, isLast: index == fields.count - 1)
                if index < fields.count - 1 {
                    Divider().padding(.leading, SessionsSpacing.md)
                }
            }
        }
        .onPreferenceChange(LabelWidthKey.self) { width in
            labelWidth = width
        }
        .onChange(of: focused) { left, _ in
            if let left { onLeave?(left) }
        }
        // The brand's field radius, which defaults to the card radius so a
        // form block and the summary card above it read as one family.
        .sessionsCardSurface(padding: 0, cornerRadius: \.field)
        .overlay {
            if fields.contains(where: \.isInvalid) {
                RoundedRectangle(cornerRadius: brand.radii.field, style: .continuous)
                    .strokeBorder(Color.sessionsCriticalText, lineWidth: 1.5)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            } else if focused != nil {
                // Typing: the whole block takes the accent's ring, as the
                // web's field does, and the focused row's label says which.
                // At rest every edge is the card's one hairline.
                RoundedRectangle(cornerRadius: brand.radii.field, style: .continuous)
                    .strokeBorder(brand.accentColor, lineWidth: 1.5)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .sessionsAnimation(SessionsMotion.swap, value: focused)
    }

    @ViewBuilder
    private func row(_ field: SessionsField, isLast: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.md) {
            Text(field.label)
                .font(SessionsTypography.rowSubtitle)
                .foregroundStyle(focused == field.id ? brand.accentTextColor : brand.surfacePrimaryTextSubdued)
                .lineLimit(1)
                .fixedSize()
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: LabelWidthKey.self, value: proxy.size.width)
                    }
                )
                // `nil` until the first measurement lands, so that one frame
                // reads as an ordinary HStack rather than a jump from zero.
                .frame(width: labelWidth > 0 ? labelWidth : nil, alignment: .leading)

            TextField(field.placeholder ?? "", text: field.text)
                .font(SessionsTypography.rowTitle)
                .foregroundStyle(brand.surfacePrimaryText)
                .textFieldStyle(.plain)
                .focused($focused, equals: field.id)
                .submitLabel(field.submit?.label ?? (isLast ? .done : .next))
                .onSubmit {
                    if let submit = field.submit { submit.action() } else { advance(from: field) }
                }
                .accessibilityLabel(field.label)
                .accessibilityValue(field.isInvalid
                    ? Text("\(field.text.wrappedValue), ") + Text("field.invalid", bundle: .module)
                    : Text(field.text.wrappedValue))
                .modifier(FieldKind(kind: field.kind))
        }
        .padding(.horizontal, SessionsSpacing.md)
        .padding(.vertical, SessionsSpacing.md)
        // The whole row is the target, not just the text itself: a tap in the
        // empty space to the right of a short value should still put the
        // cursor in that field.
        .contentShape(Rectangle())
        .onTapGesture { focused = field.id }
    }

    private func advance(from field: SessionsField) {
        guard
            let index = fields.firstIndex(where: { $0.id == field.id }),
            index + 1 < fields.count
        else {
            focused = nil
            return
        }
        focused = fields[index + 1].id
    }
}

/// Autofill, keyboard, and capitalization for a field's kind, in one place.
private struct FieldKind: ViewModifier {
    let kind: SessionsField.Kind

    func body(content: Content) -> some View {
        switch kind {
        case .name:
            content
                .textContentType(.name)
                #if os(iOS)
                .textInputAutocapitalization(.words)
                #endif
        case .email:
            content
                .textContentType(.emailAddress)
                #if os(iOS)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
        case .code:
            content
                #if os(iOS)
                .textInputAutocapitalization(.characters)
                #endif
                .autocorrectionDisabled()
        case .plain:
            content
        }
    }
}

public extension View {
    /// Dismisses the keyboard when someone taps the form outside a field.
    ///
    /// `scrollDismissesKeyboard` only fires on a drag, so on a short form —
    /// one that fits without scrolling, which a checkout usually does — it
    /// never fires at all, and the only way out of the keyboard is the return
    /// key. Tapping the background is what people try first.
    func dismissesKeyboardOnTap() -> some View {
        #if canImport(UIKit)
        return contentShape(Rectangle())
            .onTapGesture {
                UIApplication.shared.sendAction(
                    #selector(UIResponder.resignFirstResponder),
                    to: nil,
                    from: nil,
                    for: nil
                )
            }
        #else
        return self
        #endif
    }
}

private struct LabelWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// A titled section of a form: a subdued header, the content, and an optional
/// footer for the line that explains it.
///
/// The header is deliberately quieter than the sheet's own title. In a sheet
/// that is already named, a body-weight header on every section competes with
/// that title, and a screen where everything is emphasised has no hierarchy at
/// all.
public struct SessionsFormSection<Content: View>: View {
    private let title: String?
    private let footer: String?
    private let content: Content

    public init(
        _ title: String? = nil,
        footer: String? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            if let title {
                Text(title)
                    .font(SessionsTypography.caption)
                    .fontWeight(.medium)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .textCase(.uppercase)
                    .kerning(0.4)
                    .padding(.leading, SessionsSpacing.xs)
                    .accessibilityAddTraits(.isHeader)
            }
            content
            if let footer {
                Text(footer)
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .padding(.horizontal, SessionsSpacing.xs)
            }
        }
    }
}

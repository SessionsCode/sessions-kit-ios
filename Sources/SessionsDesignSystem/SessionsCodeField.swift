import SwiftUI

/// The six-box code entry every sign-in draws, the native twin of the web's
/// `AuthCodeInput`.
///
/// One real text field sits over the boxes, nearly invisible, rather than one
/// field per box. That is what keeps the things a code field must do working:
/// iOS's code autofill above the keyboard needs a single `.oneTimeCode` field,
/// the long-press Paste menu lands a whole code at once, delete walks back
/// naturally, and VoiceOver hears one "Code" field with its value rather than
/// six unlabelled ones.
public struct SessionsCodeField: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Binding private var text: String
    private let length: Int
    private let isError: Bool
    private let isDisabled: Bool
    private let autoFocus: Bool
    private let submitsWhenComplete: Bool
    private let onComplete: () -> Void

    @FocusState private var focused: Bool
    @State private var shake: CGFloat = 0

    /// - Parameter isError: The code was refused. Turning it on shakes the
    ///   row, buzzes, and clears the boxes so the next attempt starts clean.
    /// - Parameter submitsWhenComplete: What a full code does. On (the
    ///   default), it runs `onComplete`. Off, it waits for the step's own
    ///   button while something above that button is still on offer (a
    ///   sign-up's passkey card), and lets go of focus instead, so the
    ///   keyboard drops and the card and the button are in reach. The web's
    ///   `ConfirmationCodeField` `completion: 'wait'`.
    /// - Parameter onComplete: The last digit landed, typed or pasted.
    public init(
        text: Binding<String>,
        length: Int = 6,
        isError: Bool = false,
        isDisabled: Bool = false,
        autoFocus: Bool = true,
        submitsWhenComplete: Bool = true,
        onComplete: @escaping () -> Void = {}
    ) {
        self._text = text
        self.length = length
        self.isError = isError
        self.isDisabled = isDisabled
        self.autoFocus = autoFocus
        self.submitsWhenComplete = submitsWhenComplete
        self.onComplete = onComplete
    }

    public var body: some View {
        ZStack {
            boxes
            input
        }
        .modifier(ShakeEffect(travel: shake))
        .opacity(isDisabled ? 0.6 : 1)
        .sessionsAnimation(value: isDisabled)
        .onChange(of: isError) { _, refused in
            // Only a complete code can be refused; a failed resend also reports
            // here, and must leave half-typed digits alone.
            guard refused, text.count == length else { return }
            Haptics.notify(.error)
            text = ""
            focused = true
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 0.42)) { shake += 1 }
        }
        .task {
            guard autoFocus else { return }
            // A beat for the step's transition, or the keyboard fights it.
            try? await Task.sleep(for: .milliseconds(280))
            focused = true
        }
    }

    private var boxes: some View {
        HStack(spacing: SessionsSpacing.sm) {
            ForEach(0..<length, id: \.self) { index in
                CodeBox(
                    digit: digit(at: index),
                    isActive: focused && !isDisabled && index == min(text.count, length - 1),
                    isError: isError && text.isEmpty
                )
            }
        }
        .accessibilityHidden(true)
    }

    private var input: some View {
        TextField("", text: sanitized)
            // Not `.disabled`: that drops focus and takes the keyboard down
            // between the last digit and a refusal. `sanitized` ignores edits.
            .focused($focused)
            .textFieldStyle(.plain)
            .textContentType(.oneTimeCode)
            #if os(iOS)
            .keyboardType(.numberPad)
            #endif
            .autocorrectionDisabled()
            // Invisible but still hit-testable: a tap focuses it, a long press
            // offers Paste. Zero opacity would stop it taking touches.
            .foregroundStyle(.clear)
            .tint(.clear)
            .opacity(0.02)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .accessibilityLabel(L10n.string("signIn.code.label", table: .signIn))
            .accessibilityValue(text)
    }

    /// Whatever arrives — typed, autofilled, or pasted as "123 456" from an
    /// email — is reduced to its digits, up to the length.
    private var sanitized: Binding<String> {
        Binding(
            get: { text },
            set: { raw in
                guard !isDisabled else { return }
                let next = Self.digits(in: raw, limit: length)
                guard next != text else { return }
                let completed = next.count == length && text.count < length
                if next.count > text.count { Haptics.selection() }
                text = next
                guard completed else { return }
                if submitsWhenComplete {
                    onComplete()
                } else {
                    focused = false
                }
            }
        )
    }

    /// The digits in a pasted or typed string, up to `limit`. Internal for its
    /// test: a code arrives wrapped in spaces, dashes and sentences.
    nonisolated static func digits(in raw: String, limit: Int) -> String {
        String(raw.filter { $0.isASCII && $0.isNumber }.prefix(limit))
    }

    private func digit(at index: Int) -> String? {
        guard index < text.count else { return nil }
        return String(text[text.index(text.startIndex, offsetBy: index)])
    }
}

/// One box: empty, waiting with a caret, filled, or refused.
private struct CodeBox: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let digit: String?
    let isActive: Bool
    let isError: Bool

    @State private var caretOn = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: min(brand.radii.field, 14), style: .continuous)
        ZStack {
            if let digit {
                Text(digit)
                    .font(SessionsTypography.codeDigit)
                    .foregroundStyle(brand.surfacePrimaryText)
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
            } else if isActive {
                Capsule()
                    .fill(brand.accentTextColor)
                    .frame(width: 2, height: 26)
                    .opacity(caretOn ? 1 : 0.15)
                    .task {
                        guard !reduceMotion else { return }
                        withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
                            caretOn = false
                        }
                    }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 60)
        .background(brand.signInControlFill, in: shape)
        .overlay {
            shape.strokeBorder(borderColor, lineWidth: isActive || isError ? 1.5 : 1)
        }
        .shadow(color: isActive ? brand.accentColor.opacity(0.22) : .clear, radius: 8)
        .scaleEffect(isActive && !reduceMotion ? 1.03 : 1)
        .sessionsAnimation(value: digit)
        .sessionsAnimation(value: isActive)
        .sessionsAnimation(value: isError)
    }

    private var borderColor: Color {
        if isError { return Color.sessionsCriticalText }
        if isActive { return brand.accentTextColor }
        if digit != nil { return brand.accentTextColor.opacity(0.45) }
        return brand.surfacePrimaryBorder.opacity(0.8)
    }
}

/// A short horizontal damped wobble: "no", without words. Animate `travel`
/// up by 1 (linear, about 0.42s) to play it once — each whole step is one
/// wobble, so adding 1 again plays it again; skip it under Reduce Motion.
/// The sign-in code's boxes and a checkout code's field shake with it.
public struct ShakeEffect: GeometryEffect {
    public var travel: CGFloat

    public init(travel: CGFloat) {
        self.travel = travel
    }

    public var animatableData: CGFloat {
        get { travel }
        set { travel = newValue }
    }

    public func effectValue(size: CGSize) -> ProjectionTransform {
        let phase = travel - travel.rounded(.down)
        let offset = sin(phase * .pi * 6) * 8 * (1 - phase)
        return ProjectionTransform(CGAffineTransform(translationX: offset, y: 0))
    }
}

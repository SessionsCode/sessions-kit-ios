import SwiftUI

/// Branded button style with primary / secondary / destructive variants.
/// Reads the accent color from the environment brand theme and supports an
/// inline loading state that swaps the label for a spinner while keeping the
/// button sized.
public struct SessionsButtonStyle: ButtonStyle {
    public enum Variant: Sendable {
        case primary
        case secondary
        case destructive
    }

    @Environment(\.brandTheme) private var brand
    @Environment(\.isEnabled) private var isEnabled

    private let variant: Variant
    private let isLoading: Bool
    private let fullWidth: Bool

    public init(_ variant: Variant = .primary, isLoading: Bool = false, fullWidth: Bool = true) {
        self.variant = variant
        self.isLoading = isLoading
        self.fullWidth = fullWidth
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(SessionsTypography.rowTitleStrong)
            .foregroundStyle(foreground)
            .opacity(isLoading ? 0 : 1)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.vertical, SessionsSpacing.md)
            .padding(.horizontal, SessionsSpacing.lg)
            .background(background(pressed: configuration.isPressed))
            .overlay {
                if variant == .secondary {
                    RoundedRectangle(cornerRadius: brand.radii.button, style: .continuous)
                        .stroke(brand.accentColor.opacity(0.4), lineWidth: 1)
                }
            }
            .overlay {
                if isLoading {
                    ProgressView()
                        .tint(foreground)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: brand.radii.button, style: .continuous))
            // A primary that can't be pressed yet goes neutral (below), as on
            // the web; the others fade.
            .opacity(isEnabled || neutralWhileDisabled ? 1 : 0.5)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Rectangle())
    }

    /// A primary waiting on the viewer (Continue before a spot is picked)
    /// draws neutral, as the web's does: a faded accent read as a different,
    /// muddier colour on a dark sheet. One that is working keeps its colour.
    private var neutralWhileDisabled: Bool {
        variant == .primary && !isEnabled && !isLoading
    }

    private var foreground: Color {
        if neutralWhileDisabled { return brand.surfacePrimaryText.opacity(0.6) }
        switch variant {
        case .primary: return brand.accentOnColor
        case .secondary: return brand.accentTextColor
        case .destructive: return Color(hex: brand.value("--sessions-color-critical-on")) ?? .white
        }
    }

    @ViewBuilder
    private func background(pressed: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: brand.radii.button, style: .continuous)
        switch variant {
        case .primary where neutralWhileDisabled:
            shape.fill(brand.surfacePrimaryText.opacity(0.1))
        case .primary:
            shape.fill(brand.accentColor.opacity(pressed ? 0.82 : 1))
        case .secondary:
            shape.fill(brand.accentColor.opacity(pressed ? 0.18 : 0.10))
        case .destructive:
            shape.fill((Color(hex: brand.criticalHex) ?? .sessionsCriticalFill).opacity(pressed ? 0.82 : 1))
        }
    }
}

public extension ButtonStyle where Self == SessionsButtonStyle {
    static var sessionsPrimary: SessionsButtonStyle { SessionsButtonStyle(.primary) }
    static var sessionsSecondary: SessionsButtonStyle { SessionsButtonStyle(.secondary) }
    static var sessionsDestructive: SessionsButtonStyle { SessionsButtonStyle(.destructive) }

    static func sessions(
        _ variant: SessionsButtonStyle.Variant,
        isLoading: Bool = false,
        fullWidth: Bool = true
    ) -> SessionsButtonStyle {
        SessionsButtonStyle(variant, isLoading: isLoading, fullWidth: fullWidth)
    }
}

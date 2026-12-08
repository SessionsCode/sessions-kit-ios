import SwiftUI

/// A branded rounded container used as the standard surface for rows, tiles,
/// and grouped content. Reads `surfacePrimaryBackground` / `surfacePrimaryBorder`
/// from the environment brand theme so every card matches the business palette.
public struct SessionsCard<Content: View>: View {
    @Environment(\.brandTheme) private var brand

    private let padding: CGFloat
    private let cornerRadius: KeyPath<BrandRadii, CGFloat>
    private let content: Content

    /// `cornerRadius` names a step of the brand's radii (`\.card` by default,
    /// `\.md` for a smaller row card) so the corner follows the brand.
    public init(
        padding: CGFloat = SessionsSpacing.lg,
        cornerRadius: KeyPath<BrandRadii, CGFloat> = \.card,
        @ViewBuilder content: () -> Content
    ) {
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.content = content()
    }

    public var body: some View {
        content.sessionsCardSurface(padding: padding, cornerRadius: cornerRadius)
    }
}

public extension View {
    /// Wraps the view in a `SessionsCard`-style surface without nesting an
    /// extra container — handy for `NavigationLink` labels.
    func sessionsCardSurface(
        padding: CGFloat = SessionsSpacing.lg,
        cornerRadius: KeyPath<BrandRadii, CGFloat> = \.card
    ) -> some View {
        modifier(SessionsCardSurface(padding: padding, cornerRadius: cornerRadius))
    }
}

private struct SessionsCardSurface: ViewModifier {
    @Environment(\.brandTheme) private var brand
    let padding: CGFloat
    let cornerRadius: KeyPath<BrandRadii, CGFloat>

    func body(content: Content) -> some View {
        let cornerRadius = brand.radii[keyPath: cornerRadius]
        return content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                brand.surfacePrimaryBackground,
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(brand.surfacePrimaryBorder.opacity(0.6), lineWidth: 0.5)
            }
    }
}

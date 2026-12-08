import SwiftUI

/// A shimmering placeholder block used while content loads. Prefer this over a
/// bare `ProgressView` for list-shaped content so layout stays stable.
///
/// Size it from the thing it stands in for — ``SkeletonText`` for a line of
/// copy, the real image's frame for a thumbnail — never from a hand-picked
/// height. Under Reduce Motion the shimmer is dropped and the block holds a
/// steady fill.
public struct SkeletonView: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.skeletonTint) private var tint

    private let radius: KeyPath<BrandRadii, CGFloat>

    /// `cornerRadius` names the step of the brand's radii the placeholder
    /// stands in for — `\.card` for a card, `\.nested.sm` (the default) for a
    /// line of text or a block inside one.
    public init(cornerRadius: KeyPath<BrandRadii, CGFloat> = \.nested.sm) {
        self.radius = cornerRadius
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: brand.radii[keyPath: radius], style: .continuous)
        shape
            // The surface's own ink, faint: it reads as a placeholder on any
            // brand's page, light or dark, where a system grey sat on a
            // coloured surface like a hole.
            .fill((tint ?? brand.surfacePrimaryText).opacity(SkeletonMetrics.fillOpacity))
            .skeletonShimmer()
            .clipShape(shape)
            .accessibilityHidden(true)
    }
}

/// A placeholder for one line of text, sized by the text's own line box.
///
/// It lays out a hidden run of `characters` glyphs in `font`, so its height is
/// exactly the line height the real `Text` will take — the strut trap a fixed
/// `frame(height:)` falls into — and its width tracks Dynamic Type. The visible
/// bar is inset to the glyphs' cap height so it reads as a line, not a box.
public struct SkeletonText: View {
    private let font: Font
    private let characters: Int
    private let lines: Int

    /// - Parameters:
    ///   - characters: roughly how long the real copy runs. A name is ~14, a
    ///     date line ~22, a title ~24.
    ///   - font: the font the real `Text` uses (`SessionsTypography.rowTitle`…).
    ///   - lines: for a paragraph; the last line is drawn two-thirds long.
    public init(characters: Int = 16, font: Font = SessionsTypography.rowSubtitle, lines: Int = 1) {
        self.font = font
        self.characters = max(1, characters)
        self.lines = max(1, lines)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<lines, id: \.self) { index in
                let count = index == lines - 1 && lines > 1 ? characters * 2 / 3 : characters
                Text(String(repeating: "0", count: count))
                    .font(font)
                    .lineLimit(1)
                    .hidden()
                    .overlay {
                        SkeletonView()
                            .padding(.vertical, 3)
                    }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A representative loading row: an avatar-sized block plus two text lines,
/// laid out in `SessionsCard`'s own padding and the row title/subtitle fonts.
/// Prefer a screen-specific skeleton built from the real row's layout; this is
/// the fallback for lists whose row has no more specific shape.
public struct SkeletonRow: View {
    private let thumbnail: CGFloat?

    /// `thumbnail` is the side of the leading image the real row draws, or
    /// `nil` for a row without one.
    public init(thumbnail: CGFloat? = 52) {
        self.thumbnail = thumbnail
    }

    public var body: some View {
        HStack(spacing: SessionsSpacing.md) {
            if let thumbnail {
                SkeletonView(cornerRadius: \.nested.md)
                    .frame(width: thumbnail, height: thumbnail)
            }
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                SkeletonText(characters: 20, font: SessionsTypography.rowTitle)
                SkeletonText(characters: 14, font: SessionsTypography.rowSubtitle)
            }
            Spacer(minLength: 0)
        }
        .sessionsCardSurface()
    }
}

/// A list of `count` skeleton rows with stable identities, spaced like the
/// cards in a loaded list. The default skeleton for ``LoadingView``.
public struct SkeletonList: View {
    private let count: Int
    private let thumbnail: CGFloat?

    public init(count: Int = 4, thumbnail: CGFloat? = 52) {
        self.count = count
        self.thumbnail = thumbnail
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: SessionsSpacing.md) {
                ForEach(0..<count, id: \.self) { _ in SkeletonRow(thumbnail: thumbnail) }
            }
            .padding()
        }
        .scrollDisabled(true)
    }
}

public extension View {
    /// Draws this real view as its own skeleton: text and images become
    /// placeholder bars (`.redacted(reason: .placeholder)`), a shimmer runs
    /// across them (dropped under Reduce Motion), and the view stops taking
    /// touches and reads as "Loading" to VoiceOver. Feed it placeholder data,
    /// so the skeleton is the loaded row's own layout and can never drift.
    func skeleton(_ active: Bool = true) -> some View {
        modifier(SkeletonModifier(active: active))
    }

    /// The moving highlight skeletons use. Exposed for custom placeholders.
    func skeletonShimmer() -> some View {
        modifier(SkeletonShimmer())
    }
}

private struct SkeletonModifier: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content
                .redacted(reason: .placeholder)
                .skeletonShimmer()
                .allowsHitTesting(false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("loading.accessibilityLabel", bundle: .module))
        } else {
            content
        }
    }
}

public extension BrandTheme {
    /// What an image or map stands on before it arrives: the surface's own
    /// ink, faint — the same fill as a skeleton, never a system grey.
    var placeholderFill: Color { surfacePrimaryText.opacity(SkeletonMetrics.fillOpacity) }
}

enum SkeletonMetrics {
    static let fillOpacity = 0.08
    static let highlightOpacity = 0.07
}

public extension EnvironmentValues {
    /// The ink a skeleton is drawn in, when it sits on a surface whose text
    /// isn't the brand's primary text — a hero over the brand gradient, an
    /// accent-filled card. `nil` (the default) uses
    /// `BrandTheme.surfacePrimaryText`.
    @Entry var skeletonTint: Color? = nil
}

public extension View {
    /// Draws the skeletons inside in `tint` — the text colour of the surface
    /// they sit on — instead of the brand's primary text.
    func skeletonTint(_ tint: Color?) -> some View {
        environment(\.skeletonTint, tint)
    }
}

private struct SkeletonShimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.brandTheme) private var brand
    @Environment(\.skeletonTint) private var tint
    @State private var phase: CGFloat = -1

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content
                .overlay {
                    GeometryReader { proxy in
                        LinearGradient(
                            colors: [.clear, (tint ?? brand.surfacePrimaryText).opacity(SkeletonMetrics.highlightOpacity), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: max(proxy.size.width * 0.6, 80))
                        .offset(x: phase * proxy.size.width)
                    }
                    .mask(content)
                    .allowsHitTesting(false)
                }
                .onAppear {
                    withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) {
                        phase = 1.2
                    }
                }
        }
    }
}

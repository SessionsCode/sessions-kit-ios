import SwiftUI

// Press and hold on a card shows what a tap would open, larger, over the
// blurred page — the system's context-menu preview. A tap still does exactly
// what it did. SwiftUI shows no context menu at all without an item, so every
// peek carries at least the tap's own action under it ("Check-in code", "Open
// in Maps"), and a card with a ⋯ carries that ⋯'s items. Android's `Peekable`
// (android-core) draws the same peek in its own idiom.

public extension View {
    /// A press and hold shows `preview` on ``SessionsPeekCard``, lifted over
    /// the page, with `menu` under it: the tap's own action, then any the
    /// card's ⋯ holds. Off when `isEnabled` is false (a page still loading).
    func sessionsPeek<Preview: View, Menu: View>(
        isEnabled: Bool = true,
        @ViewBuilder menu: @escaping () -> Menu,
        @ViewBuilder preview: @escaping () -> Preview
    ) -> some View {
        modifier(SessionsPeekModifier(isEnabled: isEnabled, menu: menu, preview: preview))
    }
}

private struct SessionsPeekModifier<Preview: View, Menu: View>: ViewModifier {
    let isEnabled: Bool
    let menu: () -> Menu
    let preview: () -> Preview

    @Environment(\.brandTheme) private var brand
    @Environment(\.sessionsAssetOrigin) private var assetOrigin

    func body(content: Content) -> some View {
        if isEnabled {
            content
                // The lifted card in the brand's own corners, as Android's
                // peek and every card on the page draw them.
                // (A Mac's context menu has no lifted preview to shape.)
                #if !os(macOS)
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous))
                #endif
                .contextMenu {
                menu()
            } preview: {
                // The preview is hosted apart from the page: the brand is
                // handed on so it wears the page's own surface and scheme,
                // and the asset origin so a photo's host-relative URL loads.
                SessionsPeekCard { preview() }
                    .brandTheme(brand)
                    .environment(\.sessionsAssetOrigin, assetOrigin)
            }
        } else {
            content
        }
    }
}

/// A peek's own surface: the brand's sheet background at one width, so every
/// peek on every page is one shape. The system draws its corners and lift.
/// Each peek is a picture edge to edge on top (``SessionsPeekMedia``), when
/// it has one, then its words (``SessionsPeekCaption``).
public struct SessionsPeekCard<Content: View>: View {
    @ViewBuilder let content: Content

    @Environment(\.brandTheme) private var brand

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    /// Wide enough to read the content larger than its card, inside the
    /// smallest phone's margins.
    public static var width: CGFloat { 352 }

    public var body: some View {
        content
            .frame(width: Self.width)
            .background(brand.surfaceSecondaryBackground)
    }
}

/// A peek's picture, edge to edge at the top of the card on one quiet wash:
/// a map, a room, a code, a photo. `height` nil lets the content say it.
public struct SessionsPeekMedia<Content: View>: View {
    let height: CGFloat?
    @ViewBuilder let content: Content

    @Environment(\.brandTheme) private var brand

    public init(height: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.height = height
        self.content = content()
    }

    public var body: some View {
        content
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(brand.surfacePrimaryText.opacity(0.05))
            .clipped()
            .accessibilityHidden(true)
    }
}

/// A peek's words: an optional small eyebrow, the title, and a subdued line
/// or two, at the card's one inset.
public struct SessionsPeekCaption<Trailing: View>: View {
    let eyebrow: String?
    let title: String
    let subtitle: String?
    let trailing: Trailing

    @Environment(\.brandTheme) private var brand

    public init(eyebrow: String? = nil, title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.eyebrow = eyebrow
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
            if let eyebrow, !eyebrow.isEmpty {
                Text(eyebrow)
                    .font(SessionsTypography.captionSmall.weight(.semibold))
                    .textCase(.uppercase)
                    .tracking(0.6)
                    .foregroundStyle(brand.surfacePrimaryTextSubdued)
            }
            Text(title)
                .font(SessionsTypography.sectionTitle)
                .foregroundStyle(brand.surfacePrimaryText)
                .fixedSize(horizontal: false, vertical: true)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(brand.surfacePrimaryTextSubdued)
                    .fixedSize(horizontal: false, vertical: true)
            }
            trailing
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(SessionsPeekCaption<EmptyView>.inset)
    }
}

public extension SessionsPeekCaption where Trailing == EmptyView {
    init(eyebrow: String? = nil, title: String, subtitle: String? = nil) {
        self.init(eyebrow: eyebrow, title: title, subtitle: subtitle) { EmptyView() }
    }

    /// Every peek's inset from the card's edge.
    public static var inset: CGFloat { SessionsSpacing.lg }
}

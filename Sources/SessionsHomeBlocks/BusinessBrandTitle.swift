import SwiftUI
import SessionsDesignSystem

/// The business's icon and name for the top bar of its home page — never a
/// generic "Home". Put it in a `.topBarLeading` toolbar item: the bar floats
/// over the cover as a glass pill, the way the web's frame header carries the
/// same mark and name over its hero.
public struct BusinessBrandTitle: View {
    @Environment(\.brandTheme) private var brand
    let name: String
    let iconURL: URL?
    let iconThumbHash: String?
    let maxWidth: CGFloat?

    /// `maxWidth` caps the whole pill: past it the name truncates, so the
    /// bar's own buttons never fold into an overflow menu on a narrow phone.
    public init(name: String, iconURL: URL?, iconThumbHash: String? = nil, maxWidth: CGFloat? = nil) {
        self.name = name
        self.iconURL = iconURL
        self.iconThumbHash = iconThumbHash
        self.maxWidth = maxWidth
    }

    /// The mark, its gap and the pill's side padding: what the name can't use.
    private static let chromeWidth: CGFloat = 6 + 28 + SessionsSpacing.sm + SessionsSpacing.md

    public var body: some View {
        HStack(spacing: SessionsSpacing.sm) {
            Avatar(name: name, url: iconURL, thumbHash: iconThumbHash, size: 28, rounded: true, brandFill: true)
                .accessibilityHidden(true)
            Text(name)
                .font(SessionsTypography.rowTitleStrong)
                .lineLimit(1)
                .truncationMode(.tail)
                .modifier(CappedIdealWidth(cap: maxWidth.map { max(48, $0 - Self.chromeWidth) }))
        }
        .padding(.leading, 6)
        .padding(.trailing, SessionsSpacing.md)
        .frame(height: 44)
        // The pill's glass carries the business's own surface, so the name
        // reads on any photo.
        .glassEffect(.regular.tint(brand.surfacePrimaryBackground.opacity(0.55)), in: Capsule())
        // A toolbar item is offered only its ideal width when it doesn't ask
        // for more: without this the bar keeps the mark and drops the name.
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Proposes the child the smaller of its ideal width and `cap`, so a toolbar
/// item (offered only its ideal width) still truncates past the cap. A
/// `.frame(maxWidth:)` would report the capped size but lay the text out at
/// its full ideal width under `.fixedSize`.
private struct CappedIdealWidth: ViewModifier {
    let cap: CGFloat?

    func body(content: Content) -> some View {
        if let cap {
            CappedWidthLayout(cap: cap) { content }
        } else {
            content
        }
    }
}

private struct CappedWidthLayout: Layout {
    let cap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let ideal = child.sizeThatFits(.unspecified)
        let width = min(ideal.width, proposal.width ?? .infinity, cap)
        return child.sizeThatFits(ProposedViewSize(width: width, height: proposal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(
            at: bounds.origin,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}

public extension View {
    /// The business home's bar over its cover: the brand's own background
    /// colour laid behind the navigation bar, strongest at the top and fading
    /// into the photo, so the bar's glass picks up the brand and its buttons
    /// keep their contrast on any cover — a full bar that still lets the
    /// cover run under it. Put the brand title in `.topBarLeading` with
    /// `.sharedBackgroundVisibility(.hidden)`, since it draws its own glass.
    func businessHomeBarBackdrop() -> some View {
        modifier(BusinessHomeBarBackdrop())
    }
}

private struct BusinessHomeBarBackdrop: ViewModifier {
    @Environment(\.brandTheme) private var brand

    func body(content: Content) -> some View {
        content
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .overlay(alignment: .top) {
                GeometryReader { proxy in
                    let height = proxy.safeAreaInsets.top + 28
                    LinearGradient(
                        stops: [
                            .init(color: brand.surfaceSecondaryBackground.opacity(0.92), location: 0),
                            .init(color: brand.surfaceSecondaryBackground.opacity(0.78), location: 0.6),
                            .init(color: brand.surfaceSecondaryBackground.opacity(0), location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: height)
                    .ignoresSafeArea(edges: .top)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }
}

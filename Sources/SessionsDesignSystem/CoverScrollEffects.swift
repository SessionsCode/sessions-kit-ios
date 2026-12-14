import SwiftUI

// The scroll effects of a page that opens on a photo running up under the
// bars: the business home's profile header and a session's page. The photo
// stretches on a pull, drifts and softens as the page scrolls away, and the
// words under it lift off before they reach the bar, where the bar's own
// title takes over. A host turns the motion off under Reduce Motion; the
// words' fade stays, since a fade isn't motion.

public extension View {
    /// Pulled down past the page's top, the cover grows up from its foot to
    /// fill the gap, so the photo keeps meeting the screen's edge instead of
    /// the page's background showing above it. Put it on the cover's
    /// backdrop, clipped by ``CoverClipShape`` so it can grow past its top.
    func coverStretch(_ enabled: Bool) -> some View {
        modifier(CoverStretch(enabled: enabled))
    }

    /// Scrolling away, the photo drifts at a little over half the page's
    /// speed, softens and dims as it goes, so the cover reads as a layer
    /// behind the page rather than a picture glued to it.
    func coverParallax(_ enabled: Bool) -> some View {
        modifier(CoverParallax(enabled: enabled))
    }

    /// The words under (or over) a cover lift away ahead of the photo: they
    /// fade, soften and sink a touch as they near the bar, gone by the time
    /// their top reaches it, so nothing reads half-hidden behind the glass.
    /// `fadeOnly` (Reduce Motion) keeps the fade without the blur, shrink
    /// and sink. `barBottom` is the bars' foot in the scroll view's space.
    /// `span` caps how far they climb while fading: a short one (a page
    /// title that the bar takes over) has them gone before the bar's title
    /// arrives, so the title never shows twice.
    /// `trailing` stretches the fade past the words' own height, for
    /// something above the words that should leave with them rather than
    /// ahead of them (a mark over a title).
    func coverWordsScrollFade(enabled: Bool, fadeOnly: Bool, barBottom: CGFloat, span: CGFloat = 160, trailing: CGFloat = 0) -> some View {
        modifier(CoverWordsScrollFade(enabled: enabled, fadeOnly: fadeOnly, barBottom: barBottom, span: span, trailing: trailing))
    }
}

/// How far the words under a cover have gone under the bar: 0 while their
/// top sits clear of it, 1 once it has climbed their own height (at most
/// `span`). The bar's title takes over at half.
public func coverWordsFadeProgress(_ frame: CGRect, barBottom: CGFloat, span: CGFloat = 160, trailing: CGFloat = 0) -> CGFloat {
    let start = barBottom + 16
    let span = min(max(frame.height, 1), span) + max(trailing, 0)
    return min(max((start - frame.minY) / span, 0), 1)
}

/// A rectangle open at the top: clips a cover's sides and foot like
/// `.clipped()`, while letting it stretch up past its own top edge.
public struct CoverClipShape: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY - 4000, width: rect.width, height: rect.height + 4000))
    }
}

private struct CoverStretch: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.visualEffect { content, proxy in
                // At rest the cover's top meets the scroll view's: anything
                // past 0 is the pull.
                let pull = max(0, proxy.frame(in: .scrollView(axis: .vertical)).minY)
                let height = max(proxy.size.height, 1)
                return content.scaleEffect((height + pull) / height, anchor: .bottom)
            }
        } else {
            content
        }
    }
}

private struct CoverParallax: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.visualEffect { content, proxy in
                let scrolled = max(0, -proxy.frame(in: .scrollView(axis: .vertical)).minY)
                let progress = min(scrolled / max(proxy.size.height, 1), 1)
                return content
                    .offset(y: scrolled * 0.4)
                    .blur(radius: progress * 10)
                    .brightness(-progress * 0.12)
            }
        } else {
            content
        }
    }
}

private struct CoverWordsScrollFade: ViewModifier {
    let enabled: Bool
    let fadeOnly: Bool
    let barBottom: CGFloat
    let span: CGFloat
    var trailing: CGFloat = 0

    func body(content: Content) -> some View {
        if enabled {
            content.visualEffect { [barBottom, fadeOnly, span, trailing] content, proxy in
                let progress = coverWordsFadeProgress(proxy.frame(in: .scrollView(axis: .vertical)), barBottom: barBottom, span: span, trailing: trailing)
                let motion = fadeOnly ? 0 : progress
                return content
                    .opacity(1 - progress)
                    .blur(radius: motion * 6)
                    .scaleEffect(1 - motion * 0.04, anchor: .bottom)
                    .offset(y: motion * 24)
            }
        } else {
            content
        }
    }
}

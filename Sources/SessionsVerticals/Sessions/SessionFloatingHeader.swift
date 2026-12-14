#if canImport(UIKit)
import SwiftUI
import SessionsDesignSystem

/// A session's header once its heading has scrolled away, over a page that
/// has no navigation bar of its own — the carousel card grown into a page,
/// and the See more sheet: close leading, the business's pill naming the
/// session (its title, and its day and time under it), the ⋯ menu (when it
/// holds more than Share) and Share trailing. Over
/// a wash of the page's surface, as the business home's bar.
public struct SessionFloatingHeader: View {
    /// The header's height under the status bar: an iOS 26 bar's 44-point
    /// buttons with 8 points above and below.
    public static let height: CGFloat = SessionHeaderButton.size + 2 * SessionsSpacing.sm
    /// Where the buttons' row starts under the header's top: the same 8
    /// points the at-rest buttons sit at, so nothing moves as it takes over.
    public static let rowTop: CGFloat = SessionsSpacing.sm

    /// The status bar's height, once the page runs up under it.
    let topInset: CGFloat
    /// The side margin: the page's own, so the buttons line up with its words.
    let gutter: CGFloat
    let businessName: String?
    let iconURL: URL?
    let title: String
    let when: String?
    let onShare: (() -> Void)?
    let onClose: () -> Void

    @Environment(\.brandTheme) private var brand
    @Environment(\.sessionAlertOffer) private var alertOffer
    @State private var width: CGFloat = 0

    public init(
        topInset: CGFloat,
        gutter: CGFloat = SessionsSpacing.lg,
        businessName: String?,
        iconURL: URL?,
        title: String,
        when: String?,
        onShare: (() -> Void)?,
        onClose: @escaping () -> Void
    ) {
        self.topInset = topInset
        self.gutter = gutter
        self.businessName = businessName
        self.iconURL = iconURL
        self.title = title
        self.when = when
        self.onShare = onShare
        self.onClose = onClose
    }

    /// Room for the pill: the row less its buttons, their gaps and margins.
    /// The trailing side's widest set decides, so the pill sits centred.
    private var pillCap: CGFloat {
        let trailing = (onShare == nil ? 0 : 1) + (alertOffer?.isOffered == true ? 1 : 0)
        let buttons = CGFloat(1 + max(1, trailing))
        return max(120, width - buttons * (SessionHeaderButton.size + SessionsSpacing.sm) - 2 * gutter)
    }

    public var body: some View {
        HStack(spacing: SessionsSpacing.sm) {
            SessionHeaderButton(SessionsCloseButton.label, systemImage: "xmark", action: onClose)
            if let businessName, !title.isEmpty {
                // The session in small, in the business's mark: its title,
                // and its day and time under it.
                BusinessBrandTitle(name: title, iconURL: iconURL, maxWidth: pillCap, subtitle: when)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel([businessName, title, when].compactMap { $0 }.joined(separator: ", "))
            } else {
                Text(title)
                    .font(SessionsTypography.rowTitleStrong)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            SessionMoreMenu(onShare: onShare)
            if let onShare {
                SessionHeaderButton(LinkShareSheet.actionLabel, systemImage: "square.and.arrow.up", action: onShare)
            }
        }
        .frame(height: SessionHeaderButton.size)
        .padding(.horizontal, gutter)
        .padding(.top, topInset + Self.rowTop)
        // Under the status bar once the page has grown over it.
        .frame(height: topInset + Self.height, alignment: .top)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background {
            // The page's surface behind the clock and the buttons, easing
            // out just below them, so nothing scrolls legibly under the header.
            brand.surfaceSecondaryBackground
                .overlay(alignment: .bottom) {
                    LinearGradient(
                        colors: [brand.surfaceSecondaryBackground, brand.surfaceSecondaryBackground.opacity(0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 24)
                    .offset(y: 24)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// A round glass button at a session page's top with no bar: Share (and the
/// sheet's close) at rest, then close and Share in its floating header —
/// one size and one place, so nothing jumps or grows as the header takes
/// over. Drawn at 44 points, an iOS 26 bar button's size, its glyph at the
/// bar's 17 points.
public struct SessionHeaderButton: View {
    public static let size: CGFloat = 44

    let label: String
    let systemImage: String
    let action: () -> Void

    @Environment(\.brandTheme) private var brand

    public init(_ label: String, systemImage: String, action: @escaping () -> Void) {
        self.label = label
        self.systemImage = systemImage
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            SessionHeaderGlyph(systemImage: systemImage)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The header buttons' look: a glyph at a bar's 17 points on a 44-point
/// glass circle tinted with the page's surface.
struct SessionHeaderGlyph: View {
    let systemImage: String

    @Environment(\.brandTheme) private var brand

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(brand.surfacePrimaryText)
            .frame(width: SessionHeaderButton.size, height: SessionHeaderButton.size)
            .glassEffect(.regular.tint(brand.surfacePrimaryBackground.opacity(0.55)).interactive(), in: Circle())
            .contentShape(Circle())
    }
}

/// A session page's ⋯ menu, in the order of every ⋯ menu (AGENTS.md
/// "Action menus"): Do — "Notify me about new sessions" — then Elsewhere —
/// Share. Drawn only while it holds more than the Share button beside it,
/// so a session with nothing else to offer keeps one button. The web
/// session sheet's ⋯ leads with the same item.
public struct SessionMoreMenu: View {
    let onShare: (() -> Void)?
    /// In a pushed page's bar: the bar's own glass, not the floating circle.
    var inToolbar = false

    @Environment(\.sessionAlertOffer) private var offer
    @Environment(VerticalsHost.self) private var host

    public init(onShare: (() -> Void)?, inToolbar: Bool = false) {
        self.onShare = onShare
        self.inToolbar = inToolbar
    }

    public var body: some View {
        if let offer, offer.isOffered {
            if inToolbar {
                menu(offer)
            } else {
                menu(offer)
                    .menuStyle(.button)
                    .buttonStyle(.plain)
            }
        }
    }

    private func menu(_ offer: SessionAlertOffer) -> some View {
        Menu {
            Section {
                Button {
                    offer.open(host: host)
                } label: {
                    Label(offer.label, systemImage: offer.isSet ? "bell.fill" : "bell")
                }
            }
            if let onShare {
                Section {
                    Button(action: onShare) {
                        Label(LinkShareSheet.actionLabel, systemImage: "square.and.arrow.up")
                    }
                }
            }
        } label: {
            if inToolbar {
                Label(L10n.string("sessionDetail.moreActions"), systemImage: "ellipsis")
            } else {
                SessionHeaderGlyph(systemImage: "ellipsis")
            }
        }
        .accessibilityLabel(L10n.string("sessionDetail.moreActions"))
    }
}
#endif

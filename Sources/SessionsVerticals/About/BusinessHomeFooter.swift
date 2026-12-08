import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// The quiet foot of a business's home page, where what the old About page
/// carried beyond its blocks now lives: the business's social links as a row
/// of icons, then its policies (each opening the hosted policy, or the
/// business's own page), its calendar subscriptions and its page on the web
/// as plain links. A host
/// puts its own rows above them in `extra` (Go: Redeem a gift card, the
/// brand's page). It relies on the caller's `NavigationStack`.
public struct BusinessHomeFooter<Extra: View>: View {
    private let handle: String
    private let socialLinks: [SocialLink]
    private let policies: [PolicyLink]
    private let calendarURL: URL?
    private let googleCalendarURL: URL?
    private let publicURL: URL?
    private let extra: Extra

    @Environment(VerticalsHost.self) private var host
    @Environment(\.displayScale) private var displayScale

    public init(
        handle: String,
        socialLinks: [SocialLink],
        policies: [BusinessPolicyBlock],
        calendarURL: URL?,
        googleCalendarURL: URL? = nil,
        publicURL: URL? = nil,
        @ViewBuilder extra: () -> Extra
    ) {
        self.handle = handle
        self.socialLinks = socialLinks
        self.policies = PolicyLink.links(from: policies)
        self.calendarURL = calendarURL
        self.googleCalendarURL = googleCalendarURL
        self.publicURL = publicURL
        self.extra = extra()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
            // A hairline sets the foot apart from the page's last block, as
            // the web's and Android's footers do.
            Rectangle()
                .fill(Color.sessionsSeparator)
                .frame(height: 1 / displayScale)
                .accessibilityHidden(true)
            extra
            if !socialLinks.isEmpty {
                SocialIconRow(links: socialLinks, origin: host.webOrigin)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(L10n.string("about.followAlong", table: .about))
            }
            if !policies.isEmpty || calendarURL != nil || googleCalendarURL != nil || publicURL != nil {
                // One compact list: each row keeps a 44 pt target through
                // its own height, never through gaps between rows.
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(policies) { policy in
                        PolicyFooterLink(handle: handle, policy: policy)
                    }
                    // Subscribing to the business's calendar, and its page on
                    // the web, as the old About page offered them.
                    if let calendarURL {
                        Link(destination: calendarURL) {
                            FooterLinkLabel(title: L10n.string("about.appleCalendar", table: .about))
                        }
                    }
                    if let googleCalendarURL {
                        Link(destination: googleCalendarURL) {
                            FooterLinkLabel(title: L10n.string("about.googleCalendar", table: .about))
                        }
                    }
                    if let publicURL {
                        Link(destination: publicURL) {
                            FooterLinkLabel(title: L10n.string("about.openPublicPage", table: .about))
                        }
                    }
                }
            }
        }
        .padding(.horizontal, SessionsSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

public extension BusinessHomeFooter where Extra == EmptyView {
    init(
        handle: String,
        socialLinks: [SocialLink],
        policies: [BusinessPolicyBlock],
        calendarURL: URL?,
        googleCalendarURL: URL? = nil,
        publicURL: URL? = nil
    ) {
        self.init(
            handle: handle,
            socialLinks: socialLinks,
            policies: policies,
            calendarURL: calendarURL,
            googleCalendarURL: googleCalendarURL,
            publicURL: publicURL
        ) { EmptyView() }
    }
}

/// A policy in the footer: a hosted one opens natively; one kept on the
/// business's own site opens in the browser.
private struct PolicyFooterLink: View {
    let handle: String
    let policy: PolicyLink

    var body: some View {
        switch policy.destination {
        case .hosted(let slug):
            NavigationLink {
                BusinessPolicyScreen(handle: handle, slug: slug, label: policy.label)
            } label: {
                FooterLinkLabel(title: policy.label)
            }
            .buttonStyle(.plain)
        case .external(let url):
            Link(destination: url) {
                FooterLinkLabel(title: policy.label)
            }
        }
    }
}

private struct FooterLinkLabel: View {
    let title: String

    @Environment(\.brandTheme) private var brand

    var body: some View {
        Text(title)
            .font(SessionsTypography.caption.weight(.medium))
            .foregroundStyle(brand.surfacePrimaryTextSubdued)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
    }
}

/// "Follow along": a row of round, accent-tinted wells, each holding the
/// platform's own mark in full colour (the bundled vector glyph, else the
/// web's raster) or, with neither, a generic glyph in the brand's accent —
/// never greyed out. Each is named by its label for VoiceOver and opens the
/// link; the wells are the 44 pt targets.
struct SocialIconRow: View {
    let links: [SocialLink]
    let origin: URL

    @Environment(\.displayScale) private var displayScale
    @Environment(\.openURL) private var openURL
    @Environment(\.brandTheme) private var brand

    var body: some View {
        FlowLayout(spacing: SessionsSpacing.sm) {
            ForEach(links) { link in
                Button {
                    openURL(link.url)
                } label: {
                    glyph(link)
                        .frame(width: 22, height: 22)
                        .frame(width: 44, height: 44)
                        .background(brand.accentColor.opacity(0.1), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(SocialGlyphButtonStyle())
                .accessibilityLabel(Text(link.label))
                .accessibilityHint(Text(link.displayText))
            }
        }
    }

    @ViewBuilder
    private func glyph(_ link: SocialLink) -> some View {
        let fallback = Image(systemName: link.platform == "website" ? "globe" : "link")
            .font(SessionsTypography.rowTitle.weight(.medium))
            .foregroundStyle(brand.accentTextColor)
        if let name = SocialLinks.bundledIconName(platform: link.platform) {
            Image.sessionsBrandGlyph(name).resizable().scaledToFit()
        } else if let url = SocialLinks.iconURL(platform: link.platform, origin: origin, pointSize: 22, scale: displayScale) {
            AsyncImage(url: url, scale: displayScale) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFit()
                } else if phase.error != nil {
                    fallback
                } else {
                    // Still loading: hold the space rather than flash a glyph
                    // the brand icon then replaces.
                    Color.clear
                }
            }
        } else {
            fallback
        }
    }
}

/// Full colour at rest; dimmed while pressed.
private struct SocialGlyphButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

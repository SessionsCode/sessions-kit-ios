import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// The foot of a business's home page, as an inset grouped list in the web
/// footer's order: the host's own action (Redeem a gift card), the business's
/// policies (each opening the hosted policy, or the business's own page), the
/// brand it's part of (Go's link to the brand's page) and its social links,
/// each in a section of its own. It relies on the caller's `NavigationStack`.
public struct BusinessHomeFooter: View {
    /// A row the host adds: Redeem a gift card, or the brand's page.
    public struct Action {
        let title: String
        let systemImage: String?
        let perform: () -> Void

        public init(title: String, systemImage: String? = nil, perform: @escaping () -> Void) {
            self.title = title
            self.systemImage = systemImage
            self.perform = perform
        }
    }

    /// The brand a franchise is part of: "Part of TREMBLE › See all locations".
    public struct Brand {
        let name: String
        let open: () -> Void

        public init(name: String, open: @escaping () -> Void) {
            self.name = name
            self.open = open
        }
    }

    private let handle: String
    private let socialLinks: [SocialLink]
    private let policies: [PolicyLink]
    private let lead: Action?
    private let brand: Brand?

    @Environment(VerticalsHost.self) private var host

    public init(
        handle: String,
        socialLinks: [SocialLink],
        policies: [BusinessPolicyBlock],
        lead: Action? = nil,
        brand: Brand? = nil
    ) {
        self.handle = handle
        self.socialLinks = socialLinks
        self.policies = PolicyLink.links(from: policies)
        self.lead = lead
        self.brand = brand
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
            if let lead {
                FooterSection(header: nil) {
                    // It opens a sheet, not a page: no chevron.
                    Button(action: lead.perform) {
                        FooterRow(title: lead.title, systemImage: lead.systemImage, accessory: .none)
                    }
                    .buttonStyle(FooterRowButtonStyle())
                }
            }
            if !policies.isEmpty {
                FooterSection(header: L10n.string("about.policies", table: .about)) {
                    ForEach(Array(policies.enumerated()), id: \.element.id) { index, policy in
                        if index > 0 { FooterRowSeparator() }
                        PolicyFooterRow(handle: handle, policy: policy)
                    }
                }
            }
            if let brand {
                FooterSection(header: L10n.format("about.partOf %@", table: .about, brand.name)) {
                    Button(action: brand.open) {
                        FooterRow(title: L10n.string("about.allLocations", table: .about), accessory: .chevron)
                    }
                    .buttonStyle(FooterRowButtonStyle())
                }
            }
            if !socialLinks.isEmpty {
                FooterSection(header: L10n.string("about.followAlong", table: .about)) {
                    ForEach(Array(socialLinks.enumerated()), id: \.element.id) { index, link in
                        if index > 0 { FooterRowSeparator(leadingGlyph: true) }
                        SocialFooterRow(link: link, origin: host.webOrigin)
                    }
                }
            }
        }
        .padding(.horizontal, SessionsSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One inset group: an optional quiet header over its rows on the brand's
/// card surface, as a grouped `List` section reads.
private struct FooterSection<Content: View>: View {
    let header: String?
    @ViewBuilder let content: Content

    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
            if let header {
                Text(header)
                    .font(SessionsTypography.caption.weight(.medium))
                    .foregroundStyle(brand.surfacePrimaryTextSubdued)
                    .padding(.horizontal, SessionsSpacing.md)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) { content }
                .background(
                    brand.surfacePrimaryBackground,
                    in: RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
                )
                .clipShape(RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous))
        }
    }
}

/// A row's trailing mark: a chevron for a page pushed in the app, an arrow
/// for one that opens in the browser, nothing for a sheet.
private enum FooterAccessory {
    case chevron
    case external
    case none
}

/// A list row: an optional leading glyph, the title, an optional trailing
/// value, and the accessory — at least 44 pt tall.
private struct FooterRow<Leading: View>: View {
    let title: String
    var value: String?
    let accessory: FooterAccessory
    @ViewBuilder let leading: Leading

    @Environment(\.brandTheme) private var brand

    var body: some View {
        HStack(spacing: SessionsSpacing.md) {
            leading
            Text(title)
                .font(SessionsTypography.rowTitle)
                .foregroundStyle(brand.surfacePrimaryText)
                .multilineTextAlignment(.leading)
            Spacer(minLength: SessionsSpacing.sm)
            if let value {
                Text(value)
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(brand.surfacePrimaryTextSubdued)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if accessory != .none {
                Image(systemName: accessory == .chevron ? "chevron.right" : "arrow.up.right")
                    .font(SessionsTypography.caption.weight(.semibold))
                    .foregroundStyle(brand.surfacePrimaryTextSubdued.opacity(0.7))
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, SessionsSpacing.md)
        .padding(.vertical, SessionsSpacing.sm)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

private extension FooterRow where Leading == FooterRowSymbol {
    init(title: String, systemImage: String?, value: String? = nil, accessory: FooterAccessory) {
        self.init(title: title, value: value, accessory: accessory) {
            FooterRowSymbol(systemImage: systemImage)
        }
    }
}

private extension FooterRow where Leading == EmptyView {
    init(title: String, value: String? = nil, accessory: FooterAccessory) {
        self.init(title: title, value: value, accessory: accessory) { EmptyView() }
    }
}

/// A row's SF Symbol in the brand's accent, or nothing.
private struct FooterRowSymbol: View {
    let systemImage: String?

    @Environment(\.brandTheme) private var brand
    @ScaledMetric(relativeTo: .body) private var column = FooterMetrics.glyph

    var body: some View {
        if let systemImage {
            Image(systemName: systemImage)
                .font(SessionsTypography.rowTitle.weight(.medium))
                .foregroundStyle(brand.accentTextColor)
                .frame(width: column)
                .accessibilityHidden(true)
        }
    }
}

private enum FooterMetrics {
    /// The leading glyph's column at the default text size, so the titles
    /// beside glyphs line up; it scales with Dynamic Type.
    static let glyph: CGFloat = 24
    /// A social platform's mark at the default text size.
    static let mark: CGFloat = 20
}

/// The hairline between rows, inset to the titles as a grouped list's is.
private struct FooterRowSeparator: View {
    var leadingGlyph = false

    @Environment(\.displayScale) private var displayScale
    @Environment(\.brandTheme) private var brand
    @ScaledMetric(relativeTo: .body) private var column = FooterMetrics.glyph

    var body: some View {
        Rectangle()
            .fill(brand.surfacePrimaryBorder)
            .frame(height: 1 / displayScale)
            .padding(.leading, SessionsSpacing.md + (leadingGlyph ? column + SessionsSpacing.md : 0))
            .accessibilityHidden(true)
    }
}

/// Highlights the row while it's pressed, as a list row does.
private struct FooterRowButtonStyle: ButtonStyle {
    @Environment(\.brandTheme) private var brand

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? brand.surfacePrimaryText.opacity(0.08) : .clear)
    }
}

/// A policy: a hosted one opens natively; one kept on the business's own
/// site opens in the browser.
private struct PolicyFooterRow: View {
    let handle: String
    let policy: PolicyLink

    var body: some View {
        switch policy.destination {
        case .hosted(let slug):
            NavigationLink {
                BusinessPolicyScreen(handle: handle, slug: slug, label: policy.label)
            } label: {
                FooterRow(title: policy.label, accessory: .chevron)
            }
            .buttonStyle(FooterRowButtonStyle())
        case .external(let url):
            Link(destination: url) {
                FooterRow(title: policy.label, accessory: .external)
            }
            .buttonStyle(FooterRowButtonStyle())
        }
    }
}

/// A social link: the platform's own mark in full colour (the bundled vector
/// glyph, else the web's raster) or, with neither, a generic glyph in the
/// brand's accent; its name, and the handle or domain it opens.
private struct SocialFooterRow: View {
    let link: SocialLink
    let origin: URL

    @Environment(\.displayScale) private var displayScale
    @Environment(\.openURL) private var openURL
    @Environment(\.brandTheme) private var brand
    @ScaledMetric(relativeTo: .body) private var column = FooterMetrics.glyph
    @ScaledMetric(relativeTo: .body) private var mark = FooterMetrics.mark

    var body: some View {
        Button {
            openURL(link.url)
        } label: {
            FooterRow(
                title: link.label,
                value: link.displayText == link.label ? nil : link.displayText,
                accessory: .external
            ) {
                glyph
                    .frame(width: mark, height: mark)
                    .frame(width: column)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(FooterRowButtonStyle())
    }

    @ViewBuilder
    private var glyph: some View {
        let fallback = Image(systemName: link.platform == "website" ? "globe" : "link")
            .font(SessionsTypography.rowTitle.weight(.medium))
            .foregroundStyle(brand.accentTextColor)
        if let name = SocialLinks.bundledIconName(platform: link.platform) {
            Image.sessionsBrandGlyph(name).resizable().scaledToFit()
        } else if let url = SocialLinks.iconURL(platform: link.platform, origin: origin, pointSize: Int(mark.rounded(.up)), scale: displayScale) {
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

/// "Follow along": a row of round, accent-tinted wells, each holding the
/// platform's own mark in full colour (the bundled vector glyph, else the
/// web's raster) or, with neither, a generic glyph in the brand's accent —
/// never greyed out. Each is named by its label for VoiceOver and opens the
/// link; the wells are the 44 pt targets. The business footer's and the
/// staff profile's.
public struct SocialIconRow: View {
    let links: [SocialLink]
    let origin: URL

    public init(links: [SocialLink], origin: URL) {
        self.links = links
        self.origin = origin
    }

    @Environment(\.displayScale) private var displayScale
    @Environment(\.openURL) private var openURL
    @Environment(\.brandTheme) private var brand

    public var body: some View {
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

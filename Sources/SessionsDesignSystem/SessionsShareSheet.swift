#if os(iOS)
import MessageUI
import SwiftUI
import UIKit

/// One way out of a share sheet: what's handed over, and how.
public struct SessionsShareWay: Identifiable {
    public enum Glyph {
        /// An SF Symbol, drawn in the sheet's ink.
        case symbol(String)
        /// A brand's own mark (`Image.sessionsBrandGlyph`), on a white tile.
        case brand(String)
    }

    public let id: String
    public let label: String
    public let glyph: Glyph
    /// Badges the copy glyph on the thing it copies.
    public let copies: Bool
    /// Badges the share glyph on the thing it hands to another app (Share PDF).
    public let shares: Bool
    public let disabled: Bool
    public let action: () -> Void

    public init(
        id: String, label: String, glyph: Glyph, copies: Bool = false, shares: Bool = false,
        disabled: Bool = false, action: @escaping () -> Void
    ) {
        self.id = id
        self.label = label
        self.glyph = glyph
        self.copies = copies
        self.shares = shares
        self.disabled = disabled
        self.action = action
    }
}

/// A share sheet in the shape the menu audit settled on: the share as it will
/// arrive — a sent message's link preview — on top, then one row of ways out,
/// the system share sheet last. The sheet stands as tall as its content. The
/// web's `ShareSheet` and Android's
/// `SessionsShareSheet` (`core.design`).
public struct SessionsShareSheet<Preview: View, Footer: View>: View {
    let heading: String
    let preview: Preview
    let ways: [SessionsShareWay]
    let footer: Footer
    @State private var contentHeight: CGFloat = 480

    public init(
        heading: String, ways: [SessionsShareWay],
        @ViewBuilder preview: () -> Preview,
        @ViewBuilder footer: () -> Footer = { EmptyView() }
    ) {
        self.heading = heading
        self.ways = ways
        self.preview = preview()
        self.footer = footer()
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: SessionsSpacing.xl) {
                    preview
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: SessionsSpacing.xs) {
                            ForEach(ways) { way in
                                SessionsShareWayButton(way: way)
                            }
                        }
                        .padding(.horizontal, SessionsSpacing.xs)
                    }
                    .scrollClipDisabled()
                    footer
                }
                .padding(.horizontal, SessionsSpacing.lg)
                .padding(.bottom, SessionsSpacing.lg)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle(heading)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { SessionsCloseToolbarItem() }
        }
        .presentationDetents([.height(contentHeight + 64), .large])
        .presentationDragIndicator(.visible)
    }

    public static var heading: String { L10n.string("share.heading") }
}

/// The share as it will arrive: a sent message's link preview — the card on
/// top, the title and the host under it — in a bubble, tail at the corner, on
/// a quiet chat stage. `image` is the link's own preview (its page's
/// `og:image`); `media` stands in for it (a live drawing of the same card).
public struct SessionsLinkPreviewBubble<Media: View>: View {
    let image: URL?
    let title: String
    let url: URL?
    let media: Media
    @Environment(\.colorScheme) private var colorScheme

    public init(image: URL?, title: String, url: URL?, @ViewBuilder media: () -> Media) {
        self.image = image
        self.title = title
        self.url = url
        self.media = media()
    }

    public var body: some View {
        HStack {
            Spacer(minLength: SessionsSpacing.xxl)
            VStack(alignment: .leading, spacing: 0) {
                Color.clear
                    .aspectRatio(1200 / 630, contentMode: .fit)
                    .overlay {
                        if let image {
                            AsyncImage(url: image) { phase in
                                if let loaded = phase.image {
                                    loaded.resizable().scaledToFill()
                                } else {
                                    media
                                }
                            }
                        } else {
                            media
                        }
                    }
                    .clipped()
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    if let host = url?.host() {
                        Text(host.hasPrefix("www.") ? String(host.dropFirst(4)) : host)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(UnevenRoundedRectangle(
                topLeadingRadius: 18, bottomLeadingRadius: 18, bottomTrailingRadius: 6, topTrailingRadius: 18,
                style: .continuous))
            .shadow(color: .black.opacity(colorScheme == .dark ? 0 : 0.1), radius: 12, y: 6)
            .frame(maxWidth: 360)
        }
        .padding(SessionsSpacing.lg)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

extension SessionsLinkPreviewBubble where Media == Color {
    /// No stand-in: a quiet tile until the preview loads.
    public init(image: URL?, title: String, url: URL?) {
        self.init(image: image, title: title, url: url) { Color.primary.opacity(0.06) }
    }
}

/// The ways out for a link, in order: Copy link, Messages where the device
/// can text, WhatsApp, Facebook, X, Email, and the system share sheet last —
/// as many as fit go in the row itself, so More is for the rest. Each app
/// opens through its universal link, so it opens the app where it's
/// installed and the site where it isn't.
@MainActor
public enum SessionsLinkShareWays {
    public static func ways(
        url: URL, title: String,
        copied: @escaping () -> Void,
        open: @escaping (URL) -> Void,
        more: @escaping () -> Void,
        extra: [SessionsShareWay] = []
    ) -> [SessionsShareWay] {
        let text = "\(title) \(url.absoluteString)"
        func query(_ base: String, _ items: [(String, String)]) -> URL {
            var components = URLComponents(string: base)!
            components.queryItems = items.map { URLQueryItem(name: $0.0, value: $0.1) }
            return components.url!
        }
        var ways: [SessionsShareWay] = [
            SessionsShareWay(id: "copy", label: L10n.string("share.copyLink"), glyph: .symbol("link"), copies: true) {
                UIPasteboard.general.url = url
                copied()
            },
        ]
        if MFMessageComposeViewController.canSendText() {
            ways.append(SessionsShareWay(id: "message", label: L10n.string("share.message"), glyph: .symbol("message")) {
                open(query("sms:", [("body", text)]))
            })
        }
        ways.append(contentsOf: extra)
        ways.append(contentsOf: [
            SessionsShareWay(id: "whatsapp", label: "WhatsApp", glyph: .brand("social-whatsapp")) {
                open(query("https://wa.me/", [("text", text)]))
            },
            SessionsShareWay(id: "facebook", label: "Facebook", glyph: .brand("social-facebook")) {
                open(query("https://www.facebook.com/sharer/sharer.php", [("u", url.absoluteString)]))
            },
            SessionsShareWay(id: "x", label: "X", glyph: .brand("social-x")) {
                open(query("https://x.com/intent/post", [("text", title), ("url", url.absoluteString)]))
            },
            SessionsShareWay(id: "email", label: L10n.string("share.email"), glyph: .symbol("envelope")) {
                open(query("mailto:", [("subject", title), ("body", "\(title)\n\(url.absoluteString)")]))
            },
            SessionsShareWay(id: "more", label: L10n.string("share.more"), glyph: .symbol("ellipsis"), action: more),
        ])
        return ways
    }

    /// "Share": the one menu or toolbar item that opens a share sheet.
    public static var actionLabel: String { L10n.string("share.action") }
    /// "Link copied": a copy's toast.
    public static var linkCopied: String { L10n.string("share.linkCopied") }
}

/// One way out: the glyph in a circle (the copy glyph as a badge on a copy),
/// the label under it. Presses in a little.
struct SessionsShareWayButton: View {
    let way: SessionsShareWay

    var body: some View {
        Button(action: way.action) {
            VStack(spacing: SessionsSpacing.sm) {
                ZStack(alignment: .bottomTrailing) {
                    Group {
                        switch way.glyph {
                        case .symbol(let name):
                            Image(systemName: name)
                                .font(.title3.weight(.medium))
                                .frame(width: 54, height: 54)
                                .background(Color.primary.opacity(0.06), in: Circle())
                        case .brand(let name):
                            Image.sessionsBrandGlyph(name)
                                .resizable().scaledToFit()
                                .frame(width: 28, height: 28)
                                .frame(width: 54, height: 54)
                                .background(Color.white, in: Circle())
                        }
                    }
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
                    if way.copies || way.shares {
                        Image(systemName: way.copies ? "doc.on.doc" : "square.and.arrow.up")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Color(.systemBackground))
                            .frame(width: 21, height: 21)
                            .background(Color.accentColor, in: Circle())
                            .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 2))
                            .offset(x: 4, y: 2)
                    }
                }
                Text(way.label)
                    .font(.caption)
                    .foregroundStyle(.primary.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 70)
            .opacity(way.disabled ? 0.4 : 1)
        }
        .buttonStyle(ShareWayPressStyle())
        .disabled(way.disabled)
        .accessibilityLabel(way.label)
    }
}

private struct ShareWayPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

/// The system share sheet, shown as an ordinary sheet (no popover anchor).
public struct SessionsActivitySheet: UIViewControllerRepresentable {
    let items: [Any]

    public init(items: [Any]) { self.items = items }

    public func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    public func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#endif

#if os(iOS)
import SessionsDesignSystem
import SwiftUI

/// What a public link's share sheet shows: its title and, for a session,
/// the link card a messaging app will unfurl, drawn live.
public struct LinkSharePreview: Sendable, Hashable {
    public var title: String
    /// The session's link card.
    public var card: SessionsLinkCardContent?
    /// The page's own photo, shown in the card's place when there is none
    /// to draw (the web's `LinkPreviewPhoto`).
    public var photoURL: URL?

    public init(title: String, card: SessionsLinkCardContent? = nil, photoURL: URL? = nil) {
        self.title = title
        self.card = card
        self.photoURL = photoURL
    }
}

/// Share a public link — a session's page: the share as it will arrive (the
/// link preview a messaging app shows) on top, then Copy link, Messages,
/// WhatsApp, Facebook, X, Email and the system share sheet last. Built from
/// SessionsDesignSystem's `SessionsShareSheet`, which Cue's plan sheet uses
/// too.
public struct LinkShareSheet: View {
    let url: URL
    let preview: LinkSharePreview

    @Environment(\.toastCenter) private var toasts
    @Environment(\.openURL) private var openURL
    @State private var sharing = false

    public init(url: URL, preview: LinkSharePreview) {
        self.url = url
        self.preview = preview
    }

    /// "Share": the one menu or toolbar item that opens this sheet.
    public static var actionLabel: String { SessionsLinkShareWays.actionLabel }

    public var body: some View {
        SessionsShareSheet(
            heading: SessionsShareSheet<EmptyView, EmptyView>.heading,
            ways: SessionsLinkShareWays.ways(
                url: url, title: preview.title,
                copied: { toasts.show(SessionsLinkShareWays.linkCopied) },
                open: { openURL($0) },
                more: { sharing = true })
        ) {
            SessionsLinkPreviewBubble(title: preview.title, url: url) {
                if let card = preview.card {
                    SessionsLinkCard(content: card)
                } else {
                    AsyncImage(url: preview.photoURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color.primary.opacity(0.06)
                    }
                }
            }
        }
        .sheet(isPresented: $sharing) {
            SessionsActivitySheet(items: [url])
                .presentationDetents([.medium, .large])
                .ignoresSafeArea()
        }
    }
}
#endif

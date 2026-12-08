#if canImport(SafariServices) && os(iOS)
import SafariServices
import SwiftUI

/// A web page in the in-app browser. Use it for a Sessions link the app
/// claimed as a universal link but has no screen for: `openURL` could route it
/// straight back into the app that claimed it, where an in-app browser never
/// re-routes the page it was opened with. Any other outside link (a
/// business's website, a social profile) keeps using `openURL`.
public struct SessionsSafariView: UIViewControllerRepresentable {
    let url: URL

    public init(url: URL) {
        self.url = url
    }

    public func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    public func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

/// A link waiting to open in `SessionsSafariView`, for `.sheet(item:)`.
public struct BrowserLink: Identifiable, Hashable, Sendable {
    public let url: URL
    public var id: String { url.absoluteString }

    public init(url: URL) {
        self.url = url
    }
}
#endif

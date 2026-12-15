import Foundation
import Observation
import SwiftUI
import SessionsDesignSystem
#if canImport(WebKit) && canImport(UIKit)
import WebKit
#endif

/// Whether a business lets a signed-out buyer check out, and the bot-challenge
/// site key their checkout has to pass — read off the booking queries'
/// `business.guestCheckoutEnabled` and `services.botChallenge.siteKey`.
public struct GuestCheckoutPolicy: Sendable, Hashable {
    public let enabled: Bool
    /// Null when the platform hasn't configured a challenge; the server then
    /// doesn't ask for a token.
    public let siteKey: String?

    public init(enabled: Bool, siteKey: String?) {
        self.enabled = enabled
        self.siteKey = siteKey
    }

    public static let disabled = GuestCheckoutPolicy(enabled: false, siteKey: nil)
}

/// `services { botChallenge { siteKey } }`, selected by the booking queries.
public struct BotChallengeServices: Decodable, Sendable {
    public struct BotChallenge: Decodable, Sendable {
        public let siteKey: String?
    }

    public let botChallenge: BotChallenge
}

/// A signed-out buyer's details at a business that takes guests: their name
/// and email, and the token the bot challenge hands back. The web's guest
/// fields, for the native checkout sheets.
@MainActor
@Observable
public final class GuestBuyer {
    public var name = ""
    public var email = ""
    /// The current challenge token — single use, so a failed checkout asks
    /// for a fresh one (`resetChallenge`).
    public private(set) var challengeToken: String?
    /// Bumped to reload the challenge after its token was spent.
    public private(set) var challengeGeneration = 0
    public let siteKey: String?

    public init(siteKey: String?) {
        self.siteKey = siteKey?.isEmpty == false ? siteKey : nil
    }

    /// Enough to check out: an email, and a token when a challenge is armed.
    public var isComplete: Bool {
        hasEmail && (siteKey == nil || challengeToken != nil)
    }

    /// The details are in but the challenge hasn't handed back a token yet —
    /// the one case where the checkout button is disabled for a reason the
    /// person cannot see, since the challenge itself stays invisible until it
    /// needs them.
    public var isAwaitingChallenge: Bool {
        hasEmail && siteKey != nil && challengeToken == nil
    }

    private var hasEmail: Bool {
        email.trimmingCharacters(in: .whitespaces).contains("@")
    }

    public func receiveToken(_ token: String?) {
        challengeToken = token
    }

    /// Asks the challenge for a new token — after one was spent on a
    /// checkout that didn't complete.
    public func resetChallenge() {
        challengeToken = nil
        challengeGeneration += 1
    }

    /// The checkout's `buyer`, with the challenge token.
    public var input: BuyerInput {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        return BuyerInput(
            email: email.trimmingCharacters(in: .whitespaces),
            name: trimmedName.isEmpty ? nil : trimmedName,
            botChallengeToken: challengeToken
        )
    }

    /// Just the email, for a preview: prices a returning guest the way
    /// checkout will, without spending the challenge token.
    var previewInput: BuyerInput? {
        let trimmed = email.trimmingCharacters(in: .whitespaces)
        return trimmed.contains("@") ? BuyerInput(email: trimmed, createAccount: nil) : nil
    }
}

/// Name, email and the bot challenge for a guest checkout.
public struct GuestBuyerForm: View {
    @Bindable var guest: GuestBuyer
    @Environment(VerticalsHost.self) private var host

    public init(guest: GuestBuyer) {
        self.guest = guest
    }

    public var body: some View {
        // No promise of an account here: the confirmation offers one, and
        // makes it only if the guest asks (`GuestAccountOffer`).
        SessionsFormSection(L10n.string("guest.heading")) {
            SessionsFieldGroup([
                SessionsField(id: "guest.name", label: L10n.string("guest.name"), kind: .name, text: $guest.name),
                SessionsField(id: "guest.email", label: L10n.string("guest.email"), kind: .email, text: $guest.email),
            ])
            if let siteKey = guest.siteKey {
                BotChallengeView(origin: host.webOrigin, siteKey: siteKey) { guest.receiveToken($0) }
                    .id(guest.challengeGeneration)
                // The challenge is invisible until it needs a tap, so while it
                // is still working the button below is disabled for a reason
                // nothing on screen gives. Say what is happening rather than
                // leaving someone tapping a dead button.
                if guest.isAwaitingChallenge {
                    HStack(spacing: SessionsSpacing.sm) {
                        ProgressView().controlSize(.small)
                        Text(L10n.string("guest.verifying"))
                    }
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .padding(.horizontal, SessionsSpacing.xs)
                }
            }
        }
    }
}

/// The bot challenge for a guest checkout. The provider only validates on
/// Sessions' own hosts, and a native request (no Origin) is held to it, so
/// this loads `go.sessions.*/native/bot-challenge` in a web view and takes the
/// token the page posts back. The page runs `interaction-only`, reporting its
/// height, so the view stays zero-height unless the challenge needs a tap.
public struct BotChallengeView: View {
    let origin: URL
    let siteKey: String
    let onToken: @MainActor (String?) -> Void
    @State private var height: CGFloat = 0
    /// The scheme the screen resolved — the brand's when it forces one — so
    /// the provider's box draws dark on a dark business.
    @Environment(\.colorScheme) private var colorScheme

    public init(origin: URL, siteKey: String, onToken: @escaping @MainActor (String?) -> Void) {
        self.origin = origin
        self.siteKey = siteKey
        self.onToken = onToken
    }

    public var body: some View {
        #if canImport(WebKit) && canImport(UIKit)
        ChallengeWebView(url: url, onToken: onToken, onHeight: { height = $0 })
            .frame(height: height)
            .accessibilityHidden(height == 0)
        #else
        EmptyView()
        #endif
    }

    private var url: URL {
        var components = URLComponents(url: origin.appending(path: "native/bot-challenge"), resolvingAgainstBaseURL: false)!
        // Keep whatever the origin already carries (a preview's routing token).
        components.queryItems = (components.queryItems ?? []) + [
            URLQueryItem(name: "siteKey", value: siteKey),
            URLQueryItem(name: "theme", value: colorScheme == .dark ? "dark" : "light"),
        ]
        return components.url!
    }
}

#if canImport(WebKit) && canImport(UIKit)
private struct ChallengeWebView: UIViewRepresentable {
    let url: URL
    let onToken: @MainActor (String?) -> Void
    let onHeight: @MainActor (CGFloat) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onToken: onToken, onHeight: onHeight)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(context.coordinator, name: "sessionsBotChallenge")
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.isScrollEnabled = false
        view.load(URLRequest(url: url))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "sessionsBotChallenge")
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        let onToken: @MainActor (String?) -> Void
        let onHeight: @MainActor (CGFloat) -> Void

        init(onToken: @escaping @MainActor (String?) -> Void, onHeight: @escaping @MainActor (CGFloat) -> Void) {
            self.onToken = onToken
            self.onHeight = onHeight
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
            switch type {
            case "token":
                let token = body["token"] as? String
                MainActor.assumeIsolated { onToken(token) }
            case "size":
                let height = (body["height"] as? NSNumber).map { CGFloat(truncating: $0) } ?? 0
                MainActor.assumeIsolated { onHeight(height) }
            default:
                break
            }
        }
    }
}
#endif

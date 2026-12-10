import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - The collapsing resource header

/// Whether a resource page's large header is on screen, shared between the
/// header in the page's content and the small title in its bar.
@MainActor
@Observable
public final class SessionsResourceHeaderState {
    /// The large header has scrolled mostly out of sight.
    public var collapsed = false
    /// A `SessionsResourceHeader` is mounted. False while the page shows its
    /// loading, error or empty state instead, so the bar names the page.
    public var headerPresent = false

    public init() {}

    /// The bar carries the name: no large header is mounted, or it has
    /// scrolled away. Exactly one of the two is the page's heading.
    public var showsBarTitle: Bool { !headerPresent || collapsed }
}

/// The top of a resource page — a customer, a session, a league, a team:
/// its media, its name and one identifying line, large, at the head of
/// the scrolling content. As it scrolls under the bar, the bar takes over
/// with the name and a small media mark (`sessionsResourceTitle`), so the
/// name is never in the bar and in a card under it at once. AGENTS.md,
/// "Headings and sheets": native resource pages open with a large header
/// that collapses.
///
/// Put it first in the page's `ScrollView` or `List` (in a `List`, as a row
/// with a clear background and no insets), and give the page
/// `.sessionsResourceTitle(_:media:)`. Anything the page shows beside the
/// name (badges, facts, its primary button) goes in `accessory`.
public struct SessionsResourceHeader<Media: View, Accessory: View>: View {
    @Environment(SessionsResourceHeaderState.self) private var state: SessionsResourceHeaderState?

    private let title: String
    private let subtitle: String?
    private let media: Media
    private let accessory: Accessory

    public init(
        _ title: String,
        subtitle: String? = nil,
        @ViewBuilder media: () -> Media,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.title = title
        self.subtitle = subtitle.flatMap { $0.isEmpty ? nil : $0 }
        self.media = media()
        self.accessory = accessory()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            media
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                Text(title)
                    .font(SessionsTypography.pageTitle)
                    .fixedSize(horizontal: false, vertical: true)
                    // The heading while it's on screen; the bar's title
                    // takes the trait once this has scrolled away.
                    .accessibilityAddTraits(state?.collapsed == true ? [] : .isHeader)
                    // The bar's title takes over once the name has scrolled
                    // mostly out of sight.
                    .onScrollVisibilityChange(threshold: 0.4) { visible in
                        guard let state, state.collapsed == visible else { return }
                        withAnimation(.easeInOut(duration: 0.2)) {
                            state.collapsed = !visible
                        }
                    }
                if let subtitle {
                    Text(subtitle)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            accessory
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { state?.headerPresent = true }
        .onDisappear {
            // Swapped for a loading or error state (or recycled by a lazy
            // list far below): the bar takes the name back.
            state?.headerPresent = false
        }
    }
}

public extension SessionsResourceHeader where Accessory == EmptyView {
    init(_ title: String, subtitle: String? = nil, @ViewBuilder media: () -> Media) {
        self.init(title, subtitle: subtitle, media: media) { EmptyView() }
    }
}

public extension SessionsResourceHeader where Media == EmptyView, Accessory == EmptyView {
    init(_ title: String, subtitle: String? = nil) {
        self.init(title, subtitle: subtitle, media: { EmptyView() }) { EmptyView() }
    }
}

/// The media for a resource with no picture of its own: its section's symbol
/// on an accent tile, the iPhone twin of the web's `IconTile` in its accent
/// tone (an empty state's subdued tile is `SessionsIconTile`). Sized by the
/// frame it's given (64 in the header, 24 as the bar's mark).
public struct SessionsResourceIconTile: View {
    private let systemImage: String

    public init(systemImage: String) {
        self.systemImage = systemImage
    }

    public var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            RoundedRectangle(cornerRadius: side * 0.24, style: .continuous)
                .fill(Color.sessionsAccent.opacity(0.14))
                .overlay {
                    Image(systemName: systemImage)
                        .font(.system(size: side * 0.46, weight: .semibold))
                        .foregroundStyle(Color.sessionsAccent)
                }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

public extension View {
    /// The bar of a page that opens with a `SessionsResourceHeader`: an
    /// inline title that stays empty while the large header is on screen and
    /// shows the name with a small media mark once it has scrolled away, or
    /// whenever the page has no header mounted (loading, error, empty).
    /// The title is still the page's `navigationTitle`, so the next page's
    /// back button names it, or says `Back` when it's long
    /// (`sessionsBackButtonTitle(fitting:)`).
    func sessionsResourceTitle<Mark: View>(
        _ title: String,
        @ViewBuilder mark: () -> Mark
    ) -> some View {
        modifier(SessionsResourceTitleModifier(title: title, mark: mark()))
    }

    /// `sessionsResourceTitle` with no media mark.
    func sessionsResourceTitle(_ title: String) -> some View {
        modifier(SessionsResourceTitleModifier(title: title, mark: EmptyView()))
    }
}

private struct SessionsResourceTitleModifier<Mark: View>: ViewModifier {
    let title: String
    let mark: Mark
    @State private var state = SessionsResourceHeaderState()

    func body(content: Content) -> some View {
        content
            .environment(state)
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: SessionsSpacing.sm) {
                        mark
                            .frame(width: 24, height: 24)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .accessibilityHidden(true)
                        Text(title)
                            .font(SessionsTypography.rowTitleStrong)
                            .lineLimit(1)
                    }
                    .opacity(state.showsBarTitle ? 1 : 0)
                    .accessibilityHidden(!state.showsBarTitle)
                    .accessibilityAddTraits(state.showsBarTitle ? .isHeader : [])
                }
                .sharedBackgroundVisibility(.hidden)
            }
            .sessionsBackButtonTitle(fitting: title)
    }
}

// MARK: - The back button

/// Past this many characters a page's name is too long for the back button
/// of the page it opens, which then says `Back` (AGENTS.md, "Headings and
/// sheets": the back button names the parent, or says Back when the parent's
/// name is meaningfully longer).
public let sessionsBackTitleLimit = 16

public extension View {
    /// The back button the next page shows: this page's title when it's
    /// short, the system's `Back` when it's longer than
    /// `sessionsBackTitleLimit` characters.
    func sessionsBackButtonTitle(fitting title: String) -> some View {
        #if canImport(UIKit) && !os(watchOS)
        background {
            SessionsBackButtonDisplayMode(generic: title.count > sessionsBackTitleLimit)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        #else
        self
        #endif
    }
}

#if canImport(UIKit) && !os(watchOS)
/// Sets the hosting page's `backButtonDisplayMode`, which SwiftUI doesn't
/// expose: `.generic` draws `Back` (localized by the system) on the page
/// pushed above it.
private struct SessionsBackButtonDisplayMode: UIViewControllerRepresentable {
    let generic: Bool

    func makeUIViewController(context: Context) -> Controller {
        Controller()
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.generic = generic
        controller.apply()
    }

    final class Controller: UIViewController {
        var generic = false

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            apply()
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            apply()
        }

        /// The page is the ancestor the navigation controller holds.
        func apply() {
            var page: UIViewController? = parent
            while let current = page, current.parent != nil, !(current.parent is UINavigationController) {
                page = current.parent
            }
            guard let page, page.parent is UINavigationController else { return }
            page.navigationItem.backButtonDisplayMode = generic ? .generic : .default
        }
    }
}
#endif

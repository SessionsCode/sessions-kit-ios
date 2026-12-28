import OSLog
import SwiftUI

public enum LoadStatus<Value>: Sendable where Value: Sendable {
    case idle
    case loading
    case loaded(Value)
    case failed(String)

    /// Nothing loaded and nothing in flight — a model that was never loaded,
    /// or whose load was cancelled because its view left the hierarchy (see
    /// `Error.isCancellation`). A screen's `.task` loads when this is true.
    public var needsLoad: Bool {
        if case .idle = self { return true }
        return false
    }

    /// `preview` while nothing has arrived yet (idle or loading), nil once the
    /// value or a failure has. What a list row knew about a screen draws only
    /// until the screen's own answer — fresh or kept — is in: a model keeps
    /// the row's preview beside its status, never as a stand-in `.loaded`,
    /// which every action and intent reads as real.
    public func previewing<Preview>(_ preview: Preview?) -> Preview? {
        switch self {
        case .idle, .loading: preview
        case .loaded, .failed: nil
        }
    }
}

/// Switches a screen between its skeleton, its content, its empty state and
/// its error state.
///
/// Pass a `skeleton` built from the loaded screen's own layout — the same
/// sections, the same rows, fed placeholder data and drawn with `.skeleton()`
/// — so the swap to content moves nothing. The error state fills the same
/// frame the content would, so a failure never collapses the screen. When
/// the status is `.idle` — a load cancelled by a tab or carousel change — it
/// calls `retry` to load again, so pass one.
public struct LoadingView<Value: Sendable, Content: View, Empty: View, Skeleton: View>: View {
    private let status: LoadStatus<Value>
    private let isEmpty: (Value) -> Bool
    private let content: (Value) -> Content
    private let empty: () -> Empty
    private let skeleton: () -> Skeleton
    private let retry: (@MainActor () -> Void)?

    public init(
        _ status: LoadStatus<Value>,
        isEmpty: @escaping (Value) -> Bool = { _ in false },
        retry: (@MainActor () -> Void)? = nil,
        @ViewBuilder content: @escaping (Value) -> Content,
        @ViewBuilder empty: @escaping () -> Empty,
        @ViewBuilder skeleton: @escaping () -> Skeleton
    ) {
        self.status = status
        self.isEmpty = isEmpty
        self.retry = retry
        self.content = content
        self.empty = empty
        self.skeleton = skeleton
    }

    public var body: some View {
        ZStack {
            switch status {
            case .idle, .loading:
                skeleton()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .transition(.opacity)
            case .loaded(let value):
                Group {
                    if isEmpty(value) { empty() } else { content(value) }
                }
                .transition(.opacity)
            case .failed:
                // The raw error is deliberately not surfaced — models stash
                // technical detail in `.failed(message)`; people get a
                // friendly, recoverable state in the content's footprint.
                SessionsErrorState(retry: retry)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
            }
        }
        .animation(SessionsMotion.swap, value: phase)
        // A load cancelled because its view left the hierarchy goes back to
        // `.idle` (see `Error.isCancellation`); when the view returns, run it
        // again rather than leaving the skeleton up. A model that is already
        // loading, loaded or failed is left alone, so this never doubles a
        // load the screen started itself.
        .task(id: isIdle) {
            if isIdle { retry?() }
        }
        // What the model kept of the failure goes to the log, since the
        // screen shows only the standard copy (#5513).
        .onChange(of: failure, initial: true) { _, failure in
            guard let failure else { return }
            loadingLog.error("Showing the load error state: \(failure, privacy: .public)")
        }
    }

    private var failure: String? {
        if case .failed(let message) = status { return message }
        return nil
    }

    private var isIdle: Bool {
        if case .idle = status { return true }
        return false
    }

    private var phase: Int {
        switch status {
        case .idle, .loading: return 0
        case .loaded: return 1
        case .failed: return 2
        }
    }
}

public extension LoadingView where Skeleton == SkeletonList {
    /// The generic-list fallback. Prefer the `skeleton:` initializer with the
    /// screen's own shape; this exists so older call sites keep compiling.
    init(
        _ status: LoadStatus<Value>,
        isEmpty: @escaping (Value) -> Bool = { _ in false },
        retry: (@MainActor () -> Void)? = nil,
        @ViewBuilder content: @escaping (Value) -> Content,
        @ViewBuilder empty: @escaping () -> Empty
    ) {
        self.init(status, isEmpty: isEmpty, retry: retry, content: content, empty: empty) {
            SkeletonList()
        }
    }
}

/// The designed "couldn't load" state: an icon, a friendly title and line, and
/// a Try again button when the screen can retry. Copy is localized in the
/// design system, so every app says the same thing.
public struct SessionsErrorState: View {
    private let title: LocalizedStringKey?
    private let message: LocalizedStringKey?
    private let isRetrying: Bool
    private let retry: (@MainActor () -> Void)?

    /// Leave `title` and `message` nil for the standard load-failure copy.
    /// `isRetrying` keeps the state in place with Try again spinning while
    /// the next try runs, so a VoiceOver user's focus stays on the button
    /// they pressed rather than falling off a view swapped for a skeleton.
    public init(
        title: LocalizedStringKey? = nil,
        message: LocalizedStringKey? = nil,
        isRetrying: Bool = false,
        retry: (@MainActor () -> Void)? = nil
    ) {
        self.title = title
        self.message = message
        self.isRetrying = isRetrying
        self.retry = retry
    }

    public var body: some View {
        ContentUnavailableView {
            Label {
                if let title { Text(title) } else { Text("loadError.title", bundle: .module) }
            } icon: {
                Image(systemName: "wifi.exclamationmark")
            }
        } description: {
            if let message { Text(message) } else { Text("loadError.message", bundle: .module) }
        } actions: {
            if let retry {
                Button {
                    retry()
                } label: {
                    Text("loadError.retry", bundle: .module)
                }
                .buttonStyle(.sessions(.primary, isLoading: isRetrying, fullWidth: false))
                .disabled(isRetrying)
            }
        }
    }
}

public extension SessionsErrorState {
    /// The standard failure copy as one sentence, for a VoiceOver
    /// announcement when the state replaces content in place (a map inside a
    /// sheet) rather than arriving as a screen of its own.
    static var standardAnnouncement: String {
        "\(L10n.string("loadError.title")). \(L10n.string("loadError.message"))"
    }
}

/// The designed empty state for a list, card or screen. Copy follows the
/// empty-state rules: say what is missing and what to do, no "yet", no
/// terminal punctuation.
public struct SessionsEmptyState<Actions: View>: View {
    private let title: String
    private let message: String?
    private let systemImage: String
    private let symbolTint: Color?
    private let compact: Bool
    private let actions: Actions

    /// `compact` draws the state inside a card in a list (left-aligned with
    /// the rows it replaces) instead of filling the screen. `symbolTint`
    /// colours only the symbol, never the tile: a failed load passes
    /// `.sessionsCriticalText`, as the web's `ErrorState` keeps its error
    /// glyph critical on the same neutral tile.
    public init(
        _ title: String,
        message: String? = nil,
        systemImage: String,
        symbolTint: Color? = nil,
        compact: Bool = false,
        @ViewBuilder actions: () -> Actions
    ) {
        self.title = title
        self.message = message
        self.systemImage = systemImage
        self.symbolTint = symbolTint
        self.compact = compact
        self.actions = actions()
    }

    public var body: some View {
        if compact {
            HStack(alignment: .top, spacing: SessionsSpacing.md) {
                SessionsIconTile(systemImage: systemImage, size: SessionsIconTile.rowSize, tint: symbolTint)
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    Text(title).font(SessionsTypography.rowTitle)
                    if let message {
                        Text(message)
                            .font(SessionsTypography.rowSubtitle)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                    actions
                }
                Spacer(minLength: 0)
            }
            .sessionsCardSurface()
            .accessibilityElement(children: .combine)
        } else {
            ContentUnavailableView {
                Label {
                    Text(title)
                } icon: {
                    SessionsIconTile(systemImage: systemImage, tint: symbolTint)
                }
            } description: {
                if let message { Text(message) }
            } actions: {
                actions
            }
        }
    }
}

/// An empty state's symbol on its tile, the iPhone twin of the web's
/// `IconTile` inside `EmptyState`: a round wash of the surface's ink at 6%,
/// the symbol at 45% of the tile in the subdued text colour. `screenSize`
/// (112) is the web's full empty state (`IconTile` `large`, 7rem);
/// `rowSize` (40) its row form (`small`, 2.5rem). Both scale with Dynamic
/// Type up to 1.35×, as the web's rem sizes follow the reader's font size,
/// then stop, so the title and actions under it stay on screen at the
/// largest sizes. The corner follows the brand's round radius, so a brand
/// that squares its corners squares the tile too. An app with its own page
/// colours (ScoreKeep) passes its `ink` and subdued `tint`. A resource with
/// no picture of its own wears the accent tone instead:
/// `SessionsResourceIconTile`.
public struct SessionsIconTile: View {
    public static let screenSize: CGFloat = 112
    public static let rowSize: CGFloat = 40

    @Environment(\.brandTheme) private var brand
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    private let systemImage: String
    private let size: CGFloat
    private let ink: Color?
    private let tint: Color?

    public init(
        systemImage: String,
        size: CGFloat = SessionsIconTile.screenSize,
        ink: Color? = nil,
        tint: Color? = nil
    ) {
        self.systemImage = systemImage
        self.size = size
        self.ink = ink
        self.tint = tint
    }

    public var body: some View {
        let side = size * min(scale, 1.35)
        Image(systemName: systemImage)
            .resizable()
            .scaledToFit()
            .fontWeight(.regular)
            .frame(width: side * 0.45, height: side * 0.45)
            .foregroundStyle(tint ?? brand.surfacePrimaryTextSubdued)
            .frame(width: side, height: side)
            .background((ink ?? brand.surfacePrimaryText).opacity(0.06), in: brand.radii.roundShape)
            .accessibilityHidden(true)
    }
}

public extension SessionsEmptyState where Actions == EmptyView {
    init(_ title: String, message: String? = nil, systemImage: String, compact: Bool = false) {
        self.init(title, message: message, systemImage: systemImage, compact: compact) { EmptyView() }
    }
}

private let loadingLog = Logger(subsystem: "website.sessions", category: "load")

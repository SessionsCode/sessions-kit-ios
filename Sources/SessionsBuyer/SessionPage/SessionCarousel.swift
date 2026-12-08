#if canImport(UIKit)
import SwiftUI
import SessionsDesignSystem
import SessionsModels
import SessionsVerticals

/// A reference to a session for the swipeable detail carousel.
public struct SessionRef: Identifiable, Hashable {
    public let id: ID
    public let handle: String
    public let title: String
    public let startAt: Date
    public let endAt: Date?
    /// What the schedule row knew, so each page opens on it rather than a
    /// skeleton. Nil from a list that knows only the name and time.
    public var preview: SessionDetailPreview? = nil

    public init(id: ID, handle: String, title: String, startAt: Date, endAt: Date?, preview: SessionDetailPreview? = nil) {
        self.id = id
        self.handle = handle
        self.title = title
        self.startAt = startAt
        self.endAt = endAt
        self.preview = preview
    }
}

/// App-wide presenter for the session carousel — a ``SheetCarouselPresenter``
/// specialised for sessions. The white label hoists it above its `TabView`;
/// Sessions Kit presents what it holds as a sheet.
public typealias CarouselPresenter = SheetCarouselPresenter<SessionRef>

/// Thin wrapper over the shared ``SheetCarousel``: it supplies the
/// session detail card body and the date/time heading. All of the layered
/// presentation/animation/gesture behaviour lives in `SessionsDesignSystem`.
public struct SessionCarouselOverlay: View {
    let sessions: [SessionRef]
    let initialSelection: ID
    var onSelectionChange: (ID) -> Void = { _ in }
    let onDismiss: () -> Void

    public init(
        sessions: [SessionRef],
        initialSelection: ID,
        onSelectionChange: @escaping (ID) -> Void = { _ in },
        onDismiss: @escaping () -> Void
    ) {
        self.sessions = sessions
        self.initialSelection = initialSelection
        self.onSelectionChange = onSelectionChange
        self.onDismiss = onDismiss
    }

    public var body: some View {
        SheetCarousel(
            items: sessions,
            initialSelection: initialSelection,
            // Just the grabber: each card opens on its own heading — the
            // class photo with the title and when set over it, or the title
            // and when where there is no photo.
            header: { _ in .grabberOnly },
            onSelectionChange: onSelectionChange,
            onDismiss: onDismiss
        ) { ref, bottomInset, onPull, onPullEnded in
            SessionDetailView(
                sessionId: ref.id,
                handle: ref.handle,
                title: ref.title,
                showsNavigationTitle: false,
                stickyBottomInset: bottomInset,
                onPull: onPull,
                onPullEnded: onPullEnded,
                preview: ref.preview
            )
        }
    }
}
#endif

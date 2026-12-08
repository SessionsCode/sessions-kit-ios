import SwiftUI

/// The prominent header a session page leads with when the session is more
/// than a booking — the web's `Page` cover (`cover` + `coverContent` and the
/// kicker, title, meta and trailing slots), on native. A paint (a team
/// split, the Polls coral, a photograph) fills the block, a scrim rising
/// from its foot keeps white type legible on any of them, and the content
/// reads its light ink: the semantic colours' dark variants, in either
/// appearance.
///
/// Every slot is optional. `figure` is the cover's own picture of what the
/// session is — a fixture's matchup, a poll's going faces — and the words
/// sit under it: an optional leading `mark`, the `kicker` over the `title`
/// over the `meta`, and `trailing` content at the end of that row.
public struct SessionCover<Paint: View, Figure: View, Mark: View, Trailing: View>: View {
    private let paint: Paint
    private let figure: Figure
    private let mark: Mark
    private let kicker: String?
    private let title: String?
    private let meta: String?
    private let trailing: Trailing

    @Environment(\.brandTheme) private var brand

    public init(
        kicker: String? = nil,
        title: String? = nil,
        meta: String? = nil,
        @ViewBuilder paint: () -> Paint,
        @ViewBuilder figure: () -> Figure = { EmptyView() },
        @ViewBuilder mark: () -> Mark = { EmptyView() },
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.paint = paint()
        self.figure = figure()
        self.mark = mark()
        self.kicker = kicker
        self.title = title
        self.meta = meta
        self.trailing = trailing()
    }

    private var hasWords: Bool { kicker != nil || title != nil || meta != nil }

    public var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            figure
            if hasWords || Mark.self != EmptyView.self || Trailing.self != EmptyView.self {
                HStack(alignment: .center, spacing: SessionsSpacing.md) {
                    mark
                    VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                        if let kicker {
                            Text(kicker).font(SessionsTypography.caption.weight(.semibold)).opacity(0.86)
                        }
                        if let title {
                            Text(title).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                        }
                        if let meta {
                            Text(meta).font(SessionsTypography.caption).opacity(0.86)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    trailing
                }
            }
        }
        .padding(.horizontal, SessionsSpacing.md)
        .padding(.vertical, SessionsSpacing.lg)
        .frame(maxWidth: .infinity)
        // The paint is dark under the type in either appearance.
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .background {
            ZStack {
                paint
                SessionCoverScrim()
            }
            .accessibilityHidden(true)
        }
        .clipShape(RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

/// The legibility scrim every native cover lays over its paint: a dark wash
/// rising from the foot, the web cover's `.Scrim`.
public struct SessionCoverScrim: View {
    public init() {}

    public var body: some View {
        LinearGradient(
            colors: [.black.opacity(0.12), .black.opacity(0.42)],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

/// A status chip printed on a cover ("Final", "Up next"): white on a dark
/// frosted capsule that reads on any paint.
public struct SessionCoverChip: View {
    private let text: String

    public init(_ text: String) {
        self.text = text
    }

    public var body: some View {
        Text(text)
            .font(SessionsTypography.caption.weight(.semibold))
            .padding(.horizontal, SessionsSpacing.sm)
            .padding(.vertical, SessionsSpacing.xs)
            .background(.black.opacity(0.28), in: Capsule())
    }
}

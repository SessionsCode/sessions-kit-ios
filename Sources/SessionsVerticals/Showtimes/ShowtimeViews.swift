import SwiftUI
import SessionsDesignSystem
import SessionsModels

// MARK: - Showtimes block

/// The business's productions with their upcoming showtimes, split into now
/// playing and coming soon — the web's `showtimes` home block. Renders
/// nothing for a business without one.
public struct ShowtimesSection: View {
    private let handle: String?
    private let provided: ShowtimesSectionModel?
    private let blockId: ID?

    @Environment(VerticalsHost.self) private var host
    @State private var owned: ShowtimesSectionModel?
    /// The handle `owned` was made for.
    @State private var ownedHandle: String?

    /// - Parameter blockId: the one home page block to render, where the
    ///   page places it; nil renders every showtimes block.
    public init(handle: String, blockId: ID? = nil) {
        self.handle = handle
        self.provided = nil
        self.blockId = blockId
    }

    /// Renders a model the host loads, so the host can tell whether the
    /// business sells showtimes.
    public init(model: ShowtimesSectionModel, blockId: ID? = nil) {
        self.handle = nil
        self.provided = model
        self.blockId = blockId
    }

    public var body: some View {
        // A VStack, not a Group: `.task` on an empty Group never runs.
        VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
            if let model = provided ?? owned {
                ForEach(model.blocks.filter { blockId == nil || $0.id == blockId }) { block in
                    ShowtimesBlockView(block: block)
                }
            }
        }
        // Made on appear, not in the task, so a kept answer draws on the
        // first frame rather than after a blank one.
        .onAppear { makeOwned() }
        .task(id: handle) {
            guard provided == nil, let model = makeOwned() else { return }
            await model.load()
        }
    }

    /// The model this view loads itself, for the current handle.
    @discardableResult
    private func makeOwned() -> ShowtimesSectionModel? {
        guard let handle, provided == nil else { return nil }
        if let owned, ownedHandle == handle { return owned }
        let model = ShowtimesSectionModel(host: host, handle: handle)
        owned = model
        ownedHandle = handle
        return model
    }
}

private struct ShowtimesBlockView: View {
    let block: ShowtimesBlock

    var body: some View {
        if let production = block.soleProduction {
            // One production in all is drawn as the event it is, not as a
            // "Performances" heading over a one-poster list.
            FeaturedEventView(production: production, eyebrow: block.title)
        } else {
            let title = block.title ?? block.listTerm.heading
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                SectionHeader(title)
                group(L10n.string("showtimes.nowPlaying"), block.nowPlaying, blockTitle: title)
                group(L10n.string("showtimes.comingSoon"), block.comingSoon, blockTitle: title)
            }
        }
    }

    @ViewBuilder
    private func group(_ heading: String, _ productions: [Production], blockTitle: String) -> some View {
        if !productions.isEmpty {
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                // The block is often titled after its only group ("Now playing").
                if heading.localizedCaseInsensitiveCompare(blockTitle) != .orderedSame {
                    Text(heading)
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                ForEach(productions) { production in
                    ProductionCard(production: production)
                }
            }
        }
    }
}

/// How many showtimes a card lists before "All showtimes".
private let showtimeListLimit = 4

struct ProductionCard: View {
    let production: Production

    @Environment(\.brandTheme) private var brand
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            VerticalsLink(production.openRoute) {
                // A one-off's date line sits beside its button instead.
                ProductionHeader(
                    production: production,
                    posterWidth: 72,
                    datesLine: production.isOneOff ? nil : production.runDatesLine
                )
            }
            .buttonStyle(.plain)

            if production.isOneOff {
                let showtime = production.nextShowtime
                // At accessibility sizes the facts and the button stack, the
                // button full width, rather than squeezing side by side.
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: SessionsSpacing.md))
                    : AnyLayout(HStackLayout(spacing: SessionsSpacing.md))
                layout {
                    VStack(alignment: .leading, spacing: 2) {
                        if let line = production.nextDateLine {
                            Text(line)
                                .font(SessionsTypography.rowTitleStrong)
                                .foregroundStyle(brand.surfacePrimaryText)
                        }
                        if let showtime {
                            AccessibilityTags(options: showtime.accessibility)
                        }
                        EventPriceLine(production: production, showtime: showtime)
                    }
                    if !dynamicTypeSize.isAccessibilitySize {
                        Spacer(minLength: 0)
                    }
                    EventActions(production: production, showtime: showtime, fullWidth: dynamicTypeSize.isAccessibilitySize)
                }
            } else if production.showtimes.isEmpty {
                Text(L10n.string("showtimes.none"))
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
            } else {
                VStack(spacing: 0) {
                    ForEach(production.showtimes.prefix(showtimeListLimit)) { showtime in
                        ShowtimeRow(showtime: showtime, title: production.name)
                        if showtime.id != production.showtimes.prefix(showtimeListLimit).last?.id {
                            Divider()
                        }
                    }
                }
                if production.showtimes.count > showtimeListLimit {
                    VerticalsLink(.production(production)) {
                        Text(L10n.string("showtimes.all"))
                            .font(SessionsTypography.rowTitleStrong)
                            .foregroundStyle(brand.accentTextColor)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .sessionsCardSurface(padding: SessionsSpacing.md)
    }
}

struct ProductionHeader: View {
    let production: Production
    let posterWidth: CGFloat
    /// The run's dates, or a one-off's date line; nil shows none.
    let datesLine: String?

    @Environment(\.brandTheme) private var brand

    init(production: Production, posterWidth: CGFloat, datesLine: String?) {
        self.production = production
        self.posterWidth = posterWidth
        self.datesLine = datesLine
    }

    init(production: Production, posterWidth: CGFloat) {
        self.init(production: production, posterWidth: posterWidth, datesLine: production.runDatesLine)
    }

    var body: some View {
        HStack(alignment: .top, spacing: SessionsSpacing.md) {
            Poster(url: production.posterURL, name: production.name, width: posterWidth)
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                Text(production.name)
                    .font(SessionsTypography.rowTitleStrong)
                    .foregroundStyle(brand.surfacePrimaryText)
                    .multilineTextAlignment(.leading)
                if let run = datesLine {
                    Text(run)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                if !production.chips.isEmpty {
                    Text(production.chips.joined(separator: " · "))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                if let venue = production.venueName {
                    Label(venue, systemImage: "mappin.and.ellipse")
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

struct Poster: View {
    let url: URL?
    let name: String
    let width: CGFloat

    @Environment(\.brandTheme) private var brand

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: brand.radii.nested.xs, style: .continuous)
                .fill(brand.accentColor.opacity(0.16))
            if let url {
                AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { Color.clear }
            } else {
                Text(name.prefix(1).uppercased())
                    .font(.system(size: width * 0.42, weight: .bold, design: .serif))
                    .foregroundStyle(brand.accentTextColor)
            }
        }
        .frame(width: width, height: width * 1.5)
        .clipShape(RoundedRectangle(cornerRadius: brand.radii.nested.xs, style: .continuous))
        .accessibilityHidden(true)
    }
}

struct ShowtimeRow: View {
    let showtime: ShowtimeSummary
    let title: String

    @Environment(\.brandTheme) private var brand

    var body: some View {
        VerticalsLink(.session(id: showtime.id, title: title)) {
            HStack(spacing: SessionsSpacing.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(showtime.startAt.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                    Text(showtime.startAt, style: .time)
                        .font(SessionsTypography.rowTitleStrong.monospacedDigit())
                        .foregroundStyle(showtime.soldOut ? Color.sessionsSubduedText : brand.surfacePrimaryText)
                }
                AccessibilityTags(options: showtime.accessibility)
                Spacer(minLength: 0)
                if let label = showtime.availabilityLabel {
                    Text(label)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(showtime.soldOut ? Color.sessionsCriticalText : Color.sessionsSubduedText)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.sessionsSubduedText)
            }
            .padding(.vertical, SessionsSpacing.sm)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A production with all its upcoming showtimes — the web's production sheet.
/// Only a run comes here: one night opens its session page (`Production.openRoute`).
public struct ProductionView: View {
    let production: Production
    @State private var showsDetails = false

    @Environment(\.brandTheme) private var brand
    @Environment(VerticalsHost.self) private var host

    public init(production: Production) {
        self.production = production
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                // The page's large header: the poster, the name and the run,
                // folding into the bar on scroll.
                SessionsResourceHeader(production.name, subtitle: production.runDatesLine) {
                    Poster(url: production.posterURL, name: production.name, width: 96)
                } accessory: {
                    VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                        if !production.chips.isEmpty {
                            Text(production.chips.joined(separator: " · "))
                                .font(SessionsTypography.caption)
                                .foregroundStyle(Color.sessionsSubduedText)
                        }
                        if let venue = production.venueName {
                            Label(venue, systemImage: "mappin.and.ellipse")
                                .font(SessionsTypography.caption)
                                .foregroundStyle(Color.sessionsSubduedText)
                        }
                    }
                }
                .foregroundStyle(brand.surfacePrimaryText)
                // The web's production sheet order: a visitor came to pick a
                // night, so the performances lead; the synopsis follows as a
                // clamp, and the rest of the show is one See more away.
                run
                synopsis
                if hasMore {
                    seeMoreRow
                }
                if let trailer = production.trailer {
                    TrailerTile(link: trailer, posterURL: production.posterURL)
                }
            }
            .padding()
        }
        .background(brand.surfaceSecondaryBackground)
        .sessionsResourceTitle(production.name) {
            Poster(url: production.posterURL, name: production.name, width: 24)
        }
        .sheet(isPresented: $showsDetails) { details }
        #if os(iOS)
        // Solid, so a long page doesn't scroll under the clock and back button.
        .toolbarBackground(brand.surfaceSecondaryBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        #endif
    }

    /// The synopsis as the session page clamps it: four lines, a See more
    /// only when the text is cut off, never clamped at accessibility sizes.
    @ViewBuilder
    private var synopsis: some View {
        if let synopsis = production.synopsis {
            SessionDescriptionText(text: synopsis) { showsDetails = true }
        }
    }

    /// What the details sheet adds: the lineup, the whole synopsis.
    private var hasMore: Bool {
        production.lineup.map { !$0.sets.isEmpty } ?? false
    }

    /// The session page's See more row, naming what the sheet holds — with
    /// the venue above it, as a session's place row.
    private var seeMoreRow: some View {
        var facts: [SessionFact] = []
        if let venue = production.venueName {
            facts.append(SessionFact(id: "place", systemImage: "mappin.and.ellipse", title: Text(venue)))
        }
        facts.append(SessionFact(
            id: "see-more",
            systemImage: "ellipsis.circle",
            title: Text(L10n.string("sessionDetail.seeMore")),
            subtitle: L10n.string("sessionDetail.seeMoreParts.lineup"),
            action: { showsDetails = true }
        ))
        return SessionFactList(facts: facts)
    }

    /// The show whole, over the page: the poster and name, the full synopsis
    /// and who performs.
    private var details: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                    ProductionHeader(production: production, posterWidth: 96)
                    if let synopsis = production.synopsis {
                        Text(synopsis)
                            .font(.body)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let lineup = production.lineup {
                        LineupSection(lineup: lineup, origin: host.webOrigin)
                    }
                }
                .padding(SessionsSpacing.lg)
            }
            .navigationTitle(L10n.string("sessionDetail.detailsTitle"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                SessionsCloseToolbarItem { showsDetails = false }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var run: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            SectionHeader(PerformanceListTerm.resolve([production.type]).heading)
            if production.showtimes.isEmpty {
                Text(L10n.string("showtimes.none"))
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
            } else {
                VStack(spacing: 0) {
                    ForEach(production.showtimes) { showtime in
                        ShowtimeRow(showtime: showtime, title: production.name)
                        Divider()
                    }
                }
                .sessionsCardSurface(padding: SessionsSpacing.md)
            }
        }
    }
}

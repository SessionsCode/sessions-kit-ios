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
///
/// Built as the session page is: the photo band runs up under the bar and
/// the status bar (the show's one-sheet whole in front of its production
/// photo, blurred, or the photo alone), stretching on a pull and drifting
/// as the page scrolls; the business's mark rides over its foot, and the
/// bar takes the name once the heading has gone. Android's
/// `ProductionScreen` and the web draw the same.
public struct ProductionView: View {
    let production: Production
    @State private var showsDetails = false
    /// The heading is on screen: the bar stays clear over the band and
    /// leaves the name to it.
    @State private var headingVisible = true

    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(VerticalsHost.self) private var host

    public init(production: Production) {
        self.production = production
    }

    public var body: some View {
        let art = production.bandArt
        return GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                    VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                        if let art {
                            SessionPhotoCover(
                                art: art,
                                topInset: geometry.safeAreaInsets.top,
                                stretches: !reduceMotion,
                                drifts: !reduceMotion,
                                mark: SessionBandMark(business: production.business, poster: art.posterMark, headingBarBottom: geometry.safeAreaInsets.top)
                            )
                            .padding(.horizontal, -SessionsSpacing.lg)
                        }
                        ProductionHeading(
                            production: production,
                            overPhoto: art != nil,
                            headingBarBottom: art != nil ? geometry.safeAreaInsets.top : 0,
                            onVisibilityChange: { headingVisible = $0 }
                        )
                    }
                    // The web's production sheet order: the headline facts
                    // and the price, then what the show is (a clamp whose
                    // See more opens it whole), then the nights to pick
                    // from; where it is and the rest of the show close it.
                    ProductionHeadlineFacts(production: production)
                    synopsis
                    run
                    if hasMore || production.venueName != nil {
                        seeMoreRow
                    }
                    if let trailer = production.trailer {
                        TrailerTile(link: trailer, posterURL: production.posterURL)
                    }
                }
                .padding(.horizontal, SessionsSpacing.lg)
                .padding(.bottom, SessionsSpacing.lg)
                // The band runs to the top edge; without one the heading
                // clears the bar.
                .padding(.top, art == nil ? SessionsSpacing.md : 0)
                // Room for the heading to reach the bar on a short run, so
                // the bar always takes the name over.
                .frame(
                    minHeight: art == nil ? 0 : geometry.size.height + geometry.safeAreaInsets.top
                        + SessionCoverBand.height(width: geometry.size.width, topInset: 0) + 32,
                    alignment: .top
                )
            }
            .ignoresSafeArea(.container, edges: art == nil ? [] : .top)
        }
        .background(brand.surfaceSecondaryBackground)
        .navigationTitle(production.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            // The name comes into the bar as the heading leaves it, never
            // in both at once; the page's title still names it to the back
            // button of whatever opens from here.
            ToolbarItem(placement: .principal) {
                Text(production.name)
                    .font(.headline)
                    .lineLimit(1)
                    .opacity(headingVisible ? 0 : 1)
                    .accessibilityHidden(headingVisible)
            }
        }
        #if canImport(UIKit)
        // Over the band, the bar is the band's, with a soft wash behind the
        // clock; the brand's backdrop comes in with the name — the session
        // page's bar.
        .businessHomeBarBackdrop(covered: art != nil && headingVisible)
        #endif
        .sessionsAnimation(.smooth(duration: 0.3), value: headingVisible)
        .sheet(isPresented: $showsDetails) {
            ProductionDetailsSheet(production: production)
                .environment(host)
        }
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
        if hasMore {
            facts.append(SessionFact(
                id: "see-more",
                systemImage: "ellipsis.circle",
                title: Text(L10n.string("sessionDetail.seeMore")),
                subtitle: L10n.string("sessionDetail.seeMoreParts.lineup"),
                action: { showsDetails = true }
            ))
        }
        return SessionFactList(facts: facts)
    }

    private var run: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            SectionHeader(PerformanceListTerm.resolve([production.type]).heading)
            if production.showtimes.isEmpty {
                Text(L10n.string("showtimes.none"))
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
            } else {
                PerformanceSchedule(production: production)
            }
        }
    }
}

/// A production's heading under its band: its mark riding over the band's
/// foot (the show's one-sheet, else the business's avatar; above the name
/// without a band), the name large, then the run — the session page's heading
/// (``SessionDetailHeading``), for a show. Under a band that runs up under
/// a bar, the words lift off as they near it and the bar takes the name.
struct ProductionHeading: View {
    let production: Production
    /// Under a band: the mark rides up over its foot.
    let overPhoto: Bool
    /// The foot of whatever floats over the page's top; zero for none.
    let headingBarBottom: CGFloat
    var onVisibilityChange: ((Bool) -> Void)? = nil

    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
            SessionHeadingMark(
                business: production.business,
                poster: production.bandArt?.posterMark,
                overPhoto: overPhoto,
                headingBarBottom: headingBarBottom
            )
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                Text(production.name)
                    .font(SessionsTypography.heroTitle)
                    .foregroundStyle(brand.surfacePrimaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let run = production.runDatesLine {
                    Text(run)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .coverWordsScrollFade(enabled: headingBarBottom > 0, fadeOnly: reduceMotion, barBottom: headingBarBottom, span: SessionDetailBody.headingFadeSpan)
            .modifier(SessionDetailHeading.HeadingVisibility(barBottom: headingBarBottom, onChange: onVisibilityChange))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The show whole, over its page: the session details sheet's shape. It
/// opens on the page's band at the sheet's top edge, under the grabber, so
/// it reads as the same show opened up, then the heading, the full synopsis
/// and who performs; once the heading has gone, the floating header names
/// the show.
struct ProductionDetailsSheet: View {
    let production: Production

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @State private var headingVisible = true

    var body: some View {
        let art = production.bandArt
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                if let art {
                    SessionPhotoCover(
                        art: art,
                        mark: SessionBandMark(business: production.business, poster: art.posterMark, headingBarBottom: SessionFloatingHeader.height)
                    )
                    .padding(.horizontal, -SessionsSpacing.lg)
                }
                ProductionHeading(
                    production: production,
                    overPhoto: art != nil,
                    headingBarBottom: SessionFloatingHeader.height,
                    onVisibilityChange: { headingVisible = $0 }
                )
                ProductionHeadlineFacts(production: production)
                if let synopsis = production.synopsis {
                    Text(synopsis)
                        .font(SessionsTypography.rowSubtitle)
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let lineup = production.lineup {
                    LineupSection(lineup: lineup, origin: host.webOrigin)
                }
            }
            .padding(.horizontal, SessionsSpacing.lg)
            .padding(.bottom, SessionsSpacing.xl)
            // The band runs to the sheet's top edge, under the grabber;
            // without one the heading clears the close button.
            .padding(.top, art == nil ? SessionFloatingHeader.height + SessionsSpacing.sm : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollEdgeEffectHidden(true, for: .top)
        .background(brand.surfaceSecondaryBackground)
        .overlay(alignment: .top) {
            Group {
                if headingVisible {
                    // At rest, the sheet's close: the glass circle the
                    // floating header keeps, in the same place.
                    HStack {
                        SessionHeaderButton(SessionsCloseButton.label, systemImage: "xmark") { dismiss() }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, SessionsSpacing.lg)
                    .padding(.top, SessionFloatingHeader.rowTop)
                } else {
                    SessionFloatingHeader(
                        topInset: 0,
                        businessName: production.business?.name,
                        iconURL: production.business?.iconURL,
                        title: production.name,
                        when: production.runDatesLine,
                        onShare: nil,
                        onClose: { dismiss() }
                    )
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                }
            }
            .accessibilitySortPriority(1)
        }
        .sessionsAnimation(.smooth(duration: 0.3), value: headingVisible)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(brand.surfaceSecondaryBackground)
        .tint(brand.accentTextColor)
    }
}

/// A show's headline facts under its heading — runtime, rating, format —
/// and its price: the web production sheet's chips and price.
struct ProductionHeadlineFacts: View {
    let production: Production

    @Environment(\.brandTheme) private var brand

    var body: some View {
        if !production.chips.isEmpty || production.priceLine != nil {
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                if !production.chips.isEmpty {
                    Text(production.chips.joined(separator: " · "))
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                if let price = production.priceLine {
                    Text(price)
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(brand.surfacePrimaryText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A production's whole run, as the web's `ShowtimeSchedule` draws it: a
/// card per month under its month's overline ("DECEMBER"), a row per day led
/// by its date tile. A day with one performance is a plain row to open — its
/// time, what is left of it, its accessibility features, a chevron; a day
/// with several lists their times as chips, each opening its own.
struct PerformanceSchedule: View {
    let production: Production

    @Environment(\.locale) private var locale

    struct Day: Identifiable {
        let id: Date
        let showtimes: [ShowtimeSummary]
    }

    struct Month: Identifiable {
        let id: Date
        let days: [Day]
    }

    /// The run by month and day, on the business's clock.
    static func months(_ showtimes: [ShowtimeSummary], timeZone: TimeZone) -> [Month] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let sorted = showtimes.sorted { $0.startAt < $1.startAt }
        var months: [Month] = []
        for showtime in sorted {
            let day = calendar.startOfDay(for: showtime.startAt)
            let month = calendar.dateInterval(of: .month, for: day)?.start ?? day
            if months.last?.id != month {
                months.append(Month(id: month, days: []))
            }
            var days = months[months.count - 1].days
            if days.last?.id == day {
                let last = days.removeLast()
                days.append(Day(id: day, showtimes: last.showtimes + [showtime]))
            } else {
                days.append(Day(id: day, showtimes: [showtime]))
            }
            months[months.count - 1] = Month(id: month, days: days)
        }
        return months
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
            ForEach(Self.months(production.showtimes, timeZone: production.timeZone)) { month in
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    Text(month.id.formatted(Date.FormatStyle(locale: locale, timeZone: production.timeZone).month(.wide)).uppercased(with: locale))
                        .font(SessionsTypography.caption.weight(.semibold))
                        .foregroundStyle(Color.sessionsSubduedText)
                        .padding(.horizontal, SessionsSpacing.md)
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        ForEach(month.days) { day in
                            PerformanceDayRow(day: day, production: production)
                            if day.id != month.days.last?.id {
                                Divider()
                                    .padding(.leading, SessionsSpacing.md + PerformanceDateTile.side + SessionsSpacing.md)
                            }
                        }
                    }
                    // An inset grouped card per month, the page's cards' surface.
                    .sessionsCardSurface(padding: 0)
                }
            }
        }
    }
}

/// One day of a run: its date tile, then its one performance as a plain row
/// or its several as time chips.
struct PerformanceDayRow: View {
    let day: PerformanceSchedule.Day
    let production: Production

    @Environment(\.brandTheme) private var brand

    var body: some View {
        if day.showtimes.count == 1, let showtime = day.showtimes.first {
            VerticalsLink(.session(id: showtime.id, title: production.name)) {
                HStack(alignment: .center, spacing: SessionsSpacing.md) {
                    PerformanceDateTile(date: day.id, timeZone: production.timeZone)
                    VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                        HStack(spacing: SessionsSpacing.sm) {
                            Text(showtime.startAt.formatted(Date.FormatStyle(timeZone: production.timeZone).hour().minute()))
                                .font(SessionsTypography.rowTitleStrong.monospacedDigit())
                                .foregroundStyle(brand.surfacePrimaryText)
                            PerformanceAvailabilityTag(showtime: showtime)
                        }
                        AccessibilityTags(options: showtime.accessibility)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .opacity(showtime.soldOut ? 0.55 : 1)
                .padding(.horizontal, SessionsSpacing.md)
                .padding(.vertical, SessionsSpacing.sm)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            HStack(alignment: .top, spacing: SessionsSpacing.md) {
                PerformanceDateTile(date: day.id, timeZone: production.timeZone)
                FlowChips(spacing: SessionsSpacing.sm) {
                    ForEach(day.showtimes) { showtime in
                        PerformanceTimeChip(showtime: showtime, production: production)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, SessionsSpacing.md)
            .padding(.vertical, SessionsSpacing.sm)
        }
    }
}

/// What is left of a performance, when it is the buyer's news: "Few left"
/// or "12 left" in the caution tint, "Sold out" subdued.
struct PerformanceAvailabilityTag: View {
    let showtime: ShowtimeSummary

    var body: some View {
        if let label = showtime.availabilityLabel {
            StatusBadge(label, tone: showtime.soldOut ? .neutral : .warning)
        }
    }
}

/// One time on a day of several, as a pill that opens it, with what is left
/// of it under the time.
struct PerformanceTimeChip: View {
    let showtime: ShowtimeSummary
    let production: Production

    @Environment(\.brandTheme) private var brand

    var body: some View {
        VerticalsLink(.session(id: showtime.id, title: production.name)) {
            VStack(spacing: 0) {
                Text(showtime.startAt.formatted(Date.FormatStyle(timeZone: production.timeZone).hour().minute()))
                    .font(SessionsTypography.rowTitleStrong.monospacedDigit())
                    .foregroundStyle(showtime.soldOut ? Color.sessionsSubduedText : brand.surfacePrimaryText)
                if let label = showtime.availabilityLabel {
                    Text(label)
                        .font(SessionsTypography.captionSmall)
                        .foregroundStyle(showtime.soldOut ? Color.sessionsSubduedText : Color.orange)
                }
            }
            .padding(.horizontal, SessionsSpacing.md)
            .padding(.vertical, SessionsSpacing.xs)
            .overlay { Capsule().stroke(brand.surfacePrimaryBorder, lineWidth: 1) }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .opacity(showtime.soldOut ? 0.55 : 1)
    }
}

/// A day as a small tinted tile: its abbreviated weekday in small caps over
/// its number, on the business's clock — the web's `DateTile`.
struct PerformanceDateTile: View {
    let date: Date
    let timeZone: TimeZone

    static let side: CGFloat = 44

    @Environment(\.brandTheme) private var brand
    @Environment(\.locale) private var locale
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = PerformanceDateTile.side

    var body: some View {
        let style = Date.FormatStyle(locale: locale, timeZone: timeZone)
        VStack(spacing: 0) {
            Text(
                date.formatted(style.weekday(.abbreviated))
                    .uppercased(with: locale)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "."))
            )
            .font(SessionsTypography.captionSmall.weight(.bold))
            .foregroundStyle(brand.accentTextColor)
            Text(date.formatted(style.day()))
                .font(SessionsTypography.rowTitleStrong.weight(.heavy))
                .foregroundStyle(brand.surfacePrimaryText)
        }
        .lineLimit(1)
        .monospacedDigit()
        .frame(width: side, height: side)
        .background(brand.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Chips left to right, wrapping onto as many lines as they need.
struct FlowChips: Layout {
    var spacing: CGFloat

    private func rows(_ subviews: Subviews, width: CGFloat) -> [[(Int, CGSize)]] {
        var rows: [[(Int, CGSize)]] = [[]]
        var x: CGFloat = 0
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + spacing + size.width > width {
                rows.append([])
                x = 0
            }
            x += (x > 0 ? spacing : 0) + size.width
            rows[rows.count - 1].append((index, size))
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(subviews, width: proposal.width ?? .infinity)
        let width = rows.map { row in row.map(\.1.width).reduce(0, +) + spacing * CGFloat(max(row.count - 1, 0)) }.max() ?? 0
        let height = rows.map { $0.map(\.1.height).max() ?? 0 }.reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            var x = bounds.minX
            let height = row.map(\.1.height).max() ?? 0
            for (index, size) in row {
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += height + spacing
        }
    }
}

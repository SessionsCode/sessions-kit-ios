import SwiftUI
import SessionsDesignSystem
import SessionsModels

// The cards Discover draws, after the web's `BusinessCoverCard`,
// `FavoriteBusinessCard` and `ActivityResultCard`: each one wears its
// business's brand (`brand.theming`), led by a cover band previewing the
// business page's hero.

extension DiscoveryBusiness {
    /// The business's own theme, or nil when it has none — the card then
    /// keeps the app's adaptive colours instead of a forced light scheme.
    var brandTheme: BrandTheme? {
        guard let brand, let tokens = brand.theming, !tokens.isEmpty else { return nil }
        return BrandTheme(colorScheme: brand.colorScheme ?? .light, tokens: tokens)
    }
}

extension View {
    /// Draws the view in `business`'s brand.
    @ViewBuilder
    func discoveryBrand(_ business: DiscoveryBusiness) -> some View {
        if let theme = business.brandTheme {
            brandTheme(theme)
        } else {
            self
        }
    }
}

/// The colours a branded card mixes from its theme.
struct DiscoveryCardPalette {
    let brand: BrandTheme

    var surface: Color { brand.surfacePrimaryBackground }
    var text: Color { brand.surfacePrimaryText }
    var subdued: Color { brand.surfacePrimaryTextSubdued }
    var accent: Color { brand.accentColor }
    /// The faint brand tint the band melts into and the body fades out of.
    var bodyTop: Color { surface.mix(with: accent, by: 0.09) }
    var border: Color { text.opacity(0.1) }

    /// The card body: the band's tint settling onto the plain surface.
    var bodyFill: LinearGradient {
        LinearGradient(stops: [.init(color: bodyTop, location: 0), .init(color: surface, location: 0.7)], startPoint: .top, endPoint: .bottom)
    }
}

/// The business's hero photo, desaturated under a wash of its brand colour,
/// or the wash alone; it fades into the card body, and the business's avatar
/// overlaps its bottom edge.
struct DiscoveryCoverBand: View {
    static let height: CGFloat = 76
    /// How far the avatar tile hangs below the band.
    static let logoOverhang: CGFloat = 21
    static let logoSize: CGFloat = 44

    let business: DiscoveryBusiness
    let origin: URL

    @Environment(\.brandTheme) private var brand

    var body: some View {
        let palette = DiscoveryCardPalette(brand: brand)
        let hero = DiscoveryFormat.heroBandImage(business, origin: origin)
        ZStack {
            palette.surface
            if let hero {
                AsyncImage(url: hero.url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill().grayscale(1).contrast(1.05)
                    } else if let color = ThumbHash.averageColor(fromBase64: hero.thumbHash) {
                        color.grayscale(1)
                    }
                }
                .frame(height: Self.height)
                .clipped()
            }
            wash(palette)
                .blendMode(hero == nil ? .normal : .color)
            LinearGradient(colors: [palette.bodyTop.opacity(0), palette.bodyTop], startPoint: .top, endPoint: .bottom)
                .frame(height: Self.height * 0.58)
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .frame(height: Self.height)
        .frame(maxWidth: .infinity)
        .clipped()
        .overlay(alignment: .bottomLeading) {
            DiscoveryBusinessAvatar(business: business, origin: origin, size: Self.logoSize)
                .padding(3)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: (Self.logoSize + 6) * 0.28, style: .continuous))
                .shadow(color: .black.opacity(0.28), radius: 10, y: 6)
                .offset(x: SessionsSpacing.lg, y: Self.logoOverhang)
        }
        .accessibilityHidden(true)
    }

    /// The web's `.BandWash`: a diagonal sweep of the accent over the
    /// surface, brightest at the leading edge, with a glow at the top right.
    private func wash(_ palette: DiscoveryCardPalette) -> some View {
        ZStack {
            palette.surface
            LinearGradient(
                stops: [
                    .init(color: palette.surface.mix(with: palette.accent, by: 0.85), location: 0),
                    .init(color: palette.surface.mix(with: palette.accent, by: 0.5), location: 0.62),
                    .init(color: palette.surface.mix(with: palette.accent, by: 0.26), location: 1),
                ],
                // CSS 118deg.
                startPoint: UnitPoint(x: -0.1, y: 0.18),
                endPoint: UnitPoint(x: 1.1, y: 0.82)
            )
            RadialGradient(
                colors: [palette.accent.opacity(0.6), palette.accent.opacity(0)],
                center: UnitPoint(x: 0.85, y: -0.3),
                startRadius: 0,
                endRadius: 180
            )
        }
        .compositingGroup()
    }
}

/// The business's icon, or its monogram on the brand gradient.
struct DiscoveryBusinessAvatar: View {
    let business: DiscoveryBusiness
    let origin: URL
    let size: CGFloat

    var body: some View {
        Avatar(
            name: business.name,
            url: DiscoveryFormat.imageURL(business.brand?.icon, origin: origin),
            thumbHash: business.brand?.icon?.thumbhash,
            size: size,
            rounded: true,
            brandFill: true
        )
    }
}

/// A plain activity-type label on a card.
private struct DiscoveryTypeChip: View {
    let label: String
    let palette: DiscoveryCardPalette

    @Environment(\.brandTheme) private var brand

    var body: some View {
        Text(label)
            .font(SessionsTypography.captionSmall.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(palette.text.opacity(0.7))
            .padding(.horizontal, SessionsSpacing.sm)
            .padding(.vertical, 3)
            .background(palette.text.opacity(0.08), in: brand.radii.roundShape)
            .overlay { brand.radii.roundShape.stroke(palette.text.opacity(0.09), lineWidth: 1) }
    }
}

/// A result in the Businesses lens: band, name, "Ottawa · 12 open classes"
/// and up to four of its activity types.
struct DiscoveryBusinessCard: View {
    let business: DiscoveryBusiness
    let origin: URL
    let meta: String
    let chips: [String]
    let moreChips: Int

    var body: some View {
        Content(business: business, origin: origin, meta: meta, chips: chips, moreChips: moreChips)
            .discoveryBrand(business)
    }

    private struct Content: View {
        let business: DiscoveryBusiness
        let origin: URL
        let meta: String
        let chips: [String]
        let moreChips: Int

        @Environment(\.brandTheme) private var brand

        var body: some View {
            let palette = DiscoveryCardPalette(brand: brand)
            let shape = RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
            VStack(alignment: .leading, spacing: 0) {
                DiscoveryCoverBand(business: business, origin: origin)
                    .overlay(alignment: .topLeading) {
                        if business.kind == "showcase" {
                            DiscoveryExampleBadge(palette: palette, kind: .example)
                                .padding(SessionsSpacing.md)
                        } else if business.kind == "sample" {
                            DiscoveryExampleBadge(palette: palette, kind: .sample)
                                .padding(SessionsSpacing.md)
                        }
                    }
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    Text(business.name)
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(palette.text)
                    Text(meta)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(palette.subdued)
                    if !chips.isEmpty {
                        FlowLayout(spacing: SessionsSpacing.xs) {
                            ForEach(chips, id: \.self) { DiscoveryTypeChip(label: $0, palette: palette) }
                            if moreChips > 0 {
                                Text(L10n.format("discover.moreActivityTypes", table: .discovery, moreChips))
                                    .font(SessionsTypography.captionSmall.weight(.semibold))
                                    .foregroundStyle(palette.text.opacity(0.5))
                                    .padding(.vertical, 3)
                            }
                        }
                        .padding(.top, SessionsSpacing.sm)
                    }
                }
                .padding(.top, DiscoveryCoverBand.logoOverhang + SessionsSpacing.sm)
                .padding([.horizontal, .bottom], SessionsSpacing.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(palette.bodyFill)
            .clipShape(shape)
            .overlay { shape.stroke(palette.border, lineWidth: 1) }
            .contentShape(shape)
            .accessibilityElement(children: .combine)
        }
    }
}

/// An example or sample business's badge in its card's corner: its mark (an
/// eye for an example, a key for a sample) and the word, on a chip of the
/// card's own surface so it reads over a photo or the brand's wash alike. The
/// web's `DemoBadge` on its discovery card. Only internal staff read a sample
/// as one here; to everyone else it is `standard`, with no badge.
private struct DiscoveryExampleBadge: View {
    enum Kind { case example, sample }

    let palette: DiscoveryCardPalette
    let kind: Kind

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: kind == .example ? "eye" : "key")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(palette.accent)
                .accessibilityHidden(true)
            Text(L10n.string(kind == .example ? "discover.exampleBadge" : "discover.sampleBadge", table: .discovery))
                .font(SessionsTypography.captionSmall.weight(.semibold))
                .foregroundStyle(palette.text)
        }
        .padding(.leading, 6)
        .padding(.trailing, 8)
        .frame(minHeight: 20)
        .background(.ultraThinMaterial, in: Capsule())
        .background(palette.surface.opacity(0.7), in: Capsule())
    }
}

/// A result in the Activities lens: the business's avatar, the activity,
/// the business and its next session, over a tint of the brand colour.
struct DiscoveryActivityRow: View {
    let activity: DiscoveryActivityNode
    let business: DiscoveryBusiness
    let origin: URL
    let when: String?

    var body: some View {
        Content(activity: activity, business: business, origin: origin, when: when)
            .discoveryBrand(business)
    }

    private struct Content: View {
        let activity: DiscoveryActivityNode
        let business: DiscoveryBusiness
        let origin: URL
        let when: String?

        @Environment(\.brandTheme) private var brand

        var body: some View {
            let palette = DiscoveryCardPalette(brand: brand)
            let shape = RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
            HStack(spacing: SessionsSpacing.md) {
                DiscoveryBusinessAvatar(business: business, origin: origin, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(activity.name)
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(palette.text)
                        .lineLimit(1)
                    Text(business.name)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(palette.subdued)
                        .lineLimit(1)
                    if let when {
                        Text(when)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(palette.subdued)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.subdued)
            }
            .padding(SessionsSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(colors: [palette.surface.mix(with: palette.accent, by: 0.14), palette.surface], startPoint: .leading, endPoint: .trailing)
            )
            .clipShape(shape)
            .overlay { shape.stroke(palette.border, lineWidth: 1) }
            .contentShape(shape)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(activity.name) — \(business.name)")
            .accessibilityValue(when ?? "")
            .accessibilityAddTraits(.isButton)
        }
    }
}

/// A favorite business: band, name, a hint at what's next, then the account
/// card's two bands. The next session (their next booking there, else its
/// next open one) on a fixed-height band with a round "+" to book more; then
/// the session after it on one quiet line, or the way to the full schedule.
/// Every card is the same height whatever it holds. Each session opens
/// itself; the "+", the invitation and the schedule band open the business's
/// Schedule; anywhere else on the card opens its Home, as the web card's
/// links do.
struct DiscoveryFavoriteCard: View {
    let card: DiscoveryModel.FavoriteCard
    let origin: URL
    let openBusiness: () -> Void
    let openSchedule: () -> Void
    let openSession: (DiscoveryModel.FavoriteCard.Row) -> Void

    var body: some View {
        Content(card: card, origin: origin, openBusiness: openBusiness, openSchedule: openSchedule, openSession: openSession)
            .discoveryBrand(card.business)
    }

    private struct Content: View {
        let card: DiscoveryModel.FavoriteCard
        let origin: URL
        let openBusiness: () -> Void
        let openSchedule: () -> Void
        let openSession: (DiscoveryModel.FavoriteCard.Row) -> Void

        @Environment(\.brandTheme) private var brand
        @ScaledMetric(relativeTo: .body) private var nextBand: CGFloat = 44
        @ScaledMetric(relativeTo: .body) private var thenBand: CGFloat = 36
        @ScaledMetric(relativeTo: .body) private var scaledTile: CGFloat = 40
        /// The tile grows with the text, up to a point, so the lines beside it keep their room.
        private var tile: CGFloat { min(scaledTile, 52) }
        @ScaledMetric(relativeTo: .body) private var scaledPlus: CGFloat = 36
        /// The "+" grows with the text like the tile, and stops at 48pt with its glyph.
        private var plus: CGFloat { min(scaledPlus, 48) }

        /// Chips, tiles and the "+": the card's own text, faint, so the
        /// brand shows only on the time and the cover.
        private var neutralFill: Color { brand.surfacePrimaryText.opacity(0.07) }
        private var tileShape: RoundedRectangle {
            RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous)
        }

        var body: some View {
            let palette = DiscoveryCardPalette(brand: brand)
            let shape = RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
            let lead = card.rows.first
            let then = card.rows.dropFirst().first
            VStack(alignment: .leading, spacing: 0) {
                DiscoveryCoverBand(business: card.business, origin: origin)
                VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                    Button(action: openBusiness) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(card.business.name)
                                .font(SessionsTypography.rowTitleStrong)
                                .foregroundStyle(palette.text)
                                .lineLimit(1)
                            Text(card.hint)
                                .font(SessionsTypography.rowSubtitle)
                                .foregroundStyle(palette.subdued)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: SessionsSpacing.xs + 2) {
                        nextBandView(lead, palette: palette)
                        if let then {
                            Button { openSession(then) } label: { thenRow(then, palette: palette) }
                                .buttonStyle(.plain)
                        } else {
                            Button(action: openSchedule) { scheduleRow(palette: palette) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.top, DiscoveryCoverBand.logoOverhang + SessionsSpacing.sm)
                .padding(.horizontal, SessionsSpacing.lg)
                .padding(.bottom, SessionsSpacing.lg)
            }
            .background(palette.bodyFill)
            .clipShape(shape)
            .overlay { shape.stroke(palette.border, lineWidth: 1) }
            .contentShape(shape)
            // Anywhere off the bands opens the business's Home, like the
            // web's stretched link; the bands' own buttons win their taps.
            .onTapGesture(perform: openBusiness)
            .accessibilityElement(children: .contain)
        }

        // MARK: Next

        private func nextBandView(_ lead: DiscoveryModel.FavoriteCard.Row?, palette: DiscoveryCardPalette) -> some View {
            HStack(spacing: SessionsSpacing.sm) {
                if let lead {
                    Button { openSession(lead) } label: { leadRow(lead, palette: palette) }
                        .buttonStyle(.plain)
                } else {
                    Button(action: openSchedule) { inviteRow(palette: palette) }
                        .buttonStyle(.plain)
                }
                // Booking more is one tap from the card, as on the account
                // card; with nothing shown the invitation already leads there.
                Button(action: openSchedule) {
                    Image(systemName: "plus")
                        .font(SessionsTypography.rowTitleStrong)
                        // The circle stops growing at 48pt, so its glyph stops too.
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        .foregroundStyle(palette.text)
                        .frame(width: plus, height: plus)
                        .background(neutralFill, in: Circle())
                        .contentShape(Circle().inset(by: -4))
                }
                .buttonStyle(.plain)
                // "Book more" only beside a place they hold; an open session
                // is an invitation to find one.
                // Named for its business: a rail of cards reads the same action on each.
                .accessibilityLabel("\(L10n.string(lead?.registered == true ? "discover.favoriteBookMore" : "discover.favoriteFindTime", table: .discovery)), \(card.business.name)")
                .accessibilityHidden(lead == nil)
            }
            .frame(minHeight: nextBand)
        }

        /// The next session: a neutral date tile, its name, the time in the
        /// accent (it is what "next" means), then "Booked" or who leads it.
        private func leadRow(_ row: DiscoveryModel.FavoriteCard.Row, palette: DiscoveryCardPalette) -> some View {
            HStack(spacing: SessionsSpacing.sm + 2) {
                VStack(spacing: 1) {
                    // "LUN" rather than "lun.": the tile is a mark, not a word.
                    Text(row.start.formatted(.dateTime.weekday(.abbreviated)).trimmingCharacters(in: .punctuationCharacters).uppercased(with: .current))
                        .font(SessionsTypography.captionSmall.weight(.bold))
                    Text(row.start.formatted(.dateTime.day()))
                        .font(SessionsTypography.rowTitleStrong.weight(.heavy))
                }
                // The tile stops growing at 52pt, so its two lines stop too.
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .foregroundStyle(palette.text)
                .frame(width: tile, height: tile)
                .background(neutralFill, in: tileShape)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title)
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(palette.text)
                        .lineLimit(1)
                    HStack(spacing: SessionsSpacing.xs) {
                        Text(row.start.formatted(Self.whenStyle))
                            .font(SessionsTypography.caption.weight(.bold))
                            .foregroundStyle(brand.accentTextColor)
                            .lineLimit(1)
                            .layoutPriority(1)
                        if row.registered {
                            bookedChip(palette: palette)
                        } else if let name = row.instructorName {
                            Text(name)
                                .font(SessionsTypography.caption)
                                .foregroundStyle(palette.subdued)
                                .lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }

        /// Nothing to show: a dashed tile holding the session's place, the
        /// state first, then what to do about it.
        private func inviteRow(palette: DiscoveryCardPalette) -> some View {
            HStack(spacing: SessionsSpacing.sm + 2) {
                Image(systemName: "calendar.badge.plus")
                    .font(SessionsTypography.rowTitleStrong)
                    .foregroundStyle(brand.accentTextColor)
                    .frame(width: tile, height: tile)
                    .overlay {
                        tileShape.strokeBorder(palette.text.opacity(0.24), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.emptyLabel ?? L10n.string("discover.favoriteFindTime", table: .discovery))
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(palette.text)
                        .lineLimit(1)
                    if card.emptyLabel != nil {
                        Text(L10n.string("discover.favoriteFindTime", table: .discovery))
                            .font(SessionsTypography.caption)
                            .foregroundStyle(palette.subdued)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }

        private func bookedChip(palette: DiscoveryCardPalette) -> some View {
            HStack(spacing: 3) {
                Image(systemName: "checkmark").imageScale(.small)
                Text(L10n.string("discover.booked", table: .discovery))
            }
            .font(SessionsTypography.captionSmall.weight(.semibold))
            .foregroundStyle(palette.text)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(neutralFill, in: RoundedRectangle(cornerRadius: brand.radii.nested.xs, style: .continuous))
            .fixedSize()
        }

        // MARK: Then

        /// The session after the lead, on one quiet line: when, then what.
        private func thenRow(_ row: DiscoveryModel.FavoriteCard.Row, palette: DiscoveryCardPalette) -> some View {
            HStack(spacing: SessionsSpacing.sm) {
                Text(row.start.formatted(Self.whenStyle))
                    .font(SessionsTypography.caption.weight(.bold))
                    .foregroundStyle(brand.accentTextColor)
                    .lineLimit(1)
                    .layoutPriority(1)
                Text(row.title)
                    .font(SessionsTypography.caption)
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if row.registered {
                    Image(systemName: "checkmark")
                        .font(SessionsTypography.captionSmall.weight(.bold))
                        .foregroundStyle(palette.text)
                        .accessibilityLabel(L10n.string("discover.booked", table: .discovery))
                }
                chevron(palette: palette)
            }
            .padding(.horizontal, SessionsSpacing.sm + 2)
            .frame(minHeight: thenBand)
            .background(neutralFill, in: tileShape)
            .contentShape(tileShape)
            .accessibilityElement(children: .combine)
        }

        /// No second session: the same quiet band, dashed, leads to the schedule.
        private func scheduleRow(palette: DiscoveryCardPalette) -> some View {
            HStack(spacing: SessionsSpacing.sm) {
                Text(card.footer ?? L10n.string("discover.favoriteSchedule", table: .discovery))
                    .font(SessionsTypography.caption.weight(.semibold))
                    .foregroundStyle(brand.accentTextColor)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                chevron(palette: palette)
            }
            .padding(.horizontal, SessionsSpacing.sm + 2)
            .frame(minHeight: thenBand)
            .overlay {
                tileShape.strokeBorder(palette.text.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            .contentShape(tileShape)
        }

        private func chevron(palette: DiscoveryCardPalette) -> some View {
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(palette.subdued)
                .accessibilityHidden(true)
        }

        /// The tile is decorative, so the time carries its day too: "Tue, Dec 2, 6:00 PM".
        private static let whenStyle = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()
    }
}

// MARK: - Skeletons

/// A business card while the feed loads: band, avatar tile, the name and
/// meta lines, two chips.
struct DiscoveryBusinessCardSkeleton: View {
    @Environment(\.brandTheme) private var brand

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            SkeletonBand()
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                SkeletonText(characters: 20, font: SessionsTypography.rowTitleStrong)
                SkeletonText(characters: 14, font: SessionsTypography.rowSubtitle)
                HStack(spacing: SessionsSpacing.xs) {
                    SkeletonView(cornerRadius: \.full).frame(width: 64, height: 20)
                    SkeletonView(cornerRadius: \.full).frame(width: 52, height: 20)
                }
                .padding(.top, SessionsSpacing.sm)
            }
            .padding(.top, DiscoveryCoverBand.logoOverhang + SessionsSpacing.sm)
            .padding([.horizontal, .bottom], SessionsSpacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .clipShape(shape)
        .overlay { shape.stroke(Color.sessionsSeparator, lineWidth: 1) }
    }
}

/// A favorite card while favorites load: band, two title lines, then the
/// card's two bands — a date tile with two lines, and a quiet line.
struct DiscoveryFavoriteCardSkeleton: View {
    @Environment(\.brandTheme) private var brand

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            SkeletonBand()
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                VStack(alignment: .leading, spacing: 2) {
                    SkeletonText(characters: 16, font: SessionsTypography.rowTitleStrong)
                    SkeletonText(characters: 10, font: SessionsTypography.rowSubtitle)
                }
                VStack(alignment: .leading, spacing: SessionsSpacing.xs + 2) {
                    HStack(spacing: SessionsSpacing.sm + 2) {
                        SkeletonView(cornerRadius: \.nested.sm).frame(width: 40, height: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            SkeletonText(characters: 14, font: SessionsTypography.rowTitleStrong)
                            SkeletonText(characters: 20, font: SessionsTypography.caption)
                        }
                    }
                    .frame(minHeight: 44)
                    SkeletonView(cornerRadius: \.nested.sm).frame(height: 36)
                }
            }
            .padding(.top, DiscoveryCoverBand.logoOverhang + SessionsSpacing.sm)
            .padding(.horizontal, SessionsSpacing.lg)
            .padding(.bottom, SessionsSpacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .clipShape(shape)
        .overlay { shape.stroke(Color.sessionsSeparator, lineWidth: 1) }
    }
}

private struct SkeletonBand: View {
    var body: some View {
        SkeletonView(cornerRadius: \.xs)
            .frame(height: DiscoveryCoverBand.height)
            .overlay(alignment: .bottomLeading) {
                SkeletonView(cornerRadius: \.md)
                    .frame(width: DiscoveryCoverBand.logoSize, height: DiscoveryCoverBand.logoSize)
                    .padding(3)
                    .background(
                        Color.sessionsBackground,
                        in: RoundedRectangle(cornerRadius: (DiscoveryCoverBand.logoSize + 6) * 0.28, style: .continuous)
                    )
                    .offset(x: SessionsSpacing.lg, y: DiscoveryCoverBand.logoOverhang)
            }
    }
}

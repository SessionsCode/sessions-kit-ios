import SwiftUI
import SessionsDesignSystem
import SessionsVerticals

// The blocks that took over the old About page: the business's highlights and
// amenities as tiles or compact chips, and every location's card. Each reads
// the business's details from `HomeContext` (highlights and amenities carry
// only a layout) and leaves the page when there is nothing to show.

/// Highlights or amenities: a grid of soft tiles, each an emoji in a round,
/// brand-tinted well with its label under it — the stacked tile the web and
/// Android draw. Two columns on a phone, more as the width allows, on the
/// same card surface as the page's other cards. The compact layout is a
/// wrapping row of pill chips instead, emoji and label on one line.
struct BusinessTagGridView: View {
    let title: String
    let tags: [BusinessTag]
    var layout: DetailsBlockConfig.Layout = .tiles

    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            HomeBlockHeading(title: title)
            if layout == .compact {
                FlowLayout(spacing: SessionsSpacing.sm) {
                    ForEach(tags) { tag in
                        BusinessTagChip(tag: tag)
                    }
                }
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: SessionsSpacing.sm) {
                    ForEach(tags) { tag in
                        BusinessTagTile(tag: tag)
                    }
                }
            }
        }
        .padding(.horizontal, SessionsSpacing.lg)
    }

    /// Two tiles side by side on a phone, three or four on a wide screen.
    private var columns: [GridItem] {
        if sizeClass == .compact {
            return Array(repeating: GridItem(.flexible(), spacing: SessionsSpacing.sm, alignment: .top), count: 2)
        }
        return [GridItem(.adaptive(minimum: Self.minimumTileWidth), spacing: SessionsSpacing.sm, alignment: .top)]
    }

    private static let minimumTileWidth: CGFloat = 150
}

private struct BusinessTagTile: View {
    let tag: BusinessTag

    @Environment(\.brandTheme) private var brand
    @ScaledMetric(relativeTo: .body) private var well: CGFloat = 36

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            Text(tag.emoji)
                .font(.body)
                .frame(width: well, height: well)
                .background(brand.accentColor.opacity(0.12), in: brand.radii.roundShape)
                .accessibilityHidden(true)
            // Every tile holds two lines, so a row of tiles stays level.
            ZStack(alignment: .topLeading) {
                Text(verbatim: "\n").hidden().accessibilityHidden(true)
                Text(Self.unbreakable(tag.label))
                    .foregroundStyle(brand.surfacePrimaryText)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(SessionsTypography.rowSubtitle)
        }
        .padding(SessionsSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sessionsCardSurface(padding: 0)
        .accessibilityElement(children: .combine)
    }

    /// "Women-owned" never breaks at its hyphen: ASCII hyphens become
    /// non-breaking ones (U+2011), so the line wraps between words instead.
    nonisolated static func unbreakable(_ label: String) -> String {
        label.replacingOccurrences(of: "-", with: "\u{2011}")
    }
}

/// One compact highlight or amenity: a pill with a faint brand fill, the
/// emoji and label side by side.
private struct BusinessTagChip: View {
    let tag: BusinessTag

    @Environment(\.brandTheme) private var brand

    var body: some View {
        HStack(spacing: SessionsSpacing.xs) {
            Text(tag.emoji)
                .font(.callout)
                .accessibilityHidden(true)
            Text(BusinessTagTile.unbreakable(tag.label))
                .font(SessionsTypography.rowSubtitle)
                .foregroundStyle(brand.surfacePrimaryText)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(brand.accentColor.opacity(0.10), in: brand.radii.roundShape)
        .overlay(brand.radii.roundShape.stroke(brand.accentColor.opacity(0.14), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// "Location" / "Locations": each place's card — map, address, description,
/// weekly hours and directions — with its colour dot when there are several,
/// so it matches the hero's switcher and the schedule's rows.
struct LocationsBlockView: View {
    let locations: [HomeBlockLocation]
    var phone: String? = nil
    let actions: HomeBlockActions

    /// What the block lists: on a per-location page, the chosen location
    /// alone; otherwise every one.
    nonisolated static func shown(_ locations: [HomeBlockLocation], scope: HomeLocationScope) -> [HomeBlockLocation] {
        if scope.locationPages, let current = scope.current {
            return locations.filter { $0.id == current.id }.ifEmpty([current])
        }
        return locations
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            HomeBlockHeading(title: locations.count == 1
                ? L10n.string("locations.title.one")
                : L10n.string("locations.title.other"))
            VStack(spacing: SessionsSpacing.lg) {
                ForEach(Array(locations.enumerated()), id: \.element.id) { index, location in
                    PublicLocationCard(
                        name: location.name,
                        address: location.address,
                        latitude: location.latitude,
                        longitude: location.longitude,
                        description: location.description,
                        hours: WeeklyHoursFormat.lines((location.hours ?? []).weeklyHoursDays, closedLabel: nil),
                        marker: locations.count >= 2 ? PlaceMarker.location(index: index) : nil,
                        // One number for the business: under its only card.
                        phone: locations.count == 1 ? phone : nil,
                        onOpenURL: actions.onOpenURL
                    )
                }
            }
        }
        .padding(.horizontal, SessionsSpacing.lg)
    }
}

private extension Array {
    func ifEmpty(_ fallback: @autoclosure () -> [Element]) -> [Element] {
        isEmpty ? fallback() : self
    }
}

#if DEBUG
#Preview("Highlights and amenities") {
    ScrollView {
        VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
            BusinessTagGridView(
                title: "Highlights",
                tags: BusinessTags.highlights(["locally-owned", "audience.beginners", "access.drop-ins", "certified-instructors"])
            )
            BusinessTagGridView(
                title: "Amenities",
                tags: BusinessTags.amenities(["shower", "locker", "parking.free", "wifi", "water-refill"])
            )
            BusinessTagGridView(
                title: "Amenities",
                tags: BusinessTags.amenities(["shower", "locker", "parking.free", "wifi", "water-refill"]),
                layout: .compact
            )
        }
        .padding(.vertical, SessionsSpacing.xl)
    }
    .background(BrandTheme.sessionsChrome.surfaceSecondaryBackground)
}
#endif

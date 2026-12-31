import SwiftUI
import SessionsDesignSystem
import SessionsModels
import SessionsVerticals

// Staff & activity carousels. An empty `items` config means "every public
// record"; a non-empty config is a curated, ordered subset with optional blurb
// overrides. Card copy (name, image, bio) is read live from the passed records.

// MARK: - Staff carousel

struct StaffCarouselView: View {
    let config: CarouselBlockConfig
    let staff: [HomeStaffMember]
    let context: HomeContext
    let onSelect: @MainActor (ID) -> Void

    private var cards: [(member: HomeStaffMember, blurb: String?)] {
        resolveCarousel(items: config.items, records: staff, id: \.id).map {
            ($0.record, $0.blurb ?? $0.record.bio)
        }
    }

    var body: some View {
        if !cards.isEmpty {
            CarouselContainer(
                title: config.title ?? context.strings.staffTitle,
                columns: config.columns,
                defaultCardWidth: 150
            ) {
                ForEach(cards, id: \.member.id) { entry in
                    Button {
                        onSelect(entry.member.id)
                    } label: {
                        StaffCard(member: entry.member, blurb: entry.blurb, context: context)
                    }
                    .buttonStyle(.plain)
                    // Held: their face large, their pronouns and whole bio,
                    // with their sessions (the tap's own) and the heart.
                    .sessionsPeek {
                        Button { onSelect(entry.member.id) } label: {
                            Label(L10n.string("carousel.peek.moreFrom \(entry.member.name)"), systemImage: "calendar")
                        }
                        Section {
                            FavoriteMenuButton(.instructor(entry.member.id), name: entry.member.name)
                        }
                    } preview: {
                        StaffCarouselPeek(member: entry.member, blurb: entry.blurb, context: context)
                    }
                }
            }
        }
    }
}

private struct StaffCard: View {
    @Environment(\.brandTheme) private var brand
    let member: HomeStaffMember
    let blurb: String?
    let context: HomeContext

    var body: some View {
        VStack(spacing: SessionsSpacing.sm) {
            Avatar(
                name: member.name,
                url: HomeAssetURL.resolve(member.imageURL, base: context.assetBaseURL),
                thumbHash: member.imageThumbhash,
                size: 96
            )
            VStack(spacing: 2) {
                Text(member.name)
                    .font(SessionsTypography.rowTitleStrong)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let blurb, !blurb.isEmpty {
                    Text(blurb)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .lineLimit(3)
                        .multilineTextAlignment(.center)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Activity carousel

struct ActivityCarouselView: View {
    let config: CarouselBlockConfig
    let activities: [HomeActivity]
    let context: HomeContext
    let onSelect: @MainActor (ID) -> Void

    private var cards: [(activity: HomeActivity, blurb: String?)] {
        resolveCarousel(items: config.items, records: activities, id: \.id).map {
            ($0.record, $0.blurb ?? $0.record.description)
        }
    }

    var body: some View {
        if !cards.isEmpty {
            CarouselContainer(
                title: config.title ?? context.strings.activitiesTitle,
                columns: config.columns,
                defaultCardWidth: 220
            ) {
                ForEach(cards, id: \.activity.id) { entry in
                    Button {
                        onSelect(entry.activity.id)
                    } label: {
                        ActivityCard(activity: entry.activity, blurb: entry.blurb, context: context)
                    }
                    .buttonStyle(.plain)
                    // Held: its cover large and the whole description, with
                    // its dates (the tap's own) under it.
                    .sessionsPeek {
                        Button { onSelect(entry.activity.id) } label: {
                            Label(L10n.string("carousel.peek.moreOf \(entry.activity.name)"), systemImage: "calendar")
                        }
                    } preview: {
                        ActivityCarouselPeek(activity: entry.activity, blurb: entry.blurb, context: context)
                    }
                }
            }
        }
    }
}

private struct ActivityCard: View {
    @Environment(\.brandTheme) private var brand
    let activity: HomeActivity
    let blurb: String?
    let context: HomeContext

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            RemoteImage(
                path: activity.coverImageURL,
                base: context.assetBaseURL,
                thumbHash: activity.coverImageThumbhash,
                contentMode: .fill
            )
            .frame(height: 128)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: brand.radii.nested.md, style: .continuous))
            Text(activity.name)
                .font(SessionsTypography.rowTitleStrong)
                .foregroundStyle(.primary)
                .lineLimit(1)
            if let blurb, !blurb.isEmpty {
                Text(blurb)
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Peeks

/// A staff card held: their photo across the top, their name and pronouns,
/// and the whole bio the card cuts to three lines.
private struct StaffCarouselPeek: View {
    let member: HomeStaffMember
    let blurb: String?
    let context: HomeContext

    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if member.imageURL != nil {
                SessionsPeekMedia(height: 280) {
                    RemoteImage(path: member.imageURL, base: context.assetBaseURL, thumbHash: member.imageThumbhash, contentMode: .fill)
                        .frame(width: SessionsPeekCard<EmptyView>.width, height: 280)
                        .clipped()
                }
            }
            SessionsPeekCaption(title: member.name, subtitle: member.pronouns) {
                if let blurb = blurb?.trimmingCharacters(in: .whitespacesAndNewlines), !blurb.isEmpty {
                    Text(blurb)
                        .font(SessionsTypography.body)
                        .foregroundStyle(brand.surfacePrimaryText)
                        .lineLimit(8)
                        .padding(.top, SessionsSpacing.sm)
                }
            }
        }
    }
}

/// An activity card held: its cover large, its name and the whole
/// description.
private struct ActivityCarouselPeek: View {
    let activity: HomeActivity
    let blurb: String?
    let context: HomeContext

    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if activity.coverImageURL != nil {
                SessionsPeekMedia(height: 200) {
                    RemoteImage(path: activity.coverImageURL, base: context.assetBaseURL, thumbHash: activity.coverImageThumbhash, contentMode: .fill)
                        .frame(width: SessionsPeekCard<EmptyView>.width, height: 200)
                        .clipped()
                }
            }
            SessionsPeekCaption(title: activity.name) {
                if let blurb = blurb?.trimmingCharacters(in: .whitespacesAndNewlines), !blurb.isEmpty {
                    Text(blurb)
                        .font(SessionsTypography.body)
                        .foregroundStyle(brand.surfacePrimaryText)
                        .lineLimit(8)
                        .padding(.top, SessionsSpacing.sm)
                }
            }
        }
    }
}

// MARK: - Shared carousel container

/// A titled horizontal snap carousel. `columns` (when set) divides the visible
/// width so that many cards show at once, mirroring the web `columns` config;
/// otherwise cards use `defaultCardWidth`.
struct CarouselContainer<Content: View>: View {
    let title: String
    let columns: Int?
    let defaultCardWidth: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            HomeBlockHeading(title: title)
                .padding(.horizontal, SessionsSpacing.lg)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: SessionsSpacing.md) {
                    content
                        .modifier(CarouselCardWidth(columns: columns, defaultWidth: defaultCardWidth))
                }
                .scrollTargetLayout()
                .padding(.horizontal, SessionsSpacing.lg)
            }
            .scrollTargetBehavior(.viewAligned)
        }
    }
}

/// Sizes a card to 1/N of the scroll viewport when `columns` is set (clamped
/// 1…5), or a fixed default width otherwise.
private struct CarouselCardWidth: ViewModifier {
    let columns: Int?
    let defaultWidth: CGFloat

    func body(content: Content) -> some View {
        if let columns, columns > 0 {
            content.containerRelativeFrame(
                .horizontal,
                count: min(max(columns, 1), 5),
                span: 1,
                spacing: SessionsSpacing.md
            )
        } else {
            content.frame(width: defaultWidth)
        }
    }
}

// MARK: - Item resolution

/// Resolves a carousel's configured items against the live records: an empty
/// config yields every record in natural order; a non-empty config yields the
/// referenced records in config order (skipping ids with no matching record),
/// each paired with its optional blurb override.
func resolveCarousel<Record>(
    items: [CarouselItem],
    records: [Record],
    id: KeyPath<Record, ID>
) -> [(record: Record, blurb: String?)] {
    if items.isEmpty {
        return records.map { ($0, nil) }
    }
    let lookup = Dictionary(records.map { ($0[keyPath: id], $0) }, uniquingKeysWith: { first, _ in first })
    return items.compactMap { item in
        guard let record = lookup[item.id] else { return nil }
        return (record, item.blurb)
    }
}

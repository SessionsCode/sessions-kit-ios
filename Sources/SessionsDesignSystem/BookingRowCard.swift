import SwiftUI

/// One of the viewer's bookings in a list — the account hub's upcoming list,
/// the schedule, Go's My Sessions. Both buyer apps draw this one view, so a
/// booking reads the same whichever app holds it: who runs it (the business's
/// mark on their corner, or the mark alone), the session title, its
/// business (Go, which spans businesses), the date and place, and the status
/// badge trailing. A league fixture (`matchup`) draws its team lines and the
/// match rows' meta lines instead, and callers pass no badge for a plain
/// confirmed one.
public struct BookingRowCard: View {
    public struct Business: Sendable, Hashable {
        public let name: String
        public let iconURL: URL?
        public let iconThumbHash: String?

        public init(name: String, iconURL: URL? = nil, iconThumbHash: String? = nil) {
            self.name = name
            self.iconURL = iconURL
            self.iconThumbHash = iconThumbHash
        }
    }

    public struct Status: Sendable, Hashable {
        public let label: String
        public let tone: StatusBadge.Tone

        public init(_ label: String, tone: StatusBadge.Tone) {
            self.label = label
            self.tone = tone
        }
    }

    /// A session's cover art (its activity's cover image), for a hero's
    /// backdrop (``SessionCoverArt``). The row itself leads with who runs the
    /// session, never this.
    public struct Cover: Sendable, Hashable {
        public let url: URL
        public let thumbHash: String?

        public init(url: URL, thumbHash: String? = nil) {
            self.url = url
            self.thumbHash = thumbHash
        }
    }

    /// A league fixture's two sides, drawn as team lines in place of the
    /// title, as the league match rows draw them on the account schedule.
    public struct Matchup: Sendable, Hashable {
        public let home: TeamMark
        public let away: TeamMark

        public init(home: TeamMark, away: TeamMark) {
            self.home = home
            self.away = away
        }
    }

    private let title: String
    private let startAt: Date?
    private let locationName: String?
    private let status: Status?
    private let business: Business?
    private let matchup: Matchup?
    private let staff: [BookingFace]
    private let mark: Business?
    @Environment(\.brandTheme) private var brand

    public init(
        title: String,
        startAt: Date?,
        locationName: String?,
        status: Status?,
        business: Business? = nil,
        matchup: Matchup? = nil,
        staff: [BookingFace] = [],
        mark: Business? = nil
    ) {
        self.title = title
        self.startAt = startAt
        self.locationName = locationName
        self.status = status
        self.business = business
        self.matchup = matchup
        self.staff = staff
        // `business` names the business in the text too (Go spans
        // businesses); a single-business app passes its mark alone.
        self.mark = mark ?? business
    }

    public var body: some View {
        SessionsCard(padding: SessionsSpacing.md) {
            if let matchup {
                fixture(matchup)
            } else {
                booking
            }
        }
    }

    private var when: String? {
        startAt?.formatted(.dateTime.weekday().month().day().hour().minute())
    }

    /// A league fixture, as the league's own rows draw it
    /// on the account schedule: the team lines lead, with no business avatar; then the
    /// meta lines, the business's name after the place; and a badge only
    /// when the caller passes one (never for a plain confirmed booking).
    private func fixture(_ matchup: Matchup) -> some View {
        HStack(spacing: SessionsSpacing.md) {
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                // Spoken as the "Home vs Away" title; drawn as lines.
                TeamMatchupLines(home: matchup.home, away: matchup.away)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(title)
                let place = Self.placeLine([locationName, business?.name])
                if when != nil || !place.isEmpty {
                    VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                        if let when {
                            MatchMetaLine(systemImage: MatchMetaLine<Text>.whenSymbol, when)
                        }
                        if !place.isEmpty {
                            MatchMetaLine(systemImage: MatchMetaLine<Text>.whereSymbol, place)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            if let status {
                StatusBadge(status.label, tone: status.tone)
            }
        }
    }

    /// A booking, tight: who runs it (or the business's mark) leading,
    /// the title, then one line of when and one of who and where.
    private var booking: some View {
        HStack(spacing: SessionsSpacing.md) {
            leading
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(SessionsTypography.rowTitleStrong)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                if let when {
                    Text(when)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .lineLimit(1)
                }
                // Who and where: the lead staff member by name (their face
                // leads the row), then the business and its place.
                let place = Self.placeLine([staffLine, business?.name, locationName])
                if !place.isEmpty {
                    Text(place)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if let status {
                StatusBadge(status.label, tone: status.tone)
            }
        }
    }

    /// The lead staff member's name, "+N" when more run it.
    private var staffLine: String? {
        guard let first = staff.first?.name, !first.isEmpty else { return nil }
        return staff.count > 1 ? "\(first) +\(staff.count - 1)" : first
    }

    /// Who runs it — the staff's photos with the business's mark on their
    /// corner — or the mark alone: the booking summary card's lead, never the
    /// class's photo.
    private var leading: some View {
        BookingPeopleLead(
            staff: staff,
            businessMark: mark.map { BookingFace(id: "business", name: $0.name, url: $0.iconURL, thumbHash: $0.iconThumbHash) },
            ground: brand.surfacePrimaryBackground,
            square: true
        )
    }

    static let thumbnailSize: CGFloat = 52

    /// The business and its place on one line, each named once: a business
    /// whose one location shares its name ("Harbour Yoga Downtown · Harbour Yoga
    /// Downtown") reads "Harbour Yoga Downtown", as the schedule rows do.
    static func placeLine(_ parts: [String?]) -> String {
        var seen: [String] = []
        for part in parts {
            guard let name = part?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { continue }
            if seen.contains(where: { $0.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) { continue }
            seen.append(name)
        }
        return seen.joined(separator: " · ")
    }
}

/// A session's cover art filling whatever frame it's given (a hero's
/// backdrop, a thumbnail), its ThumbHash colour while it loads. Clip it to
/// the shape it sits in.
public struct SessionCoverArt: View {
    private let cover: BookingRowCard.Cover
    private let pointSize: CGFloat
    private let placeholder: BookingRowCard.Cover?
    @Environment(\.sessionsAssetOrigin) private var origin

    /// `pointSize`: the larger side it's drawn at, for the bitmap it fetches.
    /// `placeholder`: a smaller rendition already on screen elsewhere (the
    /// list row the page opened from), drawn under this one until it loads,
    /// so a cover never steps back to its ThumbHash on the way up.
    public init(_ cover: BookingRowCard.Cover, pointSize: CGFloat, placeholder: BookingRowCard.Cover? = nil) {
        self.cover = cover
        self.pointSize = pointSize
        self.placeholder = placeholder
    }

    public var body: some View {
        ZStack {
            thumbHash
            #if canImport(UIKit)
            if let placeholder, placeholder.url != cover.url {
                RemoteImage(url: placeholder.url.resolvingAsset(against: origin), pointSize: pointSize, anySize: true) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    } else {
                        Color.clear
                    }
                }
            }
            RemoteImage(url: resolved, pointSize: pointSize) { phase in
                // Always a view: RemoteImage starts its load in a `.task` on
                // what this returns, and a task on an empty view never runs.
                if case .success(let image) = phase {
                    image.resizable().scaledToFill()
                } else {
                    Color.clear
                }
            }
            #endif
        }
        .accessibilityHidden(true)
    }

    /// The ThumbHash under the photo: at a cover's size the whole blurred
    /// picture, which a flat colour would read as an empty block; a row's
    /// thumbnail keeps the average colour.
    @ViewBuilder
    private var thumbHash: some View {
        let hash = cover.thumbHash ?? placeholder?.thumbHash
        #if canImport(UIKit)
        if pointSize >= 160, let image = ThumbHash.image(fromBase64: hash) {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            ThumbHash.averageColor(fromBase64: hash) ?? Color.sessionsSeparator
        }
        #else
        ThumbHash.averageColor(fromBase64: hash) ?? Color.sessionsSeparator
        #endif
    }

    /// The cover's URL made absolute: the server sends asset URLs relative to
    /// its host (`/assets/images/…`), which an image loader can't fetch alone.
    private var resolved: URL { cover.url.resolvingAsset(against: origin) }
}

/// ``BookingRowCard``'s layout with placeholders in the value positions.
public struct BookingRowCardSkeleton: View {
    private let showsBusiness: Bool

    /// `showsBusiness` matches a card that names the business (Go). Every
    /// card leads with a face or the business's mark.
    public init(showsBusiness: Bool = false) {
        self.showsBusiness = showsBusiness
    }

    public var body: some View {
        SessionsCard(padding: SessionsSpacing.md) {
            HStack(spacing: SessionsSpacing.md) {
                SkeletonView(cornerRadius: \.round).frame(width: BookingRowCard.thumbnailSize, height: BookingRowCard.thumbnailSize)
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    SkeletonText(characters: 18, font: SessionsTypography.rowTitleStrong)
                    if showsBusiness {
                        SkeletonText(characters: 12, font: SessionsTypography.rowSubtitle)
                    }
                    SkeletonText(characters: 22, font: SessionsTypography.caption)
                }
                Spacer(minLength: 0)
                SkeletonView(cornerRadius: \.round).frame(width: 64, height: 22)
            }
        }
        .accessibilityHidden(true)
    }
}

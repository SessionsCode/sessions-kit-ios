import SwiftUI
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

/// What a session row already knows about one of its instructors — enough to
/// draw the sheet's header while the rest of the profile loads.
public struct StaffPreview: Identifiable, Sendable, Hashable {
    public let id: ID
    public let name: String
    public let photoURL: URL?
    public let photoThumbHash: String?

    public init(id: ID, name: String, photoURL: URL?, photoThumbHash: String?) {
        self.id = id
        self.name = name
        self.photoURL = photoURL
        self.photoThumbHash = photoThumbHash
    }
}

/// One of a staff member's next sessions.
public struct StaffUpcomingSession: Identifiable, Sendable, Hashable {
    public let id: ID
    public let title: String
    public let startAt: Date
    public let endAt: Date?
}

/// The staff profile the sheet shows: the web staff bio.
public struct StaffProfile: Sendable, Hashable {
    public let pronouns: String?
    public let bio: String?
    public let socialLinks: [SocialLink]
    public let upcomingSessions: [StaffUpcomingSession]
}

/// The staff on one session, in full. The public schema has no staff root
/// field, so the profile is read through the session the viewer tapped it on.
struct SessionStaffProfilesQuery: CachedGraphQLOperation {
    static let operationName = "SessionStaffProfiles"
    static let document = """
    query SessionStaffProfiles($session: ID!) {
      session(id: $session) {
        id
        staff {
          staffMember {
            id
            pronouns
            bio
            metadata { name values }
            sessions(starting: { upcoming: true }, first: 5) {
              nodes {
                id
                name
                startAt
                endAt
                activity { id name }
              }
            }
          }
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let session: ID
    }

    struct Data: Decodable, Sendable {
        struct Session: Decodable, Sendable {
            struct Staff: Decodable, Sendable {
                struct Member: Decodable, Sendable {
                    struct Metadata: Decodable, Sendable {
                        let name: String
                        let values: [String]
                    }
                    struct Upcoming: Decodable, Sendable {
                        struct Activity: Decodable, Sendable { let id: ID; let name: String }
                        let id: ID
                        let name: String?
                        let startAt: DateTime?
                        let endAt: DateTime?
                        let activity: Activity?
                    }
                    let id: ID
                    let pronouns: String?
                    let bio: String?
                    let metadata: [Metadata]
                    let sessions: GraphQLConnection<Upcoming>
                }
                let staffMember: Member
            }
            let id: ID
            let staff: [Staff]
        }
        let session: Session?
    }

    let variables: Variables
}

extension SessionStaffProfilesQuery.Data.Session.Staff.Member {
    var profile: StaffProfile {
        // Metadata stores handles and paths, not URLs: the shared port of the
        // web's `socialLinkHref` builds the link, as the web staff bio does.
        let links = SocialLinks.items(from: metadata.map { ($0.name, $0.values) })
        return StaffProfile(
            pronouns: pronouns,
            bio: bio,
            socialLinks: links,
            upcomingSessions: sessions.nodes.compactMap { node in
                guard let startAt = node.startAt?.date else { return nil }
                return StaffUpcomingSession(
                    id: node.id,
                    title: node.name ?? node.activity?.name ?? "",
                    startAt: startAt,
                    endAt: node.endAt?.date
                )
            }
        )
    }
}

@MainActor
@Observable
final class StaffProfileModel {
    private(set) var status: LoadStatus<StaffProfile> = .idle
    private let host: VerticalsHost
    private let sessionId: ID
    private let staffId: ID

    init(host: VerticalsHost, sessionId: ID, staffId: ID) {
        self.host = host
        self.sessionId = sessionId
        self.staffId = staffId
        // Opens on the profile as it was last time; `load` refreshes it.
        if let cached = host.client.cached(SessionStaffProfilesQuery(variables: .init(session: sessionId))),
           let member = Self.member(in: cached, staffId: staffId) {
            status = .loaded(member.profile)
        }
    }

    func load() async {
        if case .loaded = status {} else { status = .loading }
        do {
            let result = try await host.client.run(SessionStaffProfilesQuery(variables: .init(session: sessionId)))
            guard let member = Self.member(in: result, staffId: staffId) else {
                status = .failed(L10n.string("staff.notFound"))
                return
            }
            status = .loaded(member.profile)
        } catch {
            if error.isCancellation {
                if case .loading = status { status = .idle }
                return
            }
            // A failed refresh keeps the profile already on screen.
            if case .loaded = status { return }
            status = .failed(error.sessionsFriendlyMessage)
        }
    }

    private static func member(
        in data: SessionStaffProfilesQuery.Data,
        staffId: ID
    ) -> SessionStaffProfilesQuery.Data.Session.Staff.Member? {
        data.session?.staff.first(where: { $0.staffMember.id == staffId })?.staffMember
    }
}

/// A staff member's profile, presented from a session's instructor row:
/// `StaffProfileHeader` (photo with the favourite heart level with it, name,
/// pronouns, bio and social icons), which folds into the bar as the sheet
/// scrolls, then upcoming sessions on date tiles with See all as the card's
/// last row — the web staff sheet. White label and Go both present it; each
/// says what tapping an upcoming session does.
public struct StaffSheet: View {
    let staff: StaffPreview
    let sessionId: ID
    /// Opens one of the staff member's upcoming sessions; the sheet dismisses first.
    let onOpenSession: (StaffUpcomingSession, [StaffUpcomingSession]) -> Void
    /// "See all", for an app with a schedule it can filter to this person.
    let onSeeAll: (() -> Void)?
    /// The business's clock, which the rows' days and times are read on, as
    /// the session page beside the sheet reads its own.
    let timeZone: TimeZone

    @Environment(VerticalsHost.self) private var host
    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    /// The app's language, whatever the phone's region.
    private var locale: Locale { SessionsDateFormat.locale }
    @State private var model: StaffProfileModel?
    @State private var loadStarted = false

    public init(
        staff: StaffPreview,
        sessionId: ID,
        timeZone: TimeZone,
        onOpenSession: @escaping (StaffUpcomingSession, [StaffUpcomingSession]) -> Void,
        onSeeAll: (() -> Void)? = nil
    ) {
        self.staff = staff
        self.sessionId = sessionId
        self.timeZone = timeZone
        self.onOpenSession = onOpenSession
        self.onSeeAll = onSeeAll
    }

    private var profile: StaffProfile? {
        if case .loaded(let profile) = model?.status { return profile }
        return nil
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                    // The row already knows the photo and name, so the header
                    // draws on the first frame; pronouns, the bio and the
                    // links join it once loaded.
                    StaffProfileHeader(
                        staff: staff,
                        pronouns: profile?.pronouns,
                        bio: profile?.bio,
                        links: profile?.socialLinks ?? []
                    )
                    switch model?.status ?? .idle {
                    case .idle, .loading:
                        bodySkeleton
                    case .failed:
                        SessionsInlineError(L10n.string("staff.loadFailed"))
                    case .loaded(let profile):
                        upcomingSection(profile.upcomingSessions)
                    }
                }
                .padding(.horizontal, SessionsSpacing.lg)
                .padding(.bottom, SessionsSpacing.xl)
                .sessionsAnimation(SessionsMotion.swap, value: profile)
            }
            .background(brand.surfaceSecondaryBackground)
            // Empty while the header is on screen; once the name scrolls
            // under the bar, the bar takes it beside a small avatar — the
            // collapsing header every resource page has.
            .sessionsResourceTitle(staff.name) {
                Avatar(name: staff.name, url: staff.photoURL, thumbHash: staff.photoThumbHash, size: 24)
            }
            .toolbar {
                SessionsCloseToolbarItem()
            }
        }
        .presentationDetents([.medium, .large])
        // Made on appear, not only in the task, so a kept answer draws on
        // the first frame rather than after a skeleton.
        .onAppear {
            if model == nil { model = StaffProfileModel(host: host, sessionId: sessionId, staffId: staff.id) }
        }
        .task {
            // Loads once a sheet, over the kept profile if there is one.
            guard !loadStarted else { return }
            loadStarted = true
            let model = self.model ?? StaffProfileModel(host: host, sessionId: sessionId, staffId: staff.id)
            self.model = model
            await model.load()
        }
    }

    /// The bio and the upcoming-sessions card, as placeholders.
    private var bodySkeleton: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
            SkeletonText(characters: 40, font: .body, lines: 3)
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                SkeletonText(characters: 18, font: SessionsTypography.sectionTitle)
                // The upcoming rows' own shape: the date tile, the title over
                // the time, in the same card with the same dividers.
                VStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { index in
                        HStack(spacing: SessionsSpacing.md) {
                            StaffDateTile(date: nil)
                            VStack(alignment: .leading, spacing: 2) {
                                SkeletonText(characters: 18, font: SessionsTypography.rowTitle)
                                SkeletonText(characters: 12, font: SessionsTypography.rowSubtitle)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, SessionsSpacing.lg)
                        .padding(.vertical, SessionsSpacing.md)
                        if index < 2 || onSeeAll != nil {
                            Divider().padding(.leading, StaffDateTile.dividerInset)
                        }
                    }
                    // See all's row, so the card doesn't grow on load.
                    if onSeeAll != nil {
                        seeAllLabel.redacted(reason: .placeholder)
                    }
                }
                .sessionsCardSurface(padding: 0)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: - Upcoming sessions

    @ViewBuilder
    private func upcomingSection(_ sessions: [StaffUpcomingSession]) -> some View {
        if !sessions.isEmpty {
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                SectionHeader(L10n.string("staff.upcoming"))
                VStack(spacing: 0) {
                    ForEach(sessions) { row in
                        Button {
                            dismiss()
                            onOpenSession(row, sessions)
                        } label: {
                            upcomingRow(row)
                        }
                        .buttonStyle(.plain)
                        if row.id != sessions.last?.id || onSeeAll != nil {
                            Divider().padding(.leading, StaffDateTile.dividerInset)
                        }
                    }
                    // The rest of their schedule (the Schedule tab, filtered
                    // to them) as the card's last row: the web list's foot.
                    if let onSeeAll {
                        Button {
                            onSeeAll()
                            dismiss()
                        } label: {
                            seeAllLabel
                        }
                        .buttonStyle(.plain)
                    }
                }
                .sessionsCardSurface(padding: 0)
            }
        }
    }

    /// "See all ›", subdued like the web list's foot and every "See more" row, its text lined up with the rows' titles.
    private var seeAllLabel: some View {
        HStack(spacing: SessionsSpacing.xs) {
            Text(L10n.string("staff.seeAll"))
                .font(SessionsTypography.rowTitle)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(Color.sessionsSubduedText)
        .padding(.leading, StaffDateTile.dividerInset)
        .padding(.trailing, SessionsSpacing.lg)
        .padding(.vertical, SessionsSpacing.md)
        .contentShape(Rectangle())
    }

    private func upcomingRow(_ row: StaffUpcomingSession) -> some View {
        let times = SessionFact.timeRange(start: row.startAt, end: row.endAt, timeZone: timeZone, locale: locale)
        let day = row.startAt.formatted(
            Date.FormatStyle(locale: locale, timeZone: timeZone).weekday(.wide).month(.wide).day()
        )
        return HStack(spacing: SessionsSpacing.md) {
            StaffDateTile(date: row.startAt, timeZone: timeZone)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .font(SessionsTypography.rowTitle)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                // No line limit: at the accessibility text sizes the range
                // wraps rather than losing its end time.
                Text(times)
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.sessionsSubduedText)
        }
        .padding(.horizontal, SessionsSpacing.lg)
        .padding(.vertical, SessionsSpacing.md)
        .contentShape(Rectangle())
        // The tile is drawn for the eye; the row says its whole date aloud.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(row.title), \(day), \(times)"))
        .accessibilityAddTraits(.isButton)
    }
}

/// A calendar-page tile for one upcoming session: the short weekday over the
/// day's numeral on a faint wash, the web's `DateTile` and the home account
/// card's. `nil` draws the box with placeholders, for the skeleton.
struct StaffDateTile: View {
    let date: Date?
    /// The clock the day is read on: the venue's, not the viewer's.
    var timeZone: TimeZone = .autoupdatingCurrent

    static let width: CGFloat = 44
    /// Where a row's divider starts: past the tile, under the title.
    static let dividerInset = SessionsSpacing.lg + width + SessionsSpacing.md

    @Environment(\.brandTheme) private var brand
    /// The app's language, whatever the phone's region.
    private var locale: Locale { SessionsDateFormat.locale }
    /// Grows with Dynamic Type, so a large text size never clips the day.
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = StaffDateTile.width

    var body: some View {
        VStack(spacing: 0) {
            if let date {
                let style = Date.FormatStyle(locale: locale, timeZone: timeZone)
                // "MER", not "MER.": the tile has no room for the abbreviation's dot.
                Text(
                    date.formatted(style.weekday(.abbreviated))
                        .uppercased(with: locale)
                        .trimmingCharacters(in: CharacterSet(charactersIn: "."))
                )
                .font(SessionsTypography.captionSmall.weight(.bold))
                .foregroundStyle(Color.sessionsSubduedText)
                Text(date.formatted(style.day()))
                    .font(SessionsTypography.rowTitleStrong.weight(.heavy))
                    .foregroundStyle(brand.surfacePrimaryText)
            } else {
                SkeletonText(characters: 3, font: SessionsTypography.captionSmall)
                SkeletonText(characters: 2, font: SessionsTypography.rowTitleStrong)
            }
        }
        .lineLimit(1)
        .monospacedDigit()
        .frame(width: side)
        .frame(minHeight: side)
        .background(
            brand.surfacePrimaryText.opacity(0.06),
            in: RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous)
        )
        .accessibilityHidden(true)
    }
}

/// Maps `SocialPlatform` values to their branded glyph (served from the same
/// static-assets path the web uses) and display label.
public enum SocialPlatformInfo {
    /// File extension per platform, mirroring the web `SocialIcon` map.
    private static let rasterExtensions: [String: String] = [
        "bluesky": "png", "facebook": "webp", "instagram": "png", "mastodon": "png",
        "threads": "png", "tiktok": "png", "x": "png", "youtube": "webp",
    ]

    public static func iconURL(for platform: String, origin: URL) -> URL? {
        guard let ext = rasterExtensions[platform] else { return nil } // website -> SF Symbol
        return URL(string: "/assets/static/icons/social/\(platform).\(ext)?w=48", relativeTo: origin)?.absoluteURL
    }

    public static func fallbackSymbol(for platform: String) -> String {
        platform == "website" ? "globe" : "link"
    }

    public static func label(for platform: String) -> String {
        switch platform {
        case "x": return "X"
        case "tiktok": return "TikTok"
        case "youtube": return "YouTube"
        case "website": return L10n.string("staff.social.website")
        default: return platform.capitalized
        }
    }
}

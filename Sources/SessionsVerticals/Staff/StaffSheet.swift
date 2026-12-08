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

/// A staff member's profile, presented from a session's instructor row: photo,
/// name, pronouns and the favourite heart, then the bio, upcoming sessions and
/// branded social links — the web staff bio. White label and Go both present
/// it; each says what tapping an upcoming session does.
public struct StaffSheet: View {
    let staff: StaffPreview
    let sessionId: ID
    /// Opens one of the staff member's upcoming sessions; the sheet dismisses first.
    let onOpenSession: (StaffUpcomingSession, [StaffUpcomingSession]) -> Void
    /// "See all", for an app with a schedule it can filter to this person.
    let onSeeAll: (() -> Void)?

    @Environment(VerticalsHost.self) private var host
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.brandTheme) private var brand
    @State private var model: StaffProfileModel?
    @State private var loadStarted = false

    public init(
        staff: StaffPreview,
        sessionId: ID,
        onOpenSession: @escaping (StaffUpcomingSession, [StaffUpcomingSession]) -> Void,
        onSeeAll: (() -> Void)? = nil
    ) {
        self.staff = staff
        self.sessionId = sessionId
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
                    header
                    switch model?.status ?? .idle {
                    case .idle, .loading:
                        bodySkeleton
                    case .failed:
                        SessionsInlineError(L10n.string("staff.loadFailed"))
                    case .loaded(let profile):
                        if let bio = profile.bio, !bio.isEmpty {
                            Text(bio)
                                .font(.body)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        upcomingSection(profile.upcomingSessions)
                        socialSection(profile.socialLinks)
                    }
                }
                .padding()
                .sessionsAnimation(SessionsMotion.swap, value: profile)
            }
            .background(brand.surfaceSecondaryBackground)
            .navigationTitle(L10n.string("staff.title"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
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

    private var header: some View {
        VStack(spacing: SessionsSpacing.sm) {
            Avatar(name: staff.name, url: staff.photoURL, thumbHash: staff.photoThumbHash, size: 96)
            Text(staff.name)
                .font(SessionsTypography.heroTitle)
                .multilineTextAlignment(.center)
            if let pronouns = profile?.pronouns, !pronouns.isEmpty {
                Text(pronouns)
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
            FavoriteInstructorButton(staffId: staff.id, name: staff.name)
        }
        .frame(maxWidth: .infinity)
    }

    /// The bio and the upcoming-sessions card, as placeholders.
    private var bodySkeleton: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
            SkeletonText(characters: 40, font: .body, lines: 3)
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                SkeletonText(characters: 18, font: SessionsTypography.sectionTitle)
                // The upcoming rows' own shape: the date and time column, the
                // title, in the same card with the same dividers.
                VStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { index in
                        HStack(spacing: SessionsSpacing.md) {
                            VStack(alignment: .leading, spacing: 2) {
                                SkeletonText(characters: 9, font: SessionsTypography.caption.weight(.semibold))
                                SkeletonText(characters: 7, font: SessionsTypography.caption)
                            }
                            .frame(width: 84, alignment: .leading)
                            SkeletonText(characters: 18, font: SessionsTypography.rowTitle)
                            Spacer(minLength: 0)
                        }
                        .padding(SessionsSpacing.lg)
                        if index < 2 {
                            Divider().padding(.leading, SessionsSpacing.lg)
                        }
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
                SectionHeader(L10n.string("staff.upcoming")) {
                    if let onSeeAll {
                        Button(L10n.string("staff.seeAll")) {
                            onSeeAll()
                            dismiss()
                        }
                        .font(SessionsTypography.caption.weight(.semibold))
                        .foregroundStyle(brand.accentTextColor)
                    }
                }
                VStack(spacing: 0) {
                    ForEach(sessions) { row in
                        Button {
                            dismiss()
                            onOpenSession(row, sessions)
                        } label: {
                            HStack(spacing: SessionsSpacing.md) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(row.startAt.formatted(.dateTime.weekday(.abbreviated).month().day()))
                                        .font(SessionsTypography.caption.weight(.semibold))
                                        .foregroundStyle(brand.accentTextColor)
                                    Text(row.startAt.formatted(.dateTime.hour().minute()))
                                        .font(SessionsTypography.caption)
                                        .foregroundStyle(Color.sessionsSubduedText)
                                }
                                .frame(width: 84, alignment: .leading)
                                Text(row.title)
                                    .font(SessionsTypography.rowTitle)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.sessionsSubduedText)
                            }
                            .padding(SessionsSpacing.lg)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if row.id != sessions.last?.id {
                            Divider().padding(.leading, SessionsSpacing.lg)
                        }
                    }
                }
                .sessionsCardSurface(padding: 0)
            }
        }
    }

    // MARK: - Social links

    @ViewBuilder
    private func socialSection(_ links: [SocialLink]) -> some View {
        if !links.isEmpty {
            VStack(spacing: 0) {
                ForEach(links) { link in
                    Button {
                        openURL(link.url)
                    } label: {
                        HStack(spacing: SessionsSpacing.md) {
                            socialIcon(for: link.platform)
                                .frame(width: 24, height: 24)
                            Text(link.displayText)
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.sessionsSubduedText)
                        }
                        .padding(SessionsSpacing.lg)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if link.id != links.last?.id {
                        Divider().padding(.leading, 52)
                    }
                }
            }
            .sessionsCardSurface(padding: 0)
        }
    }

    @ViewBuilder
    private func socialIcon(for platform: String) -> some View {
        if let url = SocialPlatformInfo.iconURL(for: platform, origin: host.webOrigin) {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFit()
            } placeholder: {
                Image(systemName: SocialPlatformInfo.fallbackSymbol(for: platform))
                    .foregroundStyle(brand.accentTextColor)
            }
        } else {
            Image(systemName: SocialPlatformInfo.fallbackSymbol(for: platform))
                .foregroundStyle(brand.accentTextColor)
        }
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

import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// The top of a staff member's profile: their big photo with the favourite heart
/// beside it, level with its foot (where a business's page keeps its
/// heart, by its mark), their name and pronouns, then the bio and the row of
/// round social icons the business footer uses — the web sheet's header and
/// `InstructorBio`, in one block. It is a `SessionsResourceHeader`, so in a
/// page given `sessionsResourceTitle` the name folds into the bar as it
/// scrolls.
///
/// The pieces stand alone for a surface that shows less (a long-press
/// preview of the instructor chip): leave out the heart, the bio or the links.
public struct StaffProfileHeader: View {
    let staff: StaffPreview
    let pronouns: String?
    let bio: String?
    let links: [SocialLink]
    let showsFavorite: Bool
    /// The photo's side; the sheet's is 72.
    let avatarSize: CGFloat

    @Environment(VerticalsHost.self) private var host

    public init(
        staff: StaffPreview,
        pronouns: String? = nil,
        bio: String? = nil,
        links: [SocialLink] = [],
        showsFavorite: Bool = true,
        avatarSize: CGFloat = 72
    ) {
        self.staff = staff
        self.pronouns = pronouns
        self.bio = bio
        self.links = links
        self.showsFavorite = showsFavorite
        self.avatarSize = avatarSize
    }

    public var body: some View {
        SessionsResourceHeader(staff.name, subtitle: pronouns) {
            // The big photo with the heart beside it, level with its foot,
            // as the business home keeps its heart beside its mark; the
            // name is the heading under them.
            HStack(alignment: .bottom, spacing: SessionsSpacing.sm + 2) {
                Avatar(name: staff.name, url: staff.photoURL, thumbHash: staff.photoThumbHash, size: avatarSize)
                    .accessibilityHidden(true)
                if showsFavorite {
                    FavoriteInstructorButton(staffId: staff.id, name: staff.name, style: .profile)
                        .padding(.bottom, 4)
                }
                Spacer(minLength: 0)
            }
        } accessory: {
            if (bio?.isEmpty == false) || !links.isEmpty {
                VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                    if let bio, !bio.isEmpty {
                        Text(bio)
                            .font(.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !links.isEmpty {
                        // The business footer's row: the platforms' own marks
                        // in round accent wells, 44 pt targets, wrapping.
                        SocialIconRow(links: links, origin: host.webOrigin)
                    }
                }
                .padding(.top, SessionsSpacing.xs)
            }
        }
    }
}

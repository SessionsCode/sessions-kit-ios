import SwiftUI
import SessionsDesignSystem

/// A business's Account (or its Schedule's "My bookings") while signed out:
/// its mark on top of a card washed in its colour, what signing in brings,
/// Sign in, which opens the app's own sign-in, and — on the Account — a
/// public page to browse beside it. The web's `BusinessAccountSignedOut`,
/// word for word. A designed page rather than a bare placeholder, since it
/// is the whole tab for everyone who hasn't signed in.
public struct BusinessSignInPrompt: View {
    private let businessName: String?
    private let iconURL: URL?
    private let title: String
    private let message: String?
    /// The Account's own copy lists what an account here holds; a page's
    /// own copy (the Schedule's My bookings) leaves the list out.
    private let showsPerks: Bool
    private let onSignIn: @MainActor () -> Void
    private let onBrowse: (@MainActor () -> Void)?

    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary
    @ScaledMetric(relativeTo: .title) private var mark: CGFloat = 72
    @ScaledMetric(relativeTo: .body) private var perkIcon: CGFloat = 32

    /// Without a `title`, the Account's copy and its perks: "Sign in to see
    /// your account". `onBrowse` adds the vocabulary's "Browse classes",
    /// for the host to open the business's Schedule.
    public init(
        businessName: String?,
        iconURL: URL?,
        title: String? = nil,
        message: String? = nil,
        onSignIn: @escaping @MainActor () -> Void,
        onBrowse: (@MainActor () -> Void)? = nil
    ) {
        self.businessName = businessName?.nilIfBlank
        self.iconURL = iconURL
        self.showsPerks = title == nil
        self.title = title ?? L10n.string("signInPrompt.title", table: .account)
        self.message = title == nil ? L10n.string("signInPrompt.message", table: .account) : message
        self.onSignIn = onSignIn
        self.onBrowse = onBrowse
    }

    private var perks: [(icon: String, label: String)] {
        [
            ("calendar", L10n.string("signInPrompt.perk.bookings", table: .account)),
            ("ticket", L10n.string("signInPrompt.perk.passes", table: .account)),
            ("trophy", L10n.string("signInPrompt.perk.progress", table: .account)),
        ]
    }

    public var body: some View {
        VStack(spacing: SessionsSpacing.xl) {
            Avatar(name: businessName ?? "", url: iconURL, size: mark, rounded: true, brandFill: true)
                .shadow(color: .black.opacity(0.14), radius: 8, y: 4)
                .accessibilityHidden(true)
            VStack(spacing: SessionsSpacing.sm) {
                Text(title)
                    .font(SessionsTypography.heroTitle)
                    .foregroundStyle(brand.surfacePrimaryText)
                    .accessibilityAddTraits(.isHeader)
                if let message {
                    Text(message)
                        .font(SessionsTypography.body)
                        .foregroundStyle(brand.surfacePrimaryTextSubdued)
                }
            }
            .multilineTextAlignment(.center)
            if showsPerks {
                perkList
            }
            VStack(spacing: SessionsSpacing.sm) {
                Button(L10n.string("signInPrompt.action", table: .account), action: onSignIn)
                    .buttonStyle(.sessions(.primary, fullWidth: onBrowse != nil))
                if let onBrowse {
                    Button(vocabulary.accountEmptyAction, action: onBrowse)
                        .buttonStyle(.sessions(.secondary, fullWidth: true))
                }
            }
            .frame(maxWidth: onBrowse != nil ? 320 : nil)
        }
        .padding(.horizontal, SessionsSpacing.xl)
        .padding(.vertical, SessionsSpacing.xxl)
        .frame(maxWidth: .infinity)
        .background {
            // The brand's colour, washed in from the top edge so the mark
            // sits on its own colour, under the page's own card.
            RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
                .fill(brand.surfacePrimaryBackground)
                .overlay {
                    RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
                        .fill(LinearGradient(
                            colors: [brand.accentColor.opacity(0.16), brand.accentColor.opacity(0)],
                            startPoint: .top,
                            endPoint: UnitPoint(x: 0.5, y: 0.7)
                        ))
                }
        }
        .padding(SessionsSpacing.lg)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// What signing in shows: each line behind its icon in an accent-tinted
    /// circle, in a card of the page's own surface.
    private var perkList: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            ForEach(perks, id: \.label) { perk in
                HStack(spacing: SessionsSpacing.md) {
                    Image(systemName: perk.icon)
                        .font(SessionsTypography.body.weight(.semibold))
                        .imageScale(.small)
                        .foregroundStyle(brand.accentTextColor)
                        .frame(width: perkIcon, height: perkIcon)
                        .background(brand.accentColor.opacity(0.14), in: Circle())
                        .accessibilityHidden(true)
                    Text(perk.label)
                        .font(SessionsTypography.body)
                        .foregroundStyle(brand.surfacePrimaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.horizontal, SessionsSpacing.lg)
        .padding(.vertical, SessionsSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            brand.surfacePrimaryBackground,
            in: RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
                .strokeBorder(brand.surfacePrimaryText.opacity(0.08))
        }
    }
}

#if DEBUG
#Preview("Signed out") {
    BusinessSignInPrompt(businessName: "Harbour Yoga Downtown", iconURL: nil, onSignIn: {}, onBrowse: {})
        .frame(maxHeight: .infinity)
        .background(BrandTheme.sessionsChrome.surfaceSecondaryBackground)
}
#endif

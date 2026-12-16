import SwiftUI

/// An invitation riding along with a step that owns the primary action: the
/// account a guest is offered on a confirmation, and the passkey a sign-up's
/// code step offers. The native twin of the web's `InviteCard` (and
/// `PasskeyCard` with `emphasis="subdued"`, which draws the same card).
///
/// The whole card is the call to action. Its action is a wide tinted strip
/// along its foot, not a second filled button, and a tap anywhere on the card
/// presses it. It sits on the surface under it, behind a hairline touched
/// with the accent, with a soft pool of the accent rising from behind the
/// media. Its words use the type of the rows around it (the body face,
/// semibold), never a brand's display face.
public struct SessionsInviteCard<Media: View>: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let heading: String
    private let description: String?
    private let actionLabel: String
    private let actionSystemImage: String?
    private let isBusy: Bool
    private let surface: Color?
    private let action: () -> Void
    private let media: Media

    /// - Parameter actionSystemImage: Drawn before the label on the strip.
    /// - Parameter isBusy: What the action started is on its way: the arrow
    ///   turns to a spinner and the card stops taking taps.
    /// - Parameter surface: The surface the card is drawn on, when what is
    ///   behind it would otherwise show through (the sign-in sheet's wash).
    ///   Nil leaves it clear, on the sheet it sits in.
    public init(
        heading: String,
        description: String? = nil,
        actionLabel: String,
        actionSystemImage: String? = nil,
        isBusy: Bool = false,
        surface: Color? = nil,
        action: @escaping () -> Void,
        @ViewBuilder media: () -> Media
    ) {
        self.heading = heading
        self.description = description
        self.actionLabel = actionLabel
        self.actionSystemImage = actionSystemImage
        self.isBusy = isBusy
        self.surface = surface
        self.action = action
        self.media = media()
    }

    public var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    media
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                        Text(heading)
                            .font(SessionsTypography.rowTitleStrong)
                            .foregroundStyle(brand.surfacePrimaryText)
                        if let description {
                            Text(description)
                                .font(SessionsTypography.rowSubtitle)
                                .foregroundStyle(brand.surfacePrimaryTextSubdued)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                strip
            }
            .padding(SessionsSpacing.lg)
            .contentShape(RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous))
        }
        .buttonStyle(InviteCardStyle(surface: surface, reduceMotion: reduceMotion))
        .disabled(isBusy)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isBusy ? Text(L10n.string("loading.accessibilityLabel")) : Text(verbatim: ""))
    }

    /// The strip along the foot: the accent at about a ninth, its label half
    /// the accent and half the text — a light accent mixed any lighter misses
    /// 4.5:1 on the strip.
    private var strip: some View {
        HStack(spacing: 10) {
            if let actionSystemImage {
                Image(systemName: actionSystemImage)
                    .font(.system(size: 17, weight: .semibold))
                    .accessibilityHidden(true)
            }
            Text(actionLabel)
                .font(.subheadline.weight(.semibold))
            Spacer(minLength: SessionsSpacing.sm)
            ZStack {
                Image(systemName: "arrow.right")
                    .font(.system(size: 14, weight: .semibold))
                    .opacity(isBusy ? 0 : 1)
                if isBusy {
                    ProgressView()
                        .controlSize(.small)
                        .tint(brand.accentColor)
                        .transition(.opacity)
                }
            }
            .frame(width: 18, height: 18)
            .accessibilityHidden(true)
        }
        .foregroundStyle(InviteCardStyle.stripText(brand))
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 48)
        // The fill is the strip's own background, so it grows with the label
        // at large text sizes instead of leaving it outside a fixed 48pt band.
        .background { InviteCardStripFill() }
        .sessionsAnimation(value: isBusy)
    }
}

/// The strip's tint. Its own view, inside the button's label, so it reads
/// the pressed state the card's style puts in the environment there.
private struct InviteCardStripFill: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.inviteCardPressed) private var isPressed

    var body: some View {
        RoundedRectangle(cornerRadius: max(brand.radii.card - 6, 0), style: .continuous)
            .fill(brand.accentColor.opacity(isPressed ? 0.17 : 0.11))
    }
}

private struct InviteCardPressedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Whether the invite card around this view is pressed: a press anywhere
    /// on the card deepens its strip.
    fileprivate var inviteCardPressed: Bool {
        get { self[InviteCardPressedKey.self] }
        set { self[InviteCardPressedKey.self] = newValue }
    }
}

/// How the card answers a press: the strip deepens and the card gives a
/// little.
private struct InviteCardStyle: ButtonStyle {
    @Environment(\.brandTheme) private var brand
    let surface: Color?
    let reduceMotion: Bool

    /// Half the accent, half the theme's text.
    static func stripText(_ brand: BrandTheme) -> Color {
        brand.accentColor.mix(with: brand.surfacePrimaryText, by: 0.5)
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            // The strip draws its own fill; this tells it the card is pressed,
            // so a press anywhere on the card deepens it.
            .environment(\.inviteCardPressed, configuration.isPressed)
            .modifier(InviteCardChrome(surface: surface, emphasized: configuration.isPressed))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.99 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// The card's surface, glow and hairline, shared with the faces that have no
/// action (the passkey card once it is saved).
struct InviteCardChrome: ViewModifier {
    @Environment(\.brandTheme) private var brand
    let surface: Color?
    var emphasized: Bool = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
        let tone = brand.accentColor
        content
            .background {
                ZStack {
                    if let surface { surface }
                    // A soft pool of the accent behind the media, wider than tall.
                    Circle()
                        .fill(RadialGradient(colors: [tone.opacity(0.10), tone.opacity(0)], center: .center, startRadius: 0, endRadius: 128))
                        .frame(width: 256, height: 256)
                        .scaleEffect(x: 1, y: 0.5625)
                        .position(x: SessionsSpacing.lg + 20, y: SessionsSpacing.lg + 20)
                }
                .clipShape(shape)
                .accessibilityHidden(true)
            }
            // A hairline of the text touched with the accent: the web's
            // `color-mix(tone 16%, text 10%)`.
            .overlay {
                shape.strokeBorder(
                    tone.mix(with: brand.surfacePrimaryText, by: 0.34).opacity(emphasized ? 0.4 : 0.24),
                    lineWidth: 1
                )
            }
    }
}

/// An invite card's face with nothing left to press: its media and words on
/// the same card, the strip folded away.
struct SessionsInviteCardFace<Media: View>: View {
    @Environment(\.brandTheme) private var brand
    let heading: String
    let description: String?
    let surface: Color?
    @ViewBuilder let media: Media

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            media
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                Text(heading)
                    .font(SessionsTypography.rowTitleStrong)
                    .foregroundStyle(brand.surfacePrimaryText)
                if let description {
                    Text(description)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(brand.surfacePrimaryTextSubdued)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(SessionsSpacing.lg)
        .modifier(InviteCardChrome(surface: surface))
        .accessibilityElement(children: .combine)
    }
}

/// The business a guest has just paid, leading their Sessions account: its
/// avatar with the Sessions badge tucked under its bottom-right corner. The
/// sign-in sheet's head (`SignInIdentity.business`), folded to an invite
/// card's media — the web's `AccountConnectionMedallion`. The badge is still
/// at this size: no ping.
public struct SessionsAccountMedallion: View {
    private let name: String
    private let iconURL: URL?
    private let iconThumbHash: String?

    public init(name: String, iconURL: URL?, iconThumbHash: String? = nil) {
        self.name = name
        self.iconURL = iconURL
        self.iconThumbHash = iconThumbHash
    }

    public var body: some View {
        Avatar(name: name, url: iconURL, thumbHash: iconThumbHash, size: 40, rounded: true, brandFill: true)
            .overlay(alignment: .bottomTrailing) {
                SignInSessionsBadge(size: 18, pings: false)
                    .offset(x: 6, y: 6)
            }
            .padding(.trailing, 4)
            .padding(.bottom, 4)
            .accessibilityHidden(true)
    }
}

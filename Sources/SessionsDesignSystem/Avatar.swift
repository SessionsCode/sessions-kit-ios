import SwiftUI

/// A circular avatar that loads a remote image when available and otherwise
/// renders initials on a tone of the brand's accent (``AvatarPalette``). Used for staff, the business
/// icon, and the signed-in user.
public struct Avatar: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.sessionsAssetOrigin) private var assetOrigin

    private let name: String?
    private let url: URL?
    private let thumbHash: String?
    private let size: CGFloat
    private let rounded: Bool
    private let onAccent: Bool
    private let brandFill: Bool

    /// - Parameter onAccent: The avatar sits on the accent (a brand-gradient
    ///   hero), where the usual accent-tinted initials all but vanish. The
    ///   monogram then fills with the accent's on colour and draws its letters
    ///   in the accent — the pair the brand guarantees AA contrast for. Wins
    ///   over `brandFill`: a gradient mark on a gradient hero would vanish too.
    /// - Parameter brandFill: Paint the initials placeholder on the brand
    ///   gradient (``BrandTheme/monogram``) instead of the accent tint. Turn
    ///   it on for a business's own avatar, so its default mark matches the
    ///   web; a theme with no gradient keeps the tint.
    public init(
        name: String?,
        url: URL? = nil,
        thumbHash: String? = nil,
        size: CGFloat = 40,
        rounded: Bool = false,
        onAccent: Bool = false,
        brandFill: Bool = false
    ) {
        self.name = name
        self.url = url
        self.thumbHash = thumbHash
        self.size = size
        self.rounded = rounded
        self.onAccent = onAccent
        self.brandFill = brandFill
    }

    public var body: some View {
        Group {
            if let url = url?.resolvingAsset(against: assetOrigin) {
                #if canImport(UIKit)
                // Draws SVG logos too, which `AsyncImage` can't.
                RemoteImage(url: url, pointSize: size) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .empty:
                        thumbHashFill
                    case .failure:
                        placeholder
                    }
                }
                #else
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .empty:
                        thumbHashFill
                    default:
                        placeholder
                    }
                }
                #endif
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay {
            shape.stroke(brand.surfacePrimaryBorder.opacity(0.5), lineWidth: 0.5)
        }
    }

    /// Round avatars follow the brand's round radius and rounded ones cap at
    /// it — the web's `min(22%, base × 8)` — so a brand that squares its
    /// corners squares its avatars too.
    private var shape: AnyShape {
        rounded
            ? AnyShape(RoundedRectangle(cornerRadius: Self.roundedCornerRadius(size: size, radii: brand.radii), style: .continuous))
            : AnyShape(brand.radii.roundShape)
    }

    /// A `rounded` avatar's corner at `size`, for a stand-in drawn in its
    /// place to wear the same shape.
    public static func roundedCornerRadius(size: CGFloat, radii: BrandRadii) -> CGFloat {
        min(size * 0.28, radii.round)
    }

    @ViewBuilder
    private var placeholder: some View {
        if onAccent {
            brand.accentOnColor
                .overlay { initialsText.foregroundStyle(brand.accentColor) }
        } else if brandFill, let monogram = brand.monogram {
            monogram.linearGradient
                .overlay { initialsText.foregroundStyle(monogram.inkColor) }
        } else {
            // A tone of the accent picked by the person, with initials that
            // clear AA — the web `Avatar`'s `avatarColors`.
            let colors = AvatarPalette.colors(seed: name ?? "", accentHex: brand.accentHex)
            colors.fill
                .overlay { initialsText.foregroundStyle(colors.ink) }
        }
    }

    private var initialsText: some View {
        Text(initials)
            .font(.system(size: size * 0.4, weight: .semibold, design: .rounded))
    }

    /// Shown while the remote image loads: the ThumbHash average color when
    /// available, otherwise the initials placeholder.
    @ViewBuilder
    private var thumbHashFill: some View {
        if let color = ThumbHash.averageColor(fromBase64: thumbHash) {
            color
        } else {
            placeholder
        }
    }

    private var initials: String {
        Self.initials(for: name)
    }

    /// Web's `getInitials`: each word's first letter or digit, so leading
    /// punctuation is skipped — `[Demo] Test Co` reads `DC`, not `[T`. Two
    /// words or more give the first and last word's
    /// initials. A name with no letter or digit keeps its first character, and
    /// an empty one reads `?`. Android's `initials()` is the same rule.
    public static func initials(for name: String?) -> String {
        let trimmed = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "?" }
        let found = trimmed
            .split(whereSeparator: \.isWhitespace)
            .compactMap { word in word.first { $0.isLetter || $0.isNumber } }
        switch found.count {
        case 0: return String(first).uppercased()
        case 1: return String(found[0]).uppercased()
        default: return (String(found[0]) + String(found[found.count - 1])).uppercased()
        }
    }
}

public extension EnvironmentValues {
    /// The site an image path the API hands back host-relative
    /// (`/assets/images/…`, as a staff member's `profileImage` comes) is
    /// fetched from: the app's web origin, set once at its root. Without it a
    /// relative path can't load, and a person's photo fell back to initials.
    @Entry var sessionsAssetOrigin: URL? = nil
}

public extension URL {
    /// This URL made absolute against `origin` when it is host-relative; an
    /// absolute or file URL, or a nil origin, leaves it as it is.
    func resolvingAsset(against origin: URL?) -> URL {
        guard scheme == nil, let origin,
              let resolved = URL(string: relativeString, relativeTo: origin)?.absoluteURL
        else { return self }
        return resolved
    }
}

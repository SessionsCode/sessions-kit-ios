import SwiftUI
import SessionsDesignSystem

/// The header's measures, outside the generic type so callers can read them
/// without naming a mark.
public enum CardFloatingHeaderMetrics {
    /// The header's height under the status bar: a bar's.
    public static let height: CGFloat = 60
    /// The pill's height (``BusinessBrandTitle``'s minimum), centred on the
    /// buttons' row so the buttons sit where the card's own Share sat.
    public static let pillHeight: CGFloat = 44
}

#if canImport(UIKit)

/// A card's or sheet's header once its heading has scrolled away under its
/// photo: what a pushed page's bar holds — a pill naming the thing (a
/// session, a product) with a line under it, and Share — with the close
/// button leading, since a card scrolled down can no longer be pulled away.
/// Over a wash of the page's surface, as the business home's bar.
///
/// The pill leads with a mark: the business's avatar for a session (its
/// page's `BusinessBrandTitle`), or the thing's own picture where it has
/// one — a product's small card, as the web's and Android's product sheets
/// draw it. Shared by a session's page in a carousel card and a product's
/// sheet.
public struct CardFloatingHeader<Mark: View>: View {
    /// The status bar's height once the card has grown over it.
    let topInset: CGFloat
    let businessName: String?
    let iconURL: URL?
    let title: String
    /// The line under the title: a session's day and time, a product's kind
    /// and whose it is.
    let subtitle: String?
    /// The pill's own mark, in place of the business's avatar.
    let mark: Mark?
    let onShare: (() -> Void)?
    let onClose: () -> Void

    /// A pill led by `mark`: the thing's own picture, about 28 pt tall.
    public init(
        topInset: CGFloat = 0,
        businessName: String?,
        title: String,
        subtitle: String? = nil,
        onShare: (() -> Void)? = nil,
        onClose: @escaping () -> Void,
        @ViewBuilder mark: () -> Mark
    ) {
        self.topInset = topInset
        self.businessName = businessName
        self.iconURL = nil
        self.title = title
        self.subtitle = subtitle
        self.mark = mark()
        self.onShare = onShare
        self.onClose = onClose
    }

    @Environment(\.brandTheme) private var brand
    @State private var width: CGFloat = 0

    /// Room for the pill: the row less the two buttons, their gaps and margins.
    private var pillCap: CGFloat {
        max(120, width - 2 * (CardHeaderButton.size + SessionsSpacing.sm) - 2 * SessionsSpacing.lg)
    }

    /// What VoiceOver reads for the pill: the business only when the line
    /// under the title doesn't already name it ("Membership for TREMBLE
    /// Ottawa"), so it's never said twice.
    private var spokenLabel: String {
        let business = businessName.flatMap { name in
            subtitle?.localizedStandardContains(name) == true ? nil : name
        }
        return [business, title, subtitle].compactMap { $0 }.joined(separator: ", ")
    }

    public var body: some View {
        HStack(spacing: SessionsSpacing.sm) {
            CardHeaderButton(SessionsCloseButton.label, systemImage: "xmark", action: onClose)
            if let mark, !title.isEmpty {
                markedPill(mark)
            } else if let businessName, !title.isEmpty {
                // The thing in small, in the business's mark: its title,
                // and its line under it.
                BusinessBrandTitle(name: title, iconURL: iconURL, maxWidth: pillCap, subtitle: subtitle)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(spokenLabel)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityShowsLargeContentViewer {
                        Text(spokenLabel)
                    }
            } else {
                Text(title)
                    .font(SessionsTypography.rowTitleStrong)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityShowsLargeContentViewer()
            }
            Spacer(minLength: 0)
            if let onShare {
                CardHeaderButton(LinkShareSheet.actionLabel, systemImage: "square.and.arrow.up", action: onShare)
            }
        }
        .padding(.horizontal, SessionsSpacing.lg)
        .padding(.top, topInset + SessionsSpacing.md - (CardFloatingHeaderMetrics.pillHeight - CardHeaderButton.size) / 2)
        // Under the status bar once the card has grown over it.
        .frame(height: topInset + CardFloatingHeaderMetrics.height, alignment: .top)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background {
            // The page's surface behind the clock and the buttons, easing
            // out just below them, so nothing scrolls legibly under the header.
            brand.surfaceSecondaryBackground
                .overlay(alignment: .bottom) {
                    LinearGradient(
                        colors: [brand.surfaceSecondaryBackground, brand.surfaceSecondaryBackground.opacity(0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 24)
                    .offset(y: 24)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// `BusinessBrandTitle`'s shape with the thing's own mark leading: the
    /// title, and the quieter line under it, one line each.
    private func markedPill(_ mark: Mark) -> some View {
        HStack(spacing: SessionsSpacing.sm) {
            mark
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(subtitle == nil ? SessionsTypography.rowTitleStrong : .subheadline.weight(.semibold))
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: pillCap, alignment: .leading)
        .padding(.vertical, 2)
        .frame(minHeight: CardFloatingHeaderMetrics.pillHeight)
        // A bar item: it stops growing at the largest standard size, and a
        // long press shows it whole, as the system's bar items do.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
        .accessibilityAddTraits(.isHeader)
        .accessibilityShowsLargeContentViewer {
            Text(spokenLabel)
        }
    }
}

public extension CardFloatingHeader where Mark == EmptyView {
    /// A pill led by the business's avatar (``BusinessBrandTitle``), as a
    /// session's page names it.
    init(
        topInset: CGFloat = 0,
        businessName: String?,
        iconURL: URL?,
        title: String,
        subtitle: String? = nil,
        onShare: (() -> Void)? = nil,
        onClose: @escaping () -> Void
    ) {
        self.topInset = topInset
        self.businessName = businessName
        self.iconURL = iconURL
        self.title = title
        self.subtitle = subtitle
        self.mark = nil
        self.onShare = onShare
        self.onClose = onClose
    }
}

/// A round glass button at a card's or sheet's top: Share (or close) at
/// rest, then close and Share in its floating header — one size and one
/// place, so nothing jumps or grows as the header takes over. Drawn at a
/// compact 36 pt, touched at a full 44 pt; its glyph follows the text size
/// up to a bar item's largest, and a long press shows it in the large
/// content viewer, as the system's bar buttons do.
public struct CardHeaderButton: View {
    public static let size: CGFloat = 36

    let label: String
    let systemImage: String
    let action: () -> Void

    @Environment(\.brandTheme) private var brand

    public init(_ label: String, systemImage: String, action: @escaping () -> Void) {
        self.label = label
        self.systemImage = systemImage
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(SessionsTypography.rowSubtitle.weight(.semibold))
                .imageScale(.medium)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(brand.surfacePrimaryText)
                .frame(width: Self.size, height: Self.size)
                .glassEffect(.regular.tint(brand.surfacePrimaryBackground.opacity(0.55)).interactive(), in: Circle())
                .contentShape(Circle().inset(by: -4))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer {
            Label(label, systemImage: systemImage)
        }
    }
}
#endif

import SwiftUI
import SessionsDesignSystem
import SessionsModels

// What a press and hold on Discover shows: the business (or the activity)
// a tap opens, on ``SessionsPeekCard`` in the business's own colours — its
// cover band and mark, then its name, where and what's on, and what's next.
// Under it, the tap's own destination, then Book and the viewer's account
// there (as a favorite card's long press offers), and the heart.

/// A business on Discover, larger: its band and mark, its name and line,
/// then its next few activities with when each one is next.
struct DiscoveryBusinessPeek: View {
    let business: DiscoveryBusiness
    let origin: URL
    var eyebrow: String? = nil
    let title: String
    let subtitle: String?
    /// Each activity's name and when it's next, up to a few.
    var lines: [(name: String, when: String?)] = []

    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DiscoveryCoverBand(business: business, origin: origin)
            SessionsPeekCaption(eyebrow: eyebrow, title: title, subtitle: subtitle) {
                if !lines.isEmpty {
                    VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                        ForEach(Array(lines.prefix(4).enumerated()), id: \.offset) { _, line in
                            VStack(alignment: .leading, spacing: 0) {
                                Text(line.name)
                                    .font(SessionsTypography.rowTitleStrong)
                                    .foregroundStyle(brand.surfacePrimaryText)
                                    .lineLimit(1)
                                if let when = line.when {
                                    Text(when)
                                        .font(SessionsTypography.caption)
                                        .foregroundStyle(brand.surfacePrimaryTextSubdued)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                    .padding(.top, SessionsSpacing.sm)
                }
            }
            // Clear of the mark hanging below the band.
            .padding(.top, DiscoveryCoverBand.logoOverhang)
        }
    }
}

import SwiftUI
import SessionsDesignSystem

/// A business's home page while it first loads, the same in both buyer apps:
/// the cover edge to edge at the brand cover's height (the host's scroll view
/// runs it up under the bar, as the loaded cover does), then the schedule
/// slot's "Up next" heading over its day card — in the blocks' own gutter and
/// gap, in the brand's skeleton ink, so nothing moves when the page lands.
public struct HomePageSkeleton: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
            SkeletonView(cornerRadius: \.xs)
                .frame(height: HomePageSkeleton.coverHeight)
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                SkeletonText(characters: 8, font: SessionsTypography.sectionTitle)
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    SkeletonText(characters: 14, font: SessionsTypography.rowSubtitle)
                    ScheduleSkeleton.dayList(rows: 3)
                }
            }
            .padding(.horizontal, SessionsSpacing.lg)
        }
        .padding(.bottom, SessionsSpacing.xl)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.string("home.loading"))
    }

    /// The brand cover's height (`HeroBlockView` without media).
    static let coverHeight: CGFloat = 260
}

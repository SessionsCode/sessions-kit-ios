import SwiftUI
import SessionsDesignSystem

/// The reviews block: a heading + up to `maxCount` review cards, then the
/// host's "Write a review" / "Update your review" entry. With no reviews it
/// renders nothing (the host gates this via `reviewSummary.count`, matching
/// the web page's no-empty-space behavior) — unless the viewer may write the
/// first, when it shows the web's empty state with that button.
struct ReviewsBlockView: View {
    let config: ReviewsBlockConfig
    let context: HomeContext
    var entry: HomeReviewEntry?

    @Environment(\.brandTheme) private var brand

    private var reviews: [HomeReview] {
        let cap = config.maxCount ?? 6
        return Array(context.reviews.prefix(max(cap, 0)))
    }

    var body: some View {
        if !reviews.isEmpty || entry != nil {
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                HomeBlockHeading(title: config.title ?? context.strings.reviewsTitle)
                    .padding(.horizontal, SessionsSpacing.lg)
                VStack(spacing: SessionsSpacing.md) {
                    if reviews.isEmpty, let entry {
                        emptyState(entry)
                    } else {
                        ForEach(reviews) { review in
                            ReviewCard(review: review)
                        }
                        if let entry {
                            Button(entry.label) { entry.perform() }
                                .buttonStyle(.sessions(.secondary))
                                .transition(.opacity)
                        }
                    }
                }
                .padding(.horizontal, SessionsSpacing.lg)
            }
            .animation(.snappy, value: entry?.label)
        }
    }

    private func emptyState(_ entry: HomeReviewEntry) -> some View {
        SessionsCard {
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                Image(systemName: "star.fill")
                    .font(.title3)
                    .foregroundStyle(brand.accentTextColor)
                    .frame(width: 44, height: 44)
                    .background(
                        brand.accentColor.opacity(0.14),
                        in: RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous)
                    )
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    Text(entry.emptyHeading)
                        .font(SessionsTypography.rowTitleStrong)
                    Text(entry.emptyMessage)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                Button(entry.label) { entry.perform() }
                    .buttonStyle(.sessions(.secondary, fullWidth: false))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct ReviewCard: View {
    let review: HomeReview

    var body: some View {
        SessionsCard {
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                StarRating(rating: review.rating)
                if let body = review.body, !body.isEmpty {
                    Text(body)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(.primary)
                }
                Text(review.authorName)
                    .font(SessionsTypography.caption.weight(.semibold))
                    .foregroundStyle(Color.sessionsSubduedText)
            }
        }
    }
}

private struct StarRating: View {
    let rating: Int

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<5, id: \.self) { index in
                Image(systemName: index < rating ? "star.fill" : "star")
                    .font(.caption)
                    .foregroundStyle(.yellow)
            }
        }
        .accessibilityLabel(Text("\(rating) out of 5 stars"))
    }
}

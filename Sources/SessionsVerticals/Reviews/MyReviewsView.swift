import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// The buyer's own reviews, each with Update and Delete — the web's
/// `AccountReviewsPage`. Push it from the account area; it loads itself.
public struct MyReviewsView: View {
    /// Limit to reviews of this business (white-label); nil for every
    /// business (Go).
    private let businessHandle: String?

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @State private var model: MyReviewsModel?

    public init(businessHandle: String? = nil) {
        self.businessHandle = businessHandle
    }

    /// "Reviews" — the account-area row that opens this list.
    public static var rowTitle: String { L10n.string("reviews.mine.row", table: .reviews) }

    public var body: some View {
        Group {
            if let model {
                MyReviewsContent(model: model)
            } else {
                MyReviewsSkeleton()
            }
        }
        .background(brand.surfaceSecondaryBackground)
        .navigationTitle(L10n.string("reviews.mine.heading", table: .reviews))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task(id: host.isSignedIn) {
            let model = MyReviewsModel(host: host, businessHandle: businessHandle)
            self.model = model
            await model.load()
        }
    }
}

private struct MyReviewsContent: View {
    @Bindable var model: MyReviewsModel

    @Environment(\.brandTheme) private var brand
    @State private var confirmation: ConfirmationRequest?

    var body: some View {
        content
            .sheet(item: $model.sheet) { sheet in
                ReviewSheet(model: sheet) { outcome in model.finished(outcome) }
                    .brandedSheet(brand)
            }
            .sessionsConfirmation($confirmation)
            .toast($model.toast)
    }

    @ViewBuilder
    private var content: some View {
        switch model.status {
        case .idle, .loading:
            MyReviewsSkeleton()
        case .failed:
            SessionsErrorState { Task { await model.load() } }
        case .loaded(let reviews):
            ScrollView {
                if reviews.isEmpty {
                    MyReviewsEmptyState()
                        .padding()
                        .transition(.opacity)
                } else {
                    LazyVStack(spacing: SessionsSpacing.md) {
                        ForEach(reviews) { review in
                            MyReviewRow(
                                review: review,
                                onUpdate: { model.update(review) },
                                onDelete: { confirmation = model.deleteConfirmation(review) }
                            )
                            .transition(.asymmetric(
                                insertion: .opacity,
                                removal: .opacity.combined(with: .scale(scale: 0.96))
                            ))
                        }
                    }
                    .padding()
                }
            }
            .refreshable { await model.load() }
        }
    }
}

private struct MyReviewRow: View {
    let review: MyReview
    let onUpdate: () -> Void
    let onDelete: () -> Void

    @Environment(\.brandTheme) private var brand

    var body: some View {
        HStack(alignment: .top, spacing: SessionsSpacing.md) {
            ReviewTargetAvatar(target: review.target, size: 44)
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                Text(review.targetName)
                    .font(SessionsTypography.rowTitleStrong)
                    .foregroundStyle(brand.surfacePrimaryText)
                if review.staffName != nil {
                    Text(review.businessName)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                HStack(spacing: SessionsSpacing.sm) {
                    StarRatingDisplay(rating: review.rating)
                    Text(SessionsDateFormat.date(review.createdAt))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                if let body = review.body, !body.isEmpty {
                    Text(body)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(brand.surfacePrimaryText)
                        .lineLimit(4)
                        .padding(.top, SessionsSpacing.xs)
                }
                if review.status == "flagged" || review.status == "removed" {
                    Label(
                        L10n.string(forKey: review.status == "removed" ? "reviews.mine.statusRemoved" : "reviews.mine.statusFlagged", table: .reviews),
                        systemImage: "flag"
                    )
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
                }
                if let response = review.response, !response.isEmpty {
                    VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                        Text(L10n.string("reviews.mine.responseHeading", table: .reviews))
                            .font(SessionsTypography.caption.weight(.semibold))
                            .foregroundStyle(brand.surfacePrimaryText)
                        Text(response)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                    .padding(SessionsSpacing.sm)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        brand.accentColor.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous)
                    )
                    .padding(.top, SessionsSpacing.xs)
                }
            }
            Spacer(minLength: 0)
            Menu { menuItems } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.sessionsSubduedText)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text(L10n.string("reviews.mine.menuLabel", table: .reviews)))
        }
        .sessionsCardSurface(padding: SessionsSpacing.md)
        // A press and hold: the review whole (the row cuts it at four
        // lines), with the ⋯'s own items under it.
        .sessionsPeek { menuItems } preview: {
            MyReviewPeek(review: review)
        }
    }

    /// The ⋯'s items, and the press and hold's: Update, then Delete.
    @ViewBuilder
    private var menuItems: some View {
        Button(action: onUpdate) {
            Label(L10n.string("reviews.mine.update", table: .reviews), systemImage: "pencil")
        }
        Divider()
        Button(role: .destructive, action: onDelete) {
            Label(L10n.string("reviews.mine.delete", table: .reviews), systemImage: "trash")
        }
    }
}

/// A review of the viewer's, whole: who it's of, the stars and the day,
/// every word of it, and the business's answer.
private struct MyReviewPeek: View {
    let review: MyReview

    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            HStack(alignment: .center, spacing: SessionsSpacing.md) {
                ReviewTargetAvatar(target: review.target, size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(review.targetName)
                        .font(SessionsTypography.sectionTitle)
                        .foregroundStyle(brand.surfacePrimaryText)
                    if review.staffName != nil {
                        Text(review.businessName)
                            .font(SessionsTypography.rowSubtitle)
                            .foregroundStyle(brand.surfacePrimaryTextSubdued)
                    }
                }
            }
            HStack(spacing: SessionsSpacing.sm) {
                StarRatingDisplay(rating: review.rating)
                Text(SessionsDateFormat.date(review.createdAt))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(brand.surfacePrimaryTextSubdued)
            }
            if let body = review.body?.nilIfBlank {
                Text(body)
                    .font(SessionsTypography.body)
                    .foregroundStyle(brand.surfacePrimaryText)
                    .lineLimit(14)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let response = review.response?.nilIfBlank {
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    Text(L10n.string("reviews.mine.responseHeading", table: .reviews))
                        .font(SessionsTypography.caption.weight(.semibold))
                        .foregroundStyle(brand.surfacePrimaryText)
                    Text(response)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(brand.surfacePrimaryTextSubdued)
                        .lineLimit(8)
                }
                .padding(SessionsSpacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    brand.accentColor.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous)
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(SessionsPeekCaption.inset)
    }
}

/// Mirrors `MyReviewRow`'s box: avatar, name, stars + date, a body line.
private struct MyReviewsSkeleton: View {
    var body: some View {
        ScrollView {
            VStack(spacing: SessionsSpacing.md) {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(alignment: .top, spacing: SessionsSpacing.md) {
                        SkeletonView(cornerRadius: \.nested.sm)
                            .frame(width: 44, height: 44)
                        // The row's own fonts and spacing: the name, the
                        // stars and date, and a line of the review.
                        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                            SkeletonText(characters: 16, font: SessionsTypography.rowTitleStrong)
                            SkeletonText(characters: 20, font: SessionsTypography.caption)
                            SkeletonText(characters: 40, font: SessionsTypography.rowSubtitle)
                                .padding(.top, SessionsSpacing.xs)
                        }
                        Spacer(minLength: 0)
                    }
                    .sessionsCardSurface(padding: SessionsSpacing.md)
                }
            }
            .padding()
        }
        .scrollDisabled(true)
        .accessibilityHidden(true)
    }
}

/// "You haven't written any reviews", in a card with the star tile — the
/// web's `EmptyState` with `ReviewStarIcon`.
private struct MyReviewsEmptyState: View {
    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(spacing: SessionsSpacing.md) {
            Image(systemName: "star.fill")
                .font(.title2)
                .foregroundStyle(brand.accentTextColor)
                .frame(width: 56, height: 56)
                .background(
                    brand.accentColor.opacity(0.14),
                    in: RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous)
                )
            Text(L10n.string("reviews.mine.empty", table: .reviews))
                .font(SessionsTypography.rowTitleStrong)
                .foregroundStyle(brand.surfacePrimaryText)
                .multilineTextAlignment(.center)
            Text(L10n.string("reviews.mine.emptySubheading", table: .reviews))
                .font(SessionsTypography.rowSubtitle)
                .foregroundStyle(Color.sessionsSubduedText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, SessionsSpacing.xl)
        .sessionsCardSurface()
    }
}

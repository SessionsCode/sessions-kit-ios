import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// Write, update or delete a review — the web's `ReviewSheet`: who it's for,
/// the stars, an optional body and the language it's written in, then
/// Publish / Update. Updating offers Delete review, behind a confirmation.
public struct ReviewSheet: View {
    @Bindable var model: ReviewSheetModel
    let onFinish: (ReviewOutcome) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @State private var confirmation: ConfirmationRequest?
    @FocusState private var bodyFocused: Bool

    public init(model: ReviewSheetModel, onFinish: @escaping (ReviewOutcome) -> Void) {
        self.model = model
        self.onFinish = onFinish
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                    header
                    if model.showsTargetPicker { targetPicker }
                    field(L10n.string("reviews.sheet.ratingLabel", table: .reviews)) {
                        StarRatingPicker(rating: model.rating) { model.setRating($0) }
                    }
                    field(L10n.string("reviews.sheet.bodyLabel", table: .reviews)) {
                        TextField(
                            L10n.string("reviews.sheet.bodyPlaceholder", table: .reviews),
                            text: $model.body,
                            axis: .vertical
                        )
                        .lineLimit(4...10)
                        .focused($bodyFocused)
                        .font(SessionsTypography.rowSubtitle)
                        .sessionsCardSurface(padding: SessionsSpacing.md, cornerRadius: \.md)
                    }
                    if model.showsLanguagePicker {
                        languagePicker
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    if let error = model.error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(SessionsTypography.rowSubtitle)
                            .foregroundStyle(Color.sessionsCriticalText)
                            .transition(.opacity)
                    }
                    if model.isEditing {
                        Button(role: .destructive) {
                            confirmation = ConfirmationRequest(
                                title: L10n.string("reviews.delete.heading", table: .reviews),
                                message: L10n.string("reviews.delete.message", table: .reviews),
                                confirmLabel: L10n.string("reviews.delete.action", table: .reviews),
                                illustration: .delete,
                                successMessage: ReviewOutcome.deleted.toast,
                                failureMessage: L10n.string("reviews.delete.failed", table: .reviews)
                            ) {
                                guard let outcome = await model.delete() else {
                                    throw UserFacingError(model.error ?? L10n.string("reviews.error.requestFailed", table: .reviews))
                                }
                                onFinish(outcome)
                            }
                        } label: {
                            HStack(spacing: SessionsSpacing.sm) {
                                Label(L10n.string("reviews.delete.action", table: .reviews), systemImage: "trash")
                            }
                            .font(SessionsTypography.rowTitle)
                            .foregroundStyle(Color.sessionsCriticalText)
                        }
                        .buttonStyle(.plain)
                        .disabled(model.isBusy)
                    }
                }
                .padding()
                .animation(.snappy, value: model.showsLanguagePicker)
                .animation(.snappy, value: model.error)
            }
            .scrollDismissesKeyboard(.interactively)
            .brandedSheetSurface(brand)
            .navigationTitle(model.heading)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("reviews.sheet.cancel", table: .reviews)) { dismiss() }
                        .disabled(model.isBusy)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button {
                    bodyFocused = false
                    Task {
                        if let outcome = await model.submit() { onFinish(outcome) }
                    }
                } label: {
                    Text(model.submitLabel)
                }
                .buttonStyle(.sessions(.primary, isLoading: model.isSubmitting))
                .disabled(model.isBusy)
                .padding()
                .background(.bar)
            }
            .sessionsConfirmation($confirmation)
        }
        .interactiveDismissDisabled(model.isBusy)
    }

    private var header: some View {
        HStack(spacing: SessionsSpacing.md) {
            ReviewTargetAvatar(target: model.target, size: 48)
            Text(model.target.subheading)
                .font(SessionsTypography.rowTitleStrong)
                .foregroundStyle(brand.surfacePrimaryText)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
    }

    private var targetPicker: some View {
        field(L10n.string("reviews.sheet.targetLabel", table: .reviews)) {
            Menu {
                ForEach(model.targets) { target in
                    Button(target.name) { model.select(target.id) }
                }
            } label: {
                HStack(spacing: SessionsSpacing.sm) {
                    ReviewTargetAvatar(target: model.target, size: 28)
                    Text(model.target.name)
                        .font(SessionsTypography.rowTitle)
                        .foregroundStyle(brand.surfacePrimaryText)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                .sessionsCardSurface(padding: SessionsSpacing.md, cornerRadius: \.md)
            }
            .disabled(model.isBusy)
        }
    }

    private var languagePicker: some View {
        HStack {
            Text(L10n.string("reviews.sheet.languageLabel", table: .reviews))
                .font(SessionsTypography.rowSubtitle)
                .foregroundStyle(Color.sessionsSubduedText)
            Spacer()
            Picker(L10n.string("reviews.sheet.languageLabel", table: .reviews), selection: $model.language) {
                ForEach(ReviewSheetModel.languages, id: \.self) { code in
                    Text(L10n.reviewLanguage(code)).tag(code)
                }
            }
            .pickerStyle(.menu)
            .tint(brand.accentTextColor)
        }
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            Text(title)
                .font(SessionsTypography.rowTitleStrong)
                .foregroundStyle(brand.surfacePrimaryText)
            content()
        }
    }
}

/// Five tappable stars — the web's large `StarRating` with `onChange`.
/// VoiceOver reads it as one adjustable control.
struct StarRatingPicker: View {
    let rating: Int
    let onChange: (Int) -> Void

    var body: some View {
        HStack(spacing: SessionsSpacing.sm) {
            ForEach(1...5, id: \.self) { star in
                Button {
                    onChange(star)
                    Haptics.selection()
                } label: {
                    Image(systemName: star <= rating ? "star.fill" : "star")
                        .font(.system(size: 32))
                        .foregroundStyle(star <= rating ? Color.yellow : Color.sessionsSubduedText)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(L10n.string("reviews.sheet.ratingLabel", table: .reviews)))
        .accessibilityValue(Text(L10n.reviewRating(rating)))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onChange(min(rating + 1, 5))
            case .decrement: onChange(max(rating - 1, 1))
            @unknown default: break
            }
        }
    }
}

/// Read-only stars for a list row.
struct StarRatingDisplay: View {
    let rating: Int

    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { star in
                Image(systemName: star <= rating ? "star.fill" : "star")
                    .font(.caption)
                    .foregroundStyle(star <= rating ? Color.yellow : Color.sessionsSubduedText)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(L10n.reviewRating(rating)))
    }
}

/// A staff member's photo, or the business's icon in its rounded tile.
struct ReviewTargetAvatar: View {
    let target: ReviewTarget
    let size: CGFloat

    var body: some View {
        Avatar(
            name: target.name,
            url: target.imageURL,
            thumbHash: target.imageThumbhash,
            size: size,
            rounded: target.kind == .business,
            brandFill: target.kind == .business
        )
    }
}

private struct ReviewEntryPresenter: ViewModifier {
    let model: ReviewEntryModel?

    func body(content: Content) -> some View {
        if let model {
            content.modifier(ReviewEntrySheet(model: model))
        } else {
            content
        }
    }
}

private struct ReviewEntrySheet: ViewModifier {
    @Bindable var model: ReviewEntryModel

    @Environment(\.brandTheme) private var brand

    func body(content: Content) -> some View {
        content
            .sheet(item: $model.sheet) { sheet in
                ReviewSheet(model: sheet) { outcome in model.finished(outcome) }
                    .brandedSheet(brand)
            }
            .toast($model.toast)
    }
}

public extension View {
    /// Presents `model`'s review sheet and reports what it did. Attach it to
    /// the page that shows the business's reviews block, inside its brand
    /// theme; a nil model (not built yet) presents nothing.
    func reviewEntry(_ model: ReviewEntryModel?) -> some View {
        modifier(ReviewEntryPresenter(model: model))
    }
}

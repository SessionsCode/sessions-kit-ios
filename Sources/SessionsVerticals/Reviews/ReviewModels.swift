import Foundation
import Observation
import SwiftUI
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

extension L10n {
    /// "4 stars" — a rating read aloud.
    static func reviewRating(_ stars: Int) -> String {
        format("reviews.rating.value %lld", table: .reviews, stars)
    }

    /// A content language's name ("English", "French", "Spanish").
    static func reviewLanguage(_ code: String) -> String {
        switch code {
        case "fr": string("reviews.language.fr", table: .reviews)
        case "es": string("reviews.language.es", table: .reviews)
        default: string("reviews.language.en", table: .reviews)
        }
    }
}

/// Posted on the main actor after any review is published, updated or
/// deleted, so every surface that shows one (a home reviews block, the
/// "My reviews" list) can refetch — the native stand-in for the web's
/// `onSaved` refresh.
public enum ReviewChanges {
    public static let notification = Notification.Name("SessionsReviewsDidChange")

    @MainActor static func post() {
        NotificationCenter.default.post(name: notification, object: nil)
    }
}

/// The viewer's existing review of a target, which puts the sheet into
/// update mode.
public struct ExistingReview: Sendable, Hashable {
    public let id: ID
    public let rating: Int
    public let body: String?
    /// BCP 47 language the body is written in, when known.
    public let language: String?

    public init(id: ID, rating: Int, body: String?, language: String?) {
        self.id = id
        self.rating = rating
        self.body = body
        self.language = language
    }
}

/// One thing the viewer can review — a business or a staff member — the
/// web's `ReviewTarget`.
public struct ReviewTarget: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable {
        case business
        case staff
    }

    public let kind: Kind
    /// Global ID of the business or staff member.
    public let id: ID
    public let name: String
    /// The staff member's photo, or the business's icon.
    public let imageURL: URL?
    public let imageThumbhash: String?
    /// The business a staff member works at, for "Ana at Studio North".
    public let businessName: String?
    public let existingReview: ExistingReview?

    public init(
        kind: Kind,
        id: ID,
        name: String,
        imageURL: URL? = nil,
        imageThumbhash: String? = nil,
        businessName: String? = nil,
        existingReview: ExistingReview? = nil
    ) {
        self.kind = kind
        self.id = id
        self.name = name
        self.imageURL = imageURL
        self.imageThumbhash = imageThumbhash
        self.businessName = businessName
        self.existingReview = existingReview
    }

    /// "Ana Ruiz at Studio North" for a staff member; the name otherwise.
    var subheading: String {
        if kind == .staff, let businessName, !businessName.isEmpty {
            return String(format: L10n.string("reviews.sheet.staffSubheading %@ %@", table: .reviews), name, businessName)
        }
        return name
    }
}

/// What a finished sheet did, so its owner can say so.
public enum ReviewOutcome: Sendable, Hashable {
    case published
    case updated
    case deleted

    var toast: String {
        switch self {
        case .published: L10n.string("reviews.sheet.publishedToast", table: .reviews)
        case .updated: L10n.string("reviews.sheet.updatedToast", table: .reviews)
        case .deleted: L10n.string("reviews.delete.toast", table: .reviews)
        }
    }
}

/// The write/update-a-review sheet's state — a port of the web's
/// `ReviewSheetModel`: the target picker (when more than one target is
/// offered), the stars and text, the language, and the add / update / delete
/// mutations.
@MainActor
@Observable
public final class ReviewSheetModel: Identifiable {
    public let id = UUID()
    let targets: [ReviewTarget]
    let sessionId: ID?

    private(set) var selectedId: ID
    private(set) var rating: Int = 0
    var body: String = ""
    var language: String = "en"
    private(set) var isSubmitting = false
    private(set) var isDeleting = false
    var error: String?

    private let host: VerticalsHost
    private let ratingError = L10n.string("reviews.sheet.ratingRequired", table: .reviews)

    /// The content languages a review can be written in, as the web offers.
    static let languages = ["en", "fr", "es"]

    public init(host: VerticalsHost, targets: [ReviewTarget], sessionId: ID? = nil) {
        precondition(!targets.isEmpty, "A review sheet needs a target")
        self.host = host
        self.targets = targets
        self.sessionId = sessionId
        self.selectedId = targets[0].id
        apply(targets[0])
    }

    public convenience init(host: VerticalsHost, target: ReviewTarget) {
        self.init(host: host, targets: [target])
    }

    var target: ReviewTarget {
        targets.first { $0.id == selectedId } ?? targets[0]
    }

    var isEditing: Bool { target.existingReview != nil }
    var showsTargetPicker: Bool { targets.count > 1 }
    /// The language of a rating-only review is meaningless — offer the
    /// picker once the author has written something.
    var showsLanguagePicker: Bool { !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var isBusy: Bool { isSubmitting || isDeleting }

    var heading: String {
        L10n.string(forKey: isEditing ? "reviews.sheet.editHeading" : "reviews.sheet.heading", table: .reviews)
    }

    var submitLabel: String {
        L10n.string(forKey: isEditing ? "reviews.sheet.update" : "reviews.sheet.publish", table: .reviews)
    }

    func setRating(_ stars: Int) {
        rating = stars
        if error == ratingError { error = nil }
    }

    func select(_ id: ID) {
        guard let target = targets.first(where: { $0.id == id }) else { return }
        selectedId = id
        apply(target)
    }

    private func apply(_ target: ReviewTarget) {
        rating = target.existingReview?.rating ?? 0
        body = target.existingReview?.body ?? ""
        // The language the review was stored with, else the one the viewer
        // reads the app in — the best guess at what they'll write in.
        language = Self.normalize(target.existingReview?.language ?? Locale.current.identifier)
        error = nil
    }

    static func normalize(_ locale: String) -> String {
        let code = locale.replacingOccurrences(of: "_", with: "-")
            .split(separator: "-").first.map { $0.lowercased() } ?? "en"
        return languages.contains(code) ? code : "en"
    }

    /// Publishes or updates the review; nil while it can't be sent or the
    /// server refused it (the reason is in `error`).
    func submit() async -> ReviewOutcome? {
        guard !isBusy else { return nil }
        guard rating >= 1 else {
            error = ratingError
            return nil
        }
        isSubmitting = true
        error = nil
        defer { isSubmitting = false }

        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let text: String? = trimmed.isEmpty ? nil : trimmed
        let language: String? = text == nil ? nil : self.language
        let target = self.target

        do {
            if let existing = target.existingReview {
                let result = try await host.client.run(UpdateReviewMutation(variables: .init(
                    review: EntityRef(id: existing.id),
                    rating: rating,
                    body: text,
                    language: language
                )))
                if let failure = result.updateReview.errors.first {
                    error = failure.message
                    return nil
                }
                ReviewChanges.post()
                return .updated
            } else {
                let result = try await host.client.run(AddReviewMutation(variables: .init(
                    target: .init(
                        business: target.kind == .business ? EntityRef(id: target.id) : nil,
                        staff: target.kind == .staff ? EntityRef(id: target.id) : nil
                    ),
                    session: sessionId.map { EntityRef(id: $0) },
                    rating: rating,
                    body: text,
                    language: language
                )))
                if let failure = result.addReview.errors.first {
                    error = failure.message
                    return nil
                }
                guard result.addReview.review != nil else {
                    error = L10n.string("reviews.error.requestFailed", table: .reviews)
                    return nil
                }
                ReviewChanges.post()
                return .published
            }
        } catch {
            self.error = L10n.string("reviews.error.requestFailed", table: .reviews)
            return nil
        }
    }

    /// Deletes the viewer's existing review of the selected target.
    func delete() async -> ReviewOutcome? {
        guard !isBusy, let existing = target.existingReview else { return nil }
        isDeleting = true
        error = nil
        defer { isDeleting = false }
        if let message = await ReviewDeletion.run(host: host, reviewId: existing.id) {
            error = message
            return nil
        }
        return .deleted
    }
}

/// The delete mutation, shared by the sheet and the "My reviews" list.
enum ReviewDeletion {
    /// Deletes a review; returns the server's (or a generic) message on
    /// failure, nil on success.
    @MainActor
    static func run(host: VerticalsHost, reviewId: ID) async -> String? {
        do {
            let result = try await host.client.run(DeleteReviewMutation(variables: .init(review: EntityRef(id: reviewId))))
            if let failure = result.deleteReview.errors.first { return failure.message }
            ReviewChanges.post()
            return nil
        } catch {
            return L10n.string("reviews.error.requestFailed", table: .reviews)
        }
    }
}

/// The viewer's way into the review sheet for one business: whether they can
/// write one, or already have one to update — the web's
/// `BusinessPublicReviewsViewer` half of the reviews block. A host builds one
/// per business page, shows `actionLabel` in its reviews block, calls `open()`
/// on tap, and attaches `.reviewEntry(_:)` to present the sheet and report
/// the outcome.
@MainActor
@Observable
public final class ReviewEntryModel {
    public enum Entry: Sendable, Hashable {
        case write
        case update(ExistingReview)
    }

    /// Nil while loading, or for a signed-in viewer who can neither write nor
    /// update a review here. A signed-out viewer is offered `.write` — tapping
    /// it asks them to sign in first.
    public private(set) var entry: Entry?
    /// The sheet being presented.
    public var sheet: ReviewSheetModel?
    /// What the last action did, reported by the view through `.toast(_:)`.
    var toast: Toast?

    private let host: VerticalsHost
    private let handle: String
    private var business: BusinessReviewsViewerQuery.Data.Business?
    private var signedInWhenLoaded = false

    public init(host: VerticalsHost, handle: String) {
        self.host = host
        self.handle = handle
        // The button as it read last time, so the block doesn't grow one a
        // moment after it draws. Only the label: `open` still loads first.
        if host.isSignedIn, let cached = host.client.cached(BusinessReviewsViewerQuery(variables: .init(handle: handle))) {
            entry = Self.entry(for: cached.business)
        }
    }

    /// "Write a review" / "Update your review", or nil when there's no entry.
    public var actionLabel: String? {
        switch entry {
        case .write: L10n.string("reviews.block.write", table: .reviews)
        case .update: L10n.string("reviews.block.update", table: .reviews)
        case nil: nil
        }
    }

    /// The reviews block's empty-state copy, shown when the business has no
    /// reviews yet but the viewer may write the first.
    public var emptyHeading: String { L10n.string("reviews.block.empty", table: .reviews) }
    public var emptyMessage: String { L10n.string("reviews.block.emptySubheading", table: .reviews) }

    public func load() async {
        signedInWhenLoaded = host.isSignedIn
        guard host.isSignedIn else {
            business = nil
            entry = .write
            return
        }
        do {
            let result = try await host.client.run(BusinessReviewsViewerQuery(variables: .init(handle: handle)))
            business = result.business
            entry = Self.entry(for: result.business)
        } catch {
            // Keep whatever the block showed; a failed read only hides a
            // first load's entry.
            if business == nil { entry = nil }
        }
    }

    private static func entry(for business: BusinessReviewsViewerQuery.Data.Business?) -> Entry? {
        guard let business else { return nil }
        if let review = business.viewerReview {
            return .update(ExistingReview(id: review.id, rating: review.rating, body: review.body, language: review.language))
        }
        return business.viewerCanReview ? .write : nil
    }

    /// Opens the sheet — after the sign-in sheet for a signed-out viewer,
    /// then re-reading whether they may review, since that depends on who
    /// they turn out to be.
    public func open() {
        if host.isSignedIn, signedInWhenLoaded, business != nil {
            present()
            return
        }
        host.whenSignedIn(for: SignInPurpose(
            heading: L10n.string("reviews.signIn.heading", table: .reviews),
            reason: L10n.string("reviews.signIn.reason", table: .reviews)
        )) { [weak self] in
            guard let self else { return }
            Task {
                await self.load()
                if self.entry == nil {
                    self.toast = .critical(L10n.string("reviews.notEligible", table: .reviews))
                } else {
                    self.present()
                }
            }
        }
    }

    private func present() {
        guard let business, let entry else { return }
        var existing: ExistingReview?
        if case .update(let review) = entry { existing = review }
        sheet = ReviewSheetModel(host: host, target: ReviewTarget(
            kind: .business,
            id: business.id,
            name: business.name,
            imageURL: business.brand?.icon?.url.flatMap(URL.init(string:)),
            imageThumbhash: business.brand?.icon?.thumbhash,
            existingReview: existing
        ))
    }

    func finished(_ outcome: ReviewOutcome) {
        sheet = nil
        // A delete was already reported by its confirmation.
        if outcome != .deleted { toast = .success(outcome.toast) }
        Task { await load() }
    }
}

/// One row of the buyer's own reviews.
struct MyReview: Sendable, Hashable, Identifiable {
    let id: ID
    let rating: Int
    let body: String?
    let language: String?
    let status: String
    let createdAt: Date
    let businessId: ID
    let businessHandle: String?
    let businessName: String
    let businessIconURL: URL?
    let businessIconThumbhash: String?
    let staffId: ID?
    let staffName: String?
    let staffPhotoURL: URL?
    let staffPhotoThumbhash: String?
    let response: String?

    var targetName: String { staffName ?? businessName }

    var target: ReviewTarget {
        ReviewTarget(
            kind: staffId != nil ? .staff : .business,
            id: staffId ?? businessId,
            name: targetName,
            imageURL: staffId != nil ? staffPhotoURL : businessIconURL,
            imageThumbhash: staffId != nil ? staffPhotoThumbhash : businessIconThumbhash,
            businessName: businessName,
            existingReview: ExistingReview(id: id, rating: rating, body: body, language: language)
        )
    }
}

/// The buyer's reviews, with Update and Delete — the web's
/// `AccountReviewsModel`.
@MainActor
@Observable
final class MyReviewsModel {
    private(set) var status: LoadStatus<[MyReview]> = .idle
    var sheet: ReviewSheetModel?
    /// What the last action did, reported by the view through `.toast(_:)`.
    var toast: Toast?

    private let host: VerticalsHost
    private let businessHandle: String?

    init(host: VerticalsHost, businessHandle: String?) {
        self.host = host
        self.businessHandle = businessHandle
        // Opens on the reviews as they were last time; `load` refreshes them.
        if let cached = host.client.cached(MyReviewsQuery()) {
            status = .loaded(Self.rows(from: cached, businessHandle: businessHandle))
        }
    }

    /// Loads, keeping the list on screen during a refetch after a change.
    func load() async {
        if case .loaded = status {} else { status = .loading }
        do {
            let result = try await host.client.run(MyReviewsQuery())
            let rows = Self.rows(from: result, businessHandle: businessHandle)
            status = .loaded(rows)
        } catch {
            // A failed refetch after a change keeps the list on screen.
            if case .loaded = status { return }
            status = error.isCancellation ? .idle : .failed(error.sessionsFriendlyMessage)
        }
    }

    private static func rows(from data: MyReviewsQuery.Data, businessHandle: String?) -> [MyReview] {
        (data.me?.user?.reviews ?? []).compactMap { review -> MyReview? in
            if let businessHandle, review.business.handle != businessHandle { return nil }
            return MyReview(
                id: review.id,
                rating: review.rating,
                body: review.body,
                language: review.language,
                status: review.status,
                createdAt: review.createdAt.date,
                businessId: review.business.id,
                businessHandle: review.business.handle,
                businessName: review.business.name,
                businessIconURL: review.business.brand?.icon?.url.flatMap(URL.init(string:)),
                businessIconThumbhash: review.business.brand?.icon?.thumbhash,
                staffId: review.staff?.id,
                staffName: review.staff?.name.full,
                staffPhotoURL: review.staff?.profileImage?.url.flatMap(URL.init(string:)),
                staffPhotoThumbhash: review.staff?.profileImage?.thumbhash,
                response: review.response?.body
            )
        }
    }

    func update(_ review: MyReview) {
        sheet = ReviewSheetModel(host: host, target: review.target)
    }

    func finished(_ outcome: ReviewOutcome) {
        sheet = nil
        // A delete was already reported by its confirmation.
        if outcome != .deleted { toast = .success(outcome.toast) }
        Task { await load() }
    }

    /// Removes the row (animated by the caller), deletes it, and puts it back
    /// if the server refuses.
    /// The shared confirmation for deleting `review`: on confirm the row
    /// animates out, and the toast reports the outcome.
    func deleteConfirmation(_ review: MyReview) -> ConfirmationRequest {
        ConfirmationRequest(
            title: L10n.string("reviews.delete.heading", table: .reviews),
            message: L10n.string("reviews.delete.message", table: .reviews),
            confirmLabel: L10n.string("reviews.delete.action", table: .reviews),
            illustration: .delete,
            successMessage: ReviewOutcome.deleted.toast,
            failureMessage: L10n.string("reviews.delete.failed", table: .reviews)
        ) { [weak self] in
            try await self?.delete(review)
        }
    }

    /// Deletes `review`, taking its row out straight away and putting it back
    /// (and throwing the server's message) if the server refuses.
    func delete(_ review: MyReview) async throws {
        guard case .loaded(let rows) = status, let index = rows.firstIndex(of: review) else { return }
        var remaining = rows
        remaining.remove(at: index)
        withAnimation(.snappy) { status = .loaded(remaining) }
        if let message = await ReviewDeletion.run(host: host, reviewId: review.id) {
            if case .loaded(var current) = status, !current.contains(review) {
                current.insert(review, at: min(index, current.count))
                withAnimation(.snappy) { status = .loaded(current) }
            }
            throw UserFacingError(message)
        }
    }
}

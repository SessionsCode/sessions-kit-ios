import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
import SessionsDesignSystem
import SessionsModels

/// A member's Keep your membership step at a studio moving to Sessions, as a
/// studio's link (`/@<handle>/keep-your-membership`) opens it: the
/// memberships that move and when Sessions first charges each, then the card
/// that pays — keep it, or put a different one on file in Stripe's sheet.
/// The web's `KeepYourMembershipPage`, in the same order and words. Shown to
/// a signed-in person; the app asks them to sign in before opening it.
public struct KeepYourMembershipView: View {
    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @Environment(\.toastCenter) private var toasts
    @State private var model: KeepYourMembershipModel
    /// VoiceOver lands on the done heading once Keep or Save takes the
    /// buttons away, rather than losing its place.
    @AccessibilityFocusState private var doneFocused: Bool
    /// "Go to the studio's page", when nothing on the account moves.
    private let onOpenBusiness: (_ handle: String, _ name: String) -> Void

    public init(handle: String, onOpenBusiness: @escaping (_ handle: String, _ name: String) -> Void) {
        _model = State(initialValue: KeepYourMembershipModel(handle: handle))
        self.onOpenBusiness = onOpenBusiness
    }

    public var body: some View {
        LoadingView(model.status, retry: reload) { loaded in
            if let move = loaded.move {
                content(loaded, move: move)
            } else {
                notFound(loaded)
            }
        } empty: {
            EmptyView()
        } skeleton: {
            skeleton
        }
        .background(brand.surfaceSecondaryBackground)
        .navigationTitle(L10n.string("keep.title", table: .migration))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            if model.status.needsLoad { await model.load(host: host) }
        }
    }

    private func reload() {
        Task { await model.load(host: host) }
    }

    // MARK: - Loaded

    private func content(_ loaded: KeepYourMembershipModel.Loaded, move: KeepYourMembershipData) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                Text(KeepYourMembershipCopy.subheading(move, fallbackName: loaded.businessName))
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)

                VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                    SectionHeader(L10n.string("keep.memberships.heading", table: .migration))
                    SessionsCard(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(move.memberships.enumerated()), id: \.element.id) { index, membership in
                                if index > 0 { Divider().padding(.leading, SessionsSpacing.lg) }
                                membershipRow(membership, timeZone: loaded.timeZone, currencyCode: loaded.currencyCode)
                            }
                        }
                    }
                }

                cardSection(move, timeZone: loaded.timeZone)
            }
            .padding()
            .sessionsAnimation(value: model.step)
            .sessionsAnimation(value: model.error)
        }
        .onChange(of: model.isDone) { _, done in
            guard done else { return }
            Task { @MainActor in
                // After the swap settles, so the heading is there to focus.
                try? await Task.sleep(for: .milliseconds(350))
                doneFocused = true
            }
        }
        .onChange(of: model.error) { _, error in
            #if canImport(UIKit)
            if let error { UIAccessibility.post(notification: .announcement, argument: error) }
            #endif
        }
    }

    private func membershipRow(_ membership: KeepYourMembershipData.Membership, timeZone: TimeZone?, currencyCode: String?) -> some View {
        HStack(spacing: SessionsSpacing.md) {
            SessionsIconTile(systemImage: KeepYourMembershipCopy.membershipSymbol, size: SessionsIconTile.rowSize)
            VStack(alignment: .leading, spacing: 2) {
                Text(membership.name)
                    .font(SessionsTypography.rowTitle)
                Text(KeepYourMembershipCopy.detail(membership, timeZone: timeZone, currencyCode: currencyCode))
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
            Spacer(minLength: 0)
        }
        .padding(SessionsSpacing.lg)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func cardSection(_ move: KeepYourMembershipData, timeZone: TimeZone?) -> some View {
        let businessName = move.businessName
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            SectionHeader(
                KeepYourMembershipCopy.cardHeading(model.lead),
                subtitle: KeepYourMembershipCopy.cardDescription(model.lead, businessName: businessName)
            )
            SessionsCard {
                if model.isDone {
                    done(move, timeZone: timeZone)
                        .transition(.sessionsCollapse)
                } else {
                    review(move)
                        .transition(.sessionsCollapse)
                }
            }
        }
    }

    private func review(_ move: KeepYourMembershipData) -> some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
            if let card = move.card {
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    HStack(spacing: SessionsSpacing.sm) {
                        PaymentCardLabel(brand: card.brand, last4: card.last4)
                            .font(SessionsTypography.rowTitle)
                        if card.refused {
                            StatusBadge(L10n.string("keep.card.refused", table: .migration), tone: .critical)
                        } else if card.verified {
                            StatusBadge(L10n.string("keep.card.verified", table: .migration), tone: .positive)
                        }
                    }
                    if let expiry = KeepYourMembershipCopy.expiry(card) {
                        Text(expiry)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                }
            }

            VStack(spacing: SessionsSpacing.sm) {
                if model.lead == .keep {
                    Button {
                        model.keepCard()
                        Haptics.notify(.success)
                    } label: {
                        Label(L10n.string("keep.action.keep", table: .migration), systemImage: "checkmark")
                    }
                    .buttonStyle(.sessions(.primary))
                    .disabled(model.isUpdating)

                    Button {
                        updateCard()
                    } label: {
                        Label(L10n.string("keep.action.different", table: .migration), systemImage: "creditcard")
                    }
                    .buttonStyle(.sessions(.secondary, isLoading: model.isUpdating))
                    .disabled(model.isUpdating)
                } else {
                    Button {
                        updateCard()
                    } label: {
                        Label(
                            L10n.string(model.lead == .add ? "keep.action.add" : "keep.action.update", table: .migration),
                            systemImage: "creditcard"
                        )
                    }
                    .buttonStyle(.sessions(.primary, isLoading: model.isUpdating))
                    .disabled(model.isUpdating)
                }
            }

            if let error = model.error {
                SessionsInlineError(error)
                    .transition(.sessionsCollapse)
            }
        }
    }

    private func done(_ move: KeepYourMembershipData, timeZone: TimeZone?) -> some View {
        HStack(alignment: .top, spacing: SessionsSpacing.md) {
            SessionsIconTile(systemImage: "checkmark", size: SessionsIconTile.rowSize)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.string(model.step == .saved ? "keep.done.saved" : "keep.done.kept", table: .migration))
                    .font(SessionsTypography.rowTitle)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($doneFocused)
                Text(KeepYourMembershipCopy.doneBody(move, timeZone: timeZone))
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    private func updateCard() {
        Task {
            if await model.useDifferentCard(host: host) {
                toasts.show(L10n.string("keep.savedToast", table: .migration))
            }
        }
    }

    // MARK: - Not found, loading

    private func notFound(_ loaded: KeepYourMembershipModel.Loaded) -> some View {
        SessionsEmptyState(
            L10n.string("keep.notFound.heading", table: .migration),
            message: String(format: L10n.string("keep.notFound.body %@", table: .migration), loaded.businessName),
            systemImage: KeepYourMembershipCopy.membershipSymbol
        ) {
            Button(L10n.string("keep.notFound.action", table: .migration)) {
                onOpenBusiness(model.handle, loaded.businessName)
            }
            .buttonStyle(.sessions(.secondary))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var skeleton: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                SkeletonText(characters: 28, font: SessionsTypography.rowSubtitle)
                VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                    SkeletonText(characters: 16, font: SessionsTypography.sectionTitle)
                    SkeletonRow(thumbnail: SessionsIconTile.rowSize)
                }
                VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                    SkeletonText(characters: 14, font: SessionsTypography.sectionTitle)
                    SkeletonRow(thumbnail: nil)
                }
            }
            .padding()
        }
        .scrollDisabled(true)
    }
}

/// The step's words, from the web's `pages.businessPublic.keepYourMembership`.
enum KeepYourMembershipCopy {
    static func platformName(_ platform: String) -> String? {
        switch platform {
        case "mindbody": L10n.string("keep.platform.mindbody", table: .migration)
        case "marianatek": L10n.string("keep.platform.marianatek", table: .migration)
        default: nil
        }
    }

    static func subheading(_ move: KeepYourMembershipData, fallbackName: String) -> String {
        if let platform = platformName(move.sourcePlatform) {
            return String(format: L10n.string("keep.subheading %@", table: .migration), platform)
        }
        let name = move.businessName.isEmpty ? fallbackName : move.businessName
        return String(format: L10n.string("keep.subheadingFallback %@", table: .migration), name)
    }

    /// "December 30, 2026", as the web's long date, in the studio's zone
    /// (as Android reads it), so the day never depends on the phone's.
    static func day(_ date: DateTime, in timeZone: TimeZone?) -> String {
        var style = Date.FormatStyle(date: .long, time: .omitted)
        if let timeZone { style.timeZone = timeZone }
        return date.date.formatted(style)
    }

    /// The app's membership symbol (`ProductCard`'s), not a sync arrow that
    /// reads as Try again beside the empty state's button.
    static let membershipSymbol = "person.crop.rectangle.stack"

    /// A row's line under its name. `currencyCode` is the studio's, for a
    /// row the server sent without one (never a hard-coded CAD).
    static func detail(_ membership: KeepYourMembershipData.Membership, timeZone: TimeZone?, currencyCode: String?) -> String {
        if membership.onSessions { return L10n.string("keep.membership.onSessions", table: .migration) }
        guard let first = membership.firstChargeAt else {
            return L10n.string("keep.membership.firstChargeUnknown", table: .migration)
        }
        guard let amount = membership.amount else {
            return String(format: L10n.string("keep.membership.firstChargeDate %@", table: .migration), day(first, in: timeZone))
        }
        return String(
            format: L10n.string("keep.membership.firstCharge %@ %@", table: .migration),
            day(first, in: timeZone),
            Money.format(amount, currencyCode: membership.currency ?? currencyCode ?? "CAD")
        )
    }

    static func cardHeading(_ lead: KeepYourMembershipModel.Lead) -> String {
        switch lead {
        case .add: L10n.string("keep.card.add.heading", table: .migration)
        case .update: L10n.string("keep.card.update.heading", table: .migration)
        case .keep: L10n.string("keep.card.keep.heading", table: .migration)
        }
    }

    static func cardDescription(_ lead: KeepYourMembershipModel.Lead, businessName: String) -> String {
        switch lead {
        case .add: L10n.string("keep.card.add.description", table: .migration)
        case .update: L10n.string("keep.card.update.description", table: .migration)
        case .keep: String(format: L10n.string("keep.card.keep.description %@", table: .migration), businessName)
        }
    }

    /// "Expires 04/28", or nil without both halves.
    static func expiry(_ card: KeepYourMembershipData.Card) -> String? {
        guard let month = card.expMonth, let year = card.expYear else { return nil }
        return String(
            format: L10n.string("keep.card.expiry %@ %@", table: .migration),
            String(format: "%02d", month),
            String(format: "%02d", year % 100)
        )
    }

    /// When the studio first charges the card: the earliest first charge of
    /// a membership still billing on the old platform.
    static func doneBody(_ move: KeepYourMembershipData, timeZone: TimeZone?) -> String {
        let first = move.memberships
            .filter { !$0.onSessions }
            .compactMap(\.firstChargeAt)
            .min { $0.date < $1.date }
        guard let first else {
            return String(format: L10n.string("keep.done.bodyNoDate %@", table: .migration), move.businessName)
        }
        return String(format: L10n.string("keep.done.body %@ %@", table: .migration), move.businessName, day(first, in: timeZone))
    }
}

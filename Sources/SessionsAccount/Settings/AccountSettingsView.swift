// The buyer apps' shared screens are iPhone-only (UIKit, Stripe, passkeys);
// the package still builds on macOS for its tests, so they compile away there.
#if canImport(UIKit)
import SwiftUI
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels
import StripePaymentSheet
import StripePayments
import SessionsVerticals

#if canImport(UIKit)
import UIKit
#endif

@MainActor
@Observable
final class AccountSettingsModel {
    struct Profile: Sendable, Hashable {
        let name: String?
        let email: String?
    }
    struct Card: Identifiable, Sendable, Hashable {
        let id: ID
        let brand: String?
        let last4: String?
        let expiryMonth: Int?
        let expiryYear: Int?
        let isDefault: Bool

        var display: String {
            let brandText = (brand ?? "Card").capitalized
            let tail = last4.map { "•••• \($0)" } ?? ""
            return "\(brandText) \(tail)".trimmingCharacters(in: .whitespaces)
        }
        var expiry: String? {
            guard let m = expiryMonth, let y = expiryYear else { return nil }
            return String(format: "%02d/%02d", m, y % 100)
        }
    }

    var status: LoadStatus<Profile> = .idle
    /// What is on screen is kept from last time, not yet refreshed.
    private(set) var needsRefresh = false
    private(set) var cards: [Card] = []
    private(set) var working = false
    var error: String?
    private(set) var deleted = false

    private let client: GraphQLClient
    private let publishableKey: String?
    private let merchantName: String

    init(client: GraphQLClient, publishableKey: String?, merchantName: String) {
        self.client = client
        self.publishableKey = publishableKey
        self.merchantName = merchantName
        // Opens on the settings as they were last time; `load` refreshes them.
        if let me = client.cached(AccountSettingsQuery())?.me {
            apply(me)
            needsRefresh = true
        }
    }

    func load() async {
        if case .loaded = status {} else { status = .loading }
        do {
            let result = try await client.run(AccountSettingsQuery())
            guard let me = result.me else {
                status = .failed(L10n.string("account.signedOut.title"))
                return
            }
            needsRefresh = false
            apply(me)
        } catch {
            // A failed refresh keeps the settings already on screen.
            if case .loaded = status { return }
            status = error.isCancellation ? .idle : .failed(error.sessionsFriendlyMessage)
        }
    }

    private func apply(_ me: AccountSettingsQuery.Data.Me) {
        let fresh = me.paymentMethods.map {
            Card(id: $0.id, brand: $0.brand, last4: $0.last4,
                 expiryMonth: $0.expiryMonth, expiryYear: $0.expiryYear, isDefault: $0.isDefault)
        }
        if fresh != cards { cards = fresh }
        let profile = Profile(name: me.user.name.full, email: me.user.email)
        if case .loaded(let current) = status, current == profile { return }
        status = .loaded(profile)
    }

    func addCard() async {
        guard let publishableKey, !publishableKey.isEmpty else {
            error = L10n.string("checkout.error.noKey"); return
        }
        working = true; error = nil
        defer { working = false }
        do {
            let result = try await client.run(CreatePaymentMethodSetupIntentMutation())
            if let message = result.createPaymentMethodSetupIntent.errors.combinedMessage {
                error = message; return
            }
            guard let clientSecret = result.createPaymentMethodSetupIntent.setupIntent?.clientSecret else {
                error = L10n.string("checkout.error.generic"); return
            }
            let completed = await presentSetupSheet(clientSecret: clientSecret, publishableKey: publishableKey)
            guard completed else { return }
            // Resolve the attached PaymentMethod id from the SetupIntent and sync it.
            if let paymentMethodId = await resolvePaymentMethodId(clientSecret: clientSecret) {
                _ = try? await client.run(
                    RecordPaymentMethodAttachedMutation(variables: .init(paymentMethod: paymentMethodId))
                )
            }
            await load()
        } catch {
            self.error = error.sessionsFriendlyMessage
        }
    }

    func setDefault(_ card: Card) async {
        working = true; error = nil
        defer { working = false }
        do {
            let result = try await client.run(SetDefaultPaymentMethodMutation(variables: .init(paymentMethod: card.id.rawValue)))
            error = result.setDefaultPaymentMethod.errors.combinedMessage
        } catch {
            self.error = error.sessionsFriendlyMessage
        }
        await load()
    }

    /// Cards collapsing out after a confirmed Remove. The row leaves the
    /// list at once; the refetch waits for the collapse to finish.
    private(set) var removingIds: Set<ID> = []

    var visibleCards: [Card] { cards.filter { !removingIds.contains($0.id) } }

    /// Runs behind the confirmation sheet, which reports the outcome.
    func remove(_ card: Card) async throws {
        error = nil
        let result = try await client.run(RemovePaymentMethodMutation(variables: .init(paymentMethod: card.id.rawValue)))
        if let message = result.removePaymentMethod.errors.combinedMessage {
            throw UserFacingError(message)
        }
        removingIds.insert(card.id)
        try? await Task.sleep(for: SessionsMotion.leaveDuration)
        await load()
        removingIds.remove(card.id)
    }

    /// Runs behind the confirmation sheet; throws so a failure is reported
    /// and the person stays signed in.
    func deleteAccount() async throws {
        error = nil
        let result = try await client.run(DeleteAccountMutation())
        if let message = result.deleteAccount.errors.combinedMessage { throw UserFacingError(message) }
        guard result.deleteAccount.ok else { throw UserFacingError(L10n.string("settings.deleteAccount.failure")) }
        deleted = true
    }

    // MARK: - Stripe setup

    private func presentSetupSheet(clientSecret: String, publishableKey: String) async -> Bool {
        #if canImport(UIKit)
        STPAPIClient.shared.publishableKey = publishableKey
        var config = PaymentSheet.Configuration()
        config.merchantDisplayName = merchantName
        let sheet = PaymentSheet(setupIntentClientSecret: clientSecret, configuration: config)
        guard let presenter = Self.topViewController() else { return false }
        return await withCheckedContinuation { continuation in
            sheet.present(from: presenter) { result in
                if case .completed = result { continuation.resume(returning: true) }
                else { continuation.resume(returning: false) }
            }
        }
        #else
        return false
        #endif
    }

    private func resolvePaymentMethodId(clientSecret: String) async -> String? {
        await withCheckedContinuation { continuation in
            STPAPIClient.shared.retrieveSetupIntent(withClientSecret: clientSecret) { setupIntent, _ in
                continuation.resume(returning: setupIntent?.paymentMethodID)
            }
        }
    }

    #if canImport(UIKit)
    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.keyWindow?.rootViewController ?? scene?.windows.first?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
    #endif
}

/// Account settings — profile and the shared sections, saved cards, and the
/// way out. Both buyer apps draw it; each passes where its Stripe key comes
/// from (the business's chrome in white label, the platform in Go), the
/// surface behind it, and whether it offers Sign out here.
public struct AccountSettingsView: View {
    private let client: GraphQLClient
    private let publishableKey: String?
    private let merchantName: String
    private let background: Color?
    private let onSignOut: (@MainActor () async -> Void)?
    private let onAccountDeleted: @MainActor () async -> Void
    private let startsPasskey: Bool

    @Environment(\.brandTheme) private var brand
    @State private var model: AccountSettingsModel?
    @State private var confirmation: ConfirmationRequest?

    /// - Parameters:
    ///   - background: the surface behind the screen; nil for the brand's
    ///     secondary surface.
    ///   - onSignOut: shows a Sign out button above Delete account when set.
    ///   - onAccountDeleted: runs once the delete went through — sign out.
    public init(
        client: GraphQLClient,
        publishableKey: String?,
        merchantName: String,
        background: Color? = nil,
        onSignOut: (@MainActor () async -> Void)? = nil,
        startsPasskey: Bool = false,
        onAccountDeleted: @escaping @MainActor () async -> Void
    ) {
        self.startsPasskey = startsPasskey
        self.client = client
        self.publishableKey = publishableKey
        self.merchantName = merchantName
        self.background = background
        self.onSignOut = onSignOut
        self.onAccountDeleted = onAccountDeleted
    }

    public var body: some View {
        ScrollView {
            if let model, case .loaded = model.status {
                content(model)
                    .transition(.opacity)
            } else if let model, case .failed = model.status {
                SessionsErrorState { Task { await model.load() } }
                    .padding(.top, SessionsSpacing.xxl)
            } else {
                skeleton
                    .transition(.opacity)
            }
        }
        .sessionsAnimation(SessionsMotion.swap, value: model.map { if case .loaded = $0.status { 1 } else { 0 } })
        .sessionsConfirmation($confirmation)
        .background(background ?? brand.surfaceSecondaryBackground)
        .environment(\.accountPageBackground, background)
        // The account card's "Add a passkey": the sheet starts once loaded.
        .environment(\.accountSettingsStartsPasskey, startsPasskey)
        .navigationTitle(L10n.string("settings.account.title"))
        .navigationBarTitleDisplayMode(.inline)
        // Made on appear, not only in the task, so a kept answer draws on
        // the first frame rather than after a skeleton.
        .onAppear {
            if model == nil {
                model = AccountSettingsModel(client: client, publishableKey: publishableKey, merchantName: merchantName)
            }
        }
        .task {
            if model == nil {
                let m = AccountSettingsModel(
                    client: client,
                    publishableKey: publishableKey,
                    merchantName: merchantName
                )
                model = m
            }
            // A load cancelled because the screen was left goes back to `.idle`;
            // run it again on return rather than leaving the skeleton up.
            if let model, model.status.needsLoad || model.needsRefresh { await model.load() }
        }
    }

    @ViewBuilder
    private func content(_ model: AccountSettingsModel) -> some View {
        // The shared settings (profile, email, language, passkeys, family,
        // preferences, data) with this app's saved cards and way out slotted
        // into the web's order.
        AccountSettingsSections {
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                paymentMethodsSection(model)
                if let error = model.error {
                    SessionsInlineError(error)
                }
            }
        } dangerZone: {
            dangerZone(model)
        }
        .sessionsAnimation(value: model.error)
        .padding()
    }

    /// The profile card and one saved card, in the loaded sections' shape.
    private var skeleton: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                SkeletonText(characters: 8, font: SessionsTypography.sectionTitle)
                SessionsCard {
                    VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                        SkeletonText(characters: 24, font: .body)
                        SkeletonText(characters: 28, font: .body)
                    }
                }
            }
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                SkeletonText(characters: 14, font: SessionsTypography.sectionTitle)
                HStack(spacing: SessionsSpacing.md) {
                    Image(systemName: "creditcard").foregroundStyle(Color.sessionsSeparator)
                    VStack(alignment: .leading, spacing: 2) {
                        SkeletonText(characters: 14, font: SessionsTypography.rowTitle)
                        SkeletonText(characters: 6, font: SessionsTypography.caption)
                    }
                    Spacer()
                }
                .padding(SessionsSpacing.lg)
                .sessionsCardSurface(padding: 0)
            }
        }
        .padding()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.string("common.loading"))
    }

    /// Saved cards in one card, Add card as its last row.
    private func paymentMethodsSection(_ model: AccountSettingsModel) -> some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            SectionHeader(L10n.string("settings.paymentMethods"))
            VStack(spacing: 0) {
                ForEach(model.visibleCards) { card in
                    // The divider belongs to the row above it, so it folds
                    // away with the row it separates.
                    VStack(spacing: 0) {
                        cardRow(card, model: model)
                        AccountRowDivider()
                    }
                    .transition(.sessionsCollapse)
                }
                Button {
                    Task { await model.addCard() }
                } label: {
                    AccountActionRow(L10n.string("settings.addCard"), systemImage: "plus", isLoading: model.working)
                }
                .buttonStyle(.plain)
                .disabled(model.working)
            }
            .sessionsCardSurface(padding: 0)
        }
    }

    private func cardRow(_ card: AccountSettingsModel.Card, model: AccountSettingsModel) -> some View {
        HStack(spacing: SessionsSpacing.md) {
            // The card's network in one colour, as every card line draws it.
            PaymentCardMark(brand: card.brand)
                .foregroundStyle(Color.sessionsSubduedText)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(card.display).font(SessionsTypography.rowTitle)
                if let expiry = card.expiry {
                    Text(expiry).font(SessionsTypography.caption).foregroundStyle(Color.sessionsSubduedText)
                }
            }
            Spacer()
            if card.isDefault {
                StatusBadge(L10n.string("settings.default"), tone: .accent)
            }
            Menu {
                cardActions(card, model: model)
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(Color.sessionsSubduedText)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(L10n.string("settings.cardActions \(card.display)"))
        }
        .padding(.leading, SessionsSpacing.md)
        .padding(.vertical, SessionsSpacing.xs)
        // A press and hold anywhere on the row: the ⋯'s own items.
        .contentShape(Rectangle())
        .contextMenu { cardActions(card, model: model) }
    }

    /// The card's ⋯ items, and its press and hold's: Make default, then Remove.
    @ViewBuilder
    private func cardActions(_ card: AccountSettingsModel.Card, model: AccountSettingsModel) -> some View {
        if !card.isDefault {
            Button(L10n.string("settings.makeDefault"), systemImage: "star") {
                Task { await model.setDefault(card) }
            }
        }
        Divider()
        Button(L10n.string("action.remove"), systemImage: "trash", role: .destructive) {
            confirmation = ConfirmationRequest(
                title: L10n.string("settings.removeCard.title \(card.display)"),
                message: card.isDefault
                    ? L10n.string("settings.removeCard.messageDefault")
                    : L10n.string("settings.removeCard.message"),
                confirmLabel: L10n.string("settings.removeCard.button"),
                illustration: .remove,
                successMessage: L10n.string("settings.removeCard.success \(card.display)"),
                failureMessage: L10n.string("settings.removeCard.failure \(card.display)")
            ) {
                try await model.remove(card)
            }
        }
    }

    /// Sign out and Delete account: the last card, as rows.
    private func dangerZone(_ model: AccountSettingsModel) -> some View {
        VStack(spacing: 0) {
            if let onSignOut {
                Button {
                    Task { await onSignOut() }
                } label: {
                    AccountActionRow(
                        L10n.string("action.signOut"),
                        systemImage: "rectangle.portrait.and.arrow.right",
                        tone: .standard
                    )
                }
                .buttonStyle(.plain)
                AccountRowDivider()
            }
            Button {
                confirmation = ConfirmationRequest(
                    title: L10n.string("settings.deleteAccount"),
                    message: L10n.string("settings.deleteAccount.message"),
                    confirmLabel: L10n.string("settings.deleteAccount"),
                    illustration: .delete,
                    successMessage: L10n.string("settings.deleteAccount.success"),
                    failureMessage: L10n.string("settings.deleteAccount.failure")
                ) {
                    try await model.deleteAccount()
                    // Only a delete that went through signs out; a failure
                    // leaves the person signed in with the toast.
                    await onAccountDeleted()
                }
            } label: {
                AccountActionRow(
                    L10n.string("settings.deleteAccount"),
                    systemImage: "trash",
                    tone: .critical
                )
            }
            .buttonStyle(.plain)
        }
        .sessionsCardSurface(padding: 0)
    }
}
#endif

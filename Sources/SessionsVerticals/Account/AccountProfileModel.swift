import Foundation
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

/// The account settings page's state: the profile, its passkeys, the calendar
/// feed, and the per-business marketing opt-ins — `AccountSettingsPageQuery`
/// on web, minus what the apps own themselves (saved cards, deletion).
@MainActor
@Observable
final class AccountProfileModel {
    struct Profile: Sendable, Hashable {
        var userId: ID
        var name: String
        /// The explicit first / last name; empty when derived from `name`.
        var firstOverride: String
        var lastOverride: String
        var email: String
        var pronouns: String
        var gender: String
        var phone: String
        var locale: String
        var avatarURL: URL?
        var avatarThumbHash: String?
        var hasAvatar: Bool
        /// Stored metadata fields — social links and the buyer's own keys.
        var metadata: [AccountMetadataEntryData]
    }

    struct Passkey: Identifiable, Sendable, Hashable {
        let id: ID
        let name: String?
        let deviceLabel: String?
        let createdAt: Date

        var displayName: String { name?.accountNilIfBlank ?? L10n.string("passkeys.defaultName", table: .account) }
    }

    struct MarketingBusiness: Identifiable, Sendable, Hashable {
        let id: ID
        let name: String
        let iconURL: URL?
        let disclosure: String
        var subscribed: Bool
        /// Off because the viewer unsubscribed through one of the business's
        /// emails, which turning the toggle on lifts.
        var unsubscribedFromEmail: Bool = false

        /// The line under the row saying why the toggle is off, when it was
        /// an email's unsubscribe link rather than this toggle.
        var withdrawalHint: String? {
            unsubscribedFromEmail && !subscribed
                ? L10n.string("marketing.emailUnsubscribeHint", table: .account)
                : nil
        }
    }

    struct Calendar: Sendable, Hashable {
        var url: URL?
        var googleURL: URL?
    }

    struct Payload: Sendable, Hashable {
        var profile: Profile
        var passkeys: [Passkey]
        var calendar: Calendar
        var marketing: [MarketingBusiness]
    }

    private(set) var status: LoadStatus<Payload> = .idle
    /// What is on screen is kept from last time, not yet refreshed.
    private(set) var needsRefresh = false
    var notice: Toast?
    private(set) var isUploadingPhoto = false
    private(set) var isSavingLocale = false
    private(set) var isCreatingPasskey = false
    private(set) var busyBusinessIds: Set<ID> = []
    var localeError: String?

    let host: AccountHost

    init(host: AccountHost) {
        self.host = host
        // Opens on the account as it was last time; `load` refreshes it in place.
        if let me = host.client.cached(AccountProfileQuery())?.me {
            status = .loaded(Self.payload(me, origin: host.origin, businessId: host.businessId))
            needsRefresh = true
        }
    }

    var payload: Payload? {
        if case .loaded(let payload) = status { return payload }
        return nil
    }

    func load() async {
        if payload == nil { status = .loading }
        do {
            let result = try await host.client.run(AccountProfileQuery())
            guard let me = result.me else {
                status = .failed("signed out")
                return
            }
            let fresh = Self.payload(me, origin: host.origin, businessId: host.businessId)
            needsRefresh = false
            // The same account again leaves the page alone.
            if fresh != payload { status = .loaded(fresh) }
        } catch {
            if payload == nil { status = error.isCancellation ? .idle : .failed(String(describing: error)) }
        }
    }

    private static func payload(
        _ me: AccountProfileQuery.Data.Me,
        origin: URL,
        businessId: ID?
    ) -> Payload {
        let user = me.user
        let profile = Profile(
            userId: user.id,
            name: user.name.full ?? "",
            firstOverride: user.name.firstOverride ?? "",
            lastOverride: user.name.lastOverride ?? "",
            email: user.email ?? "",
            pronouns: user.pronouns ?? "",
            gender: user.gender ?? "",
            phone: user.phone ?? "",
            locale: user.locale ?? "en",
            avatarURL: user.avatar?.url.flatMap { URL(string: $0, relativeTo: origin)?.absoluteURL },
            avatarThumbHash: user.avatar?.thumbhash,
            hasAvatar: user.avatar != nil,
            metadata: user.metadata ?? []
        )
        let passkeys = me.passkeys.map {
            Passkey(id: $0.id, name: $0.name, deviceLabel: $0.deviceLabel, createdAt: $0.createdAt.date)
        }
        let calendar = Calendar(
            url: me.calendar.url.accountNilIfBlank.flatMap(URL.init(string:)),
            googleURL: me.calendar.googleUrl.accountNilIfBlank.flatMap(URL.init(string:))
        )
        let marketing = me.participatingBusinesses
            .filter { $0.emailMarketing?.collecting == true }
            .filter { businessId == nil || $0.id == businessId }
            .map { business in
                MarketingBusiness(
                    id: business.id,
                    name: business.name,
                    iconURL: business.brand?.icon?.url.flatMap { URL(string: $0, relativeTo: origin)?.absoluteURL },
                    disclosure: disclosure(business.name, descriptor: business.emailMarketing?.descriptor),
                    subscribed: business.viewerEmailMarketingConsent == "granted",
                    unsubscribedFromEmail: business.viewerEmailMarketingConsentWithdrawal == "emailUnsubscribe"
                )
            }
        return Payload(profile: profile, passkeys: passkeys, calendar: calendar, marketing: marketing)
    }

    /// The standard opt-in sentence (`buildEmailMarketingConsentDisclosure`),
    /// with the business's own description of what it sends when it has one.
    static func disclosure(_ businessName: String, descriptor: String?) -> String {
        if let descriptor = descriptor?.accountNilIfBlank {
            return L10n.format("marketing.disclosureWithDescriptor", table: .account, descriptor, businessName)
        }
        return L10n.format("marketing.disclosure", table: .account, businessName)
    }

    private func update(_ change: (inout Payload) -> Void) {
        guard var payload else { return }
        change(&payload)
        status = .loaded(payload)
    }

    // MARK: - Profile

    /// What the profile sheet edits, as typed.
    struct ProfileDraft: Sendable, Hashable {
        var name: String
        var firstName: String
        var lastName: String
        var gender: String
        var pronouns: String
        var phone: String
    }

    /// The `updateMe` arguments for what changed in `draft`, or the message to
    /// show — `saveProfile` on web: the full name is required, and the first /
    /// last overrides are sent only when edited, an empty one clearing it.
    nonisolated static func changes(
        from profile: Profile,
        to draft: ProfileDraft
    ) -> Result<UpdateMeMutation.Variables, ProfileError> {
        let trim = { (value: String) in value.trimmingCharacters(in: .whitespacesAndNewlines) }
        let name = trim(draft.name)
        guard !name.isEmpty else { return .failure(.nameRequired) }
        var variables = UpdateMeMutation.Variables()
        if name != profile.name { variables.name = name }
        if trim(draft.firstName) != profile.firstOverride { variables.firstName = trim(draft.firstName) }
        if trim(draft.lastName) != profile.lastOverride { variables.lastName = trim(draft.lastName) }
        if trim(draft.pronouns) != profile.pronouns { variables.pronouns = trim(draft.pronouns) }
        if trim(draft.gender) != profile.gender { variables.gender = trim(draft.gender) }
        if trim(draft.phone) != profile.phone { variables.phone = trim(draft.phone) }
        return .success(variables)
    }

    enum ProfileError: Error, Equatable { case nameRequired }

    /// Saves what changed; returns the message to show in the sheet, if any.
    func saveProfile(_ draft: ProfileDraft) async -> String? {
        guard let profile = payload?.profile else { return nil }
        let variables: UpdateMeMutation.Variables
        switch Self.changes(from: profile, to: draft) {
        case .failure: return L10n.string("profile.nameRequired", table: .account)
        case .success(let changes): variables = changes
        }
        guard !variables.isEmpty else { return nil }

        do {
            let result = try await host.client.run(UpdateMeMutation(variables: variables))
            if let message = result.updateMe.errors.combinedMessage { return message }
            await load()
            await host.didChangeProfile()
            notice = .success(L10n.string("profile.saved", table: .account))
            return nil
        } catch {
            return L10n.string("common.genericError", table: .account)
        }
    }

    /// Uploads a picked photo, then makes it the avatar.
    func uploadPhoto(_ data: Data, contentType: String) async {
        isUploadingPhoto = true
        defer { isUploadingPhoto = false }
        do {
            let image = try await host.client.uploadImage(data, contentType: contentType)
            let result = try await host.client.run(
                UpdateMeMutation(variables: .init(avatar: EntityRef(id: image.id)))
            )
            if let message = result.updateMe.errors.combinedMessage {
                notice = .critical(message)
                return
            }
            await load()
            await host.didChangeProfile()
            notice = .success(L10n.string("profile.photoUpdated", table: .account))
        } catch {
            notice = .critical(L10n.string("profile.photoFailed", table: .account))
        }
    }

    func removePhoto() async {
        isUploadingPhoto = true
        defer { isUploadingPhoto = false }
        do {
            let result = try await host.client.run(RemoveAvatarMutation())
            if let message = result.updateMe.errors.combinedMessage {
                notice = .critical(message)
                return
            }
            await load()
            await host.didChangeProfile()
            notice = .success(L10n.string("profile.photoRemoved", table: .account))
        } catch {
            notice = .critical(L10n.string("common.genericError", table: .account))
        }
    }

    // MARK: - Metadata

    /// Writes the metadata rows that changed, and deletes the keys removed —
    /// the account page's metadata editor on web, saved through
    /// `updateMe(metadata:)`. Returns the message to show, if any.
    func saveMetadata(_ rows: [MetadataRow]) async -> String? {
        guard let stored = payload?.profile.metadata else { return nil }
        let write = Self.metadataWrite(stored: stored, rows: rows)
        guard !write.isEmpty else { return nil }
        do {
            let result = try await host.client.run(UpdateMeMutation(variables: .init(metadata: write)))
            if let message = result.updateMe.errors.combinedMessage { return message }
            if let saved = result.updateMe.user?.metadata {
                update { $0.profile.metadata = saved }
            } else {
                await load()
            }
            notice = .success(L10n.string("metadata.saved", table: .commerce))
            return nil
        } catch {
            return L10n.string("common.genericError", table: .account)
        }
    }

    /// One editable metadata row: a key (blank until chosen) and its value.
    struct MetadataRow: Identifiable, Sendable, Hashable {
        let id: UUID
        var key: String
        var value: String

        init(id: UUID = UUID(), key: String, value: String) {
            self.id = id
            self.key = key
            self.value = value
        }
    }

    /// Only what changed: a row whose first value differs from the stored one
    /// is written (its later values kept), and a stored key with no row left
    /// is deleted. An unchanged
    /// row is not resent, so a value stored in another language is never
    /// overwritten by the text this device happened to read.
    nonisolated static func metadataWrite(
        stored: [AccountMetadataEntryData],
        rows: [MetadataRow]
    ) -> [UpdateMeMutation.MetadataValueInput] {
        var write: [UpdateMeMutation.MetadataValueInput] = []
        var seen = Set<String>()
        let storedByKey = Dictionary(stored.map { ($0.name, $0.values) }, uniquingKeysWith: { first, _ in first })
        for row in rows {
            let key = SocialLinks.normalizedKey(row.key)
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            let value = AccountMetadataCatalog.normalizeValue(row.value, forKey: key)
            if let current = storedByKey[key] {
                // The editor shows the first value; the rest are kept as they
                // are, as on the web. Emptying it deletes the key.
                guard value != current.first.map({ AccountMetadataCatalog.normalizeValue($0, forKey: key) }) ?? "" else {
                    continue
                }
                write.append(.init(name: key, values: value.isEmpty ? [] : [value] + current.dropFirst()))
            } else if !value.isEmpty {
                write.append(.init(name: key, values: [value]))
            }
        }
        for entry in stored where !seen.contains(entry.name) {
            write.append(.init(name: entry.name, values: []))
        }
        return write
    }

    // MARK: - Language

    static let locales = ["en", "fr", "es"]

    static func languageName(_ locale: String) -> String {
        L10n.string(forKey: "language.\(locales.contains(locale) ? locale : "en")", table: .account)
    }

    func setLocale(_ locale: String) async {
        guard let previous = payload?.profile.locale, previous != locale else { return }
        localeError = nil
        isSavingLocale = true
        update { $0.profile.locale = locale }
        defer { isSavingLocale = false }
        do {
            let result = try await host.client.run(UpdateMeMutation(variables: .init(locale: locale)))
            if let message = result.updateMe.errors.combinedMessage {
                localeError = message
                update { $0.profile.locale = previous }
                return
            }
            await host.didChangeProfile()
            notice = .success(L10n.format("language.changed", table: .account, Self.languageName(previous), Self.languageName(locale)))
        } catch {
            localeError = L10n.string("language.saveError", table: .account)
            update { $0.profile.locale = previous }
        }
    }

    // MARK: - Email

    /// Sends a code to `email`; returns the error to show, if any.
    func requestEmailChange(_ email: String) async -> String? {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return L10n.string("email.sheet.required", table: .account) }
        if trimmed.caseInsensitiveCompare(payload?.profile.email ?? "") == .orderedSame {
            return L10n.string("email.sheet.unchanged", table: .account)
        }
        do {
            let result = try await host.client.run(RequestEmailChangeMutation(variables: .init(email: trimmed)))
            return result.requestEmailChange.errors.combinedMessage
        } catch {
            return L10n.string("common.genericError", table: .account)
        }
    }

    func confirmEmailChange(_ email: String, code: String) async -> String? {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let result = try await host.client.run(
                ConfirmEmailChangeMutation(variables: .init(email: trimmed, code: code))
            )
            if let message = result.confirmEmailChange.errors.combinedMessage { return message }
            await load()
            await host.didChangeProfile()
            notice = .success(L10n.format("email.changed", table: .account, result.confirmEmailChange.user?.email ?? trimmed))
            return nil
        } catch {
            return L10n.string("common.genericError", table: .account)
        }
    }

    // MARK: - Passkeys

    /// Runs the platform ceremony and hands back the credential to name; nil
    /// when it was cancelled or failed (the failure is reported).
    func beginPasskey() async -> PasskeyRegistrar.Ceremony? {
        isCreatingPasskey = true
        do {
            let ceremony = try await PasskeyRegistrar(host: host).begin()
            return ceremony
        } catch PasskeyRegistrar.Failure.cancelled {
            isCreatingPasskey = false
            return nil
        } catch PasskeyRegistrar.Failure.alreadyRegistered {
            isCreatingPasskey = false
            notice = .success(L10n.string("passkeys.alreadyRegistered", table: .account))
            await load()
            return nil
        } catch PasskeyRegistrar.Failure.server(let message) {
            isCreatingPasskey = false
            notice = .critical(message)
            return nil
        } catch {
            isCreatingPasskey = false
            notice = .critical(L10n.string("passkeys.createFailed", table: .account))
            return nil
        }
    }

    /// Registers the credential under `name`. Dismissing the name prompt still
    /// finishes, with the default name, the way the web prompt does.
    func finishPasskey(_ ceremony: PasskeyRegistrar.Ceremony, name: String) async {
        defer { isCreatingPasskey = false }
        let label = name.accountNilIfBlank ?? L10n.string("passkeys.defaultName", table: .account)
        do {
            let passkey = try await ceremony.finish(name: label)
            notice = .success(L10n.format("passkeys.addedToast", table: .account, passkey.name ?? label))
            await load()
        } catch PasskeyRegistrar.Failure.server(let message) {
            notice = .critical(message)
        } catch {
            notice = .critical(L10n.string("passkeys.createFailed", table: .account))
        }
    }

    func rename(_ passkey: Passkey, to name: String) async {
        guard let trimmed = name.accountNilIfBlank, trimmed != passkey.name else { return }
        do {
            let result = try await host.client.run(UpdatePasskeyMutation(variables: .init(id: passkey.id, name: trimmed)))
            if let message = result.updatePasskey.errors.combinedMessage {
                notice = .critical(message)
                return
            }
            await load()
            notice = .success(L10n.format("passkeys.renamed", table: .account, trimmed))
        } catch {
            notice = .critical(L10n.string("common.genericError", table: .account))
        }
    }

    /// Behind the shared confirmation, which reports the outcome; throws the
    /// server's message on failure.
    func delete(_ passkey: Passkey) async throws {
        let result = try await host.client.run(DeletePasskeyMutation(variables: .init(id: passkey.id)))
        if let message = result.deletePasskey.errors.first?.message { throw accountFailure(message) }
        update { $0.passkeys.removeAll { $0.id == passkey.id } }
        await load()
    }

    // MARK: - Marketing

    func setSubscribed(_ business: MarketingBusiness, _ subscribed: Bool) async {
        busyBusinessIds.insert(business.id)
        defer { busyBusinessIds.remove(business.id) }
        update { payload in
            if let index = payload.marketing.firstIndex(where: { $0.id == business.id }) {
                payload.marketing[index].subscribed = subscribed
            }
        }
        let revert = { [weak self] in
            self?.update { payload in
                if let index = payload.marketing.firstIndex(where: { $0.id == business.id }) {
                    payload.marketing[index].subscribed = !subscribed
                }
            }
        }
        do {
            let result = try await host.client.run(
                AccountEmailMarketingConsentMutation(
                    variables: .init(business: EntityRef(id: business.id), action: subscribed ? "grant" : "withdraw")
                )
            )
            if let message = result.setMyEmailMarketingConsent.errors.combinedMessage {
                revert()
                notice = .critical(message)
            } else if subscribed {
                // The grant lifted the email's unsubscribe, so a later "off"
                // is this toggle's own.
                update { payload in
                    if let index = payload.marketing.firstIndex(where: { $0.id == business.id }) {
                        payload.marketing[index].unsubscribedFromEmail = false
                    }
                }
            }
        } catch {
            revert()
            notice = .critical(L10n.string("marketing.updateError", table: .account))
        }
    }

    // MARK: - Calendar

    /// Behind the shared confirmation; throws the server's message on failure.
    func resetCalendar() async throws {
        let result = try await host.client.run(ResetCalendarFeedMutation())
        if let message = result.resetCalendarFeed.errors.combinedMessage { throw accountFailure(message) }
        guard let calendar = result.resetCalendarFeed.calendar else { throw accountFailure(nil) }
        update {
            $0.calendar = Calendar(url: URL(string: calendar.url), googleURL: URL(string: calendar.googleUrl))
        }
    }
}

/// `updateMe(avatar: null)`, which is how a photo is removed. The shared
/// `UpdateMeMutation` leaves out a nil field, so it can't say "clear it".
struct RemoveAvatarMutation: GraphQLOperation {
    static let operationName = "NativeRemoveAvatar"
    static let document = """
    mutation NativeRemoveAvatar {
      updateMe(avatar: null) {
        user { id avatar { id } }
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable {}
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let errors: [OperationErrorData]
        }
        let updateMe: Payload
    }
    let variables = Variables()
}

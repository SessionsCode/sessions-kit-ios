import Foundation
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

/// The family section's state and its mutations — `FamilySettingsSection` on
/// web. Children first, then the other adults, then pending invites.
@MainActor
@Observable
final class FamilyModel {
    struct Member: Identifiable, Sendable, Hashable {
        let id: ID
        let familyId: ID
        let role: String
        let name: String
        let avatarURL: URL?
        let avatarThumbHash: String?
        let age: Int?
        let dateOfBirth: String?
        let consentStatus: String?
        let canGraduate: Bool
        let health: FamilyData.Member.HealthProfile?
        let consents: [String: Bool]
        let contacts: [FamilyData.Member.EmergencyContact]

        var isChild: Bool { role == "child" }
        var consentPending: Bool { isChild && consentStatus == "pending" }
        var consentMissing: Bool { isChild && consentStatus == nil }
        var hasAllergies: Bool { health?.allergies?.accountNilIfBlank != nil }

        var subtitle: String {
            switch role {
            case "child":
                guard let age else { return L10n.string("family.roleChild", table: .account) }
                return "\(L10n.string("family.roleChild", table: .account)) · \(L10n.format("family.ageYears", table: .account, "\(age)"))"
            case "manager": return L10n.string("family.roleManager", table: .account)
            default: return L10n.string("family.roleGuardian", table: .account)
            }
        }
    }

    struct Invite: Identifiable, Sendable, Hashable {
        let id: ID
        let email: String
        let role: String
    }

    struct Payload: Sendable, Hashable {
        let canGrow: Bool
        let viewerName: String?
        let familyId: ID?
        let children: [Member]
        let adults: [Member]
        let invites: [Invite]

        var isEnabled: Bool { canGrow || familyId != nil }
        var isEmpty: Bool { children.isEmpty && adults.isEmpty && invites.isEmpty }
    }

    private(set) var status: LoadStatus<Payload> = .idle
    var notice: Toast?

    let host: AccountHost

    init(host: AccountHost) { self.host = host }

    var payload: Payload? {
        if case .loaded(let payload) = status { return payload }
        return nil
    }

    func load() async {
        if payload == nil { status = .loading }
        do {
            let result = try await host.client.run(AccountFamiliesQuery())
            guard let me = result.me else { status = .failed("signed out"); return }
            status = .loaded(Self.payload(me, origin: host.origin))
        } catch {
            if payload == nil { status = error.isCancellation ? .idle : .failed(String(describing: error)) }
        }
    }

    private static func payload(_ me: AccountFamiliesQuery.Data.Me, origin: URL) -> Payload {
        var seen = Set<ID>()
        var children: [Member] = []
        var adults: [Member] = []
        for family in me.families {
            for member in family.members where seen.insert(member.user.id).inserted {
                let mapped = Member(
                    id: member.id,
                    familyId: family.id,
                    role: member.role,
                    name: member.user.name.full ?? member.user.email ?? "",
                    avatarURL: member.user.avatar?.url.flatMap { URL(string: $0, relativeTo: origin)?.absoluteURL },
                    avatarThumbHash: member.user.avatar?.thumbhash,
                    age: member.age,
                    dateOfBirth: member.dateOfBirth,
                    consentStatus: member.dataConsent?.status,
                    canGraduate: member.canGraduate,
                    health: member.healthProfile,
                    consents: Dictionary(member.consents.map { ($0.type, $0.granted) }, uniquingKeysWith: { a, _ in a }),
                    contacts: member.emergencyContacts
                )
                if member.role == "child" {
                    children.append(mapped)
                } else if member.user.id != me.user.id {
                    adults.append(mapped)
                }
            }
        }
        let invites = me.families.flatMap(\.pendingInvites).map { Invite(id: $0.id, email: $0.email, role: $0.role) }
        return Payload(
            canGrow: me.features.contains("familyAccounts"),
            viewerName: me.user.name.full,
            familyId: me.families.first?.id,
            children: children,
            adults: adults,
            invites: invites
        )
    }

    /// The family to add to, creating the viewer's first one when they have
    /// none yet.
    func ensureFamily() async -> ID? {
        if let id = payload?.familyId { return id }
        do {
            let result = try await host.client.run(CreateFamilyMutation(variables: .init(name: nil)))
            if let message = result.createFamily.errors.combinedMessage {
                notice = .critical(message)
                return nil
            }
            await load()
            return result.createFamily.family?.id
        } catch {
            notice = .critical(L10n.string("common.genericError", table: .account))
            return nil
        }
    }

    // MARK: Mutations that report through the section's toast

    /// Behind the shared confirmation, which reports the outcome; throws the
    /// server's message on failure.
    func remove(_ member: Member) async throws {
        let errors = try await host.client.run(RemoveFamilyMemberMutation(variables: .init(member: EntityRef(id: member.id))))
            .removeFamilyMember.errors
        if let message = errors.combinedMessage { throw accountFailure(message) }
        await load()
    }

    func revoke(_ invite: Invite) async throws {
        let errors = try await host.client.run(RevokeFamilyInviteMutation(variables: .init(invite: EntityRef(id: invite.id))))
            .revokeFamilyInvite.errors
        if let message = errors.combinedMessage { throw accountFailure(message) }
        await load()
    }

    func resendConsent(_ member: Member) async {
        await report(success: L10n.string("family.consentSent", table: .account)) {
            try await self.host.client.run(ResendChildDataConsentMutation(variables: .init(member: EntityRef(id: member.id))))
                .resendChildDataConsent.errors.combinedMessage
        }
    }

    private func report(success: String, _ run: @escaping () async throws -> String?) async {
        do {
            if let message = try await run() {
                notice = .critical(message)
                return
            }
            notice = .success(success)
            await load()
        } catch {
            notice = .critical(L10n.string("common.genericError", table: .account))
        }
    }

    // MARK: Mutations a sheet shows the error of

    struct ChildDraft {
        var name = ""
        var dateOfBirth: Date?
        var allergies = ""
        var conditions = ""
        var medications = ""
        var dietary = ""
        var notes = ""
        var consents: [String: Bool] = [:]
        var contacts: [ContactDraft] = []
        var acknowledged = false

        struct ContactDraft: Identifiable, Hashable {
            var id = UUID()
            var savedId: ID?
            var name = ""
            var phone = ""
        }

        static let consentTypes = ["photoMedia", "pickupAuthorization", "medicalTreatment", "selfSignout"]

        init() {}

        init(_ member: Member) {
            name = member.name
            dateOfBirth = member.dateOfBirth.flatMap(Self.parse)
            allergies = member.health?.allergies ?? ""
            conditions = member.health?.medicalConditions ?? ""
            medications = member.health?.medications ?? ""
            dietary = member.health?.dietaryRestrictions ?? ""
            notes = member.health?.notes ?? ""
            consents = member.consents
            contacts = member.contacts.map { ContactDraft(savedId: $0.id, name: $0.name, phone: $0.phone) }
        }

        var healthProfile: HealthProfileInput {
            HealthProfileInput(
                allergies: allergies.accountNilIfBlank,
                medicalConditions: conditions.accountNilIfBlank,
                medications: medications.accountNilIfBlank,
                dietaryRestrictions: dietary.accountNilIfBlank,
                notes: notes.accountNilIfBlank
            )
        }

        var consentInputs: [ConsentInput] {
            Self.consentTypes.map { ConsentInput(type: $0, granted: consents[$0] ?? false) }
        }

        /// A row missing its name or phone is dropped, as on web.
        func contactInputs(keepingIds: Bool) -> [EmergencyContactInput] {
            contacts.compactMap { contact in
                guard let name = contact.name.accountNilIfBlank, let phone = contact.phone.accountNilIfBlank else { return nil }
                return EmergencyContactInput(id: keepingIds ? contact.savedId : nil, name: name, phone: phone)
            }
        }

        var dateOfBirthString: String? { dateOfBirth.map(Self.format) }

        private static let isoDate: DateFormatter = {
            let formatter = DateFormatter()
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: "UTC")
            formatter.dateFormat = "yyyy-MM-dd"
            return formatter
        }()

        static func parse(_ string: String) -> Date? { isoDate.date(from: string) }
        static func format(_ date: Date) -> String { isoDate.string(from: date) }
    }

    func addChild(_ draft: ChildDraft) async -> String? {
        guard let name = draft.name.accountNilIfBlank else { return L10n.string("profile.nameRequired", table: .account) }
        guard draft.acknowledged else { return L10n.string("family.sheet.consentRequired", table: .account) }
        guard let familyId = await ensureFamily() else { return L10n.string("common.genericError", table: .account) }
        do {
            let result = try await host.client.run(AddChildMutation(variables: .init(
                family: EntityRef(id: familyId),
                name: name,
                dateOfBirth: draft.dateOfBirthString ?? "",
                consent: .attested,
                healthProfile: draft.healthProfile,
                consents: draft.consentInputs,
                emergencyContacts: draft.contactInputs(keepingIds: false)
            )))
            if let message = result.addChild.errors.combinedMessage { return message }
            await load()
            return nil
        } catch {
            return L10n.string("common.genericError", table: .account)
        }
    }

    func update(_ member: Member, with draft: ChildDraft) async -> String? {
        guard let name = draft.name.accountNilIfBlank else { return L10n.string("profile.nameRequired", table: .account) }
        do {
            let result = try await host.client.run(UpdateFamilyMemberMutation(variables: .init(
                member: EntityRef(id: member.id),
                name: name,
                dateOfBirth: draft.dateOfBirthString,
                healthProfile: draft.healthProfile,
                consents: draft.consentInputs,
                emergencyContacts: draft.contactInputs(keepingIds: true)
            )))
            if let message = result.updateFamilyMember.errors.combinedMessage { return message }
            await load()
            return nil
        } catch {
            return L10n.string("common.genericError", table: .account)
        }
    }

    func giveConsent(_ member: Member) async -> String? {
        do {
            let result = try await host.client.run(GiveChildDataConsentMutation(variables: .init(
                member: EntityRef(id: member.id), consent: .attested
            )))
            if let message = result.giveChildDataConsent.errors.combinedMessage { return message }
            notice = .success(L10n.string("family.consentSent", table: .account))
            await load()
            return nil
        } catch {
            return L10n.string("common.genericError", table: .account)
        }
    }

    func graduate(_ member: Member, email: String) async -> String? {
        guard let email = email.accountNilIfBlank else { return L10n.string("email.sheet.required", table: .account) }
        do {
            let result = try await host.client.run(GraduateTeenMutation(variables: .init(
                member: EntityRef(id: member.id), email: email
            )))
            if let message = result.graduateTeen.errors.combinedMessage { return message }
            await load()
            return nil
        } catch {
            return L10n.string("common.genericError", table: .account)
        }
    }

    /// Invites another adult as a guardian — the web offers no role choice.
    func invite(email: String) async -> String? {
        guard let email = email.accountNilIfBlank else { return L10n.string("email.sheet.required", table: .account) }
        guard let familyId = await ensureFamily() else { return L10n.string("common.genericError", table: .account) }
        do {
            let result = try await host.client.run(InviteGuardianMutation(variables: .init(
                family: EntityRef(id: familyId), email: email, role: "guardian"
            )))
            if let message = result.inviteGuardian.errors.combinedMessage { return message }
            notice = .success(L10n.format("family.invite.sent", table: .account, email))
            await load()
            return nil
        } catch {
            return L10n.string("common.genericError", table: .account)
        }
    }
}

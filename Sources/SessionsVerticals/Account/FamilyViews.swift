import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// The family section of the account settings: children, the other adults
/// and pending invites, with the ways to add, update and remove them.
/// Hidden for a viewer who has no family and can't start one.
struct FamilySection: View {
    @Environment(AccountHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @State private var model: FamilyModel?
    @State private var sheet: FamilySheet?
    @State private var confirmation: ConfirmationRequest?

    enum FamilySheet: Identifiable {
        case add
        case update(FamilyModel.Member)
        case consent(FamilyModel.Member)
        case graduate(FamilyModel.Member)
        case invite

        var id: String {
            switch self {
            case .add: "add"
            case .update(let member): "update-\(member.id.rawValue)"
            case .consent(let member): "consent-\(member.id.rawValue)"
            case .graduate(let member): "graduate-\(member.id.rawValue)"
            case .invite: "invite"
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let model {
                switch model.status {
                case .idle, .loading:
                    EmptyView()
                case .failed:
                    AccountSection(L10n.string("family.heading", table: .account), description: L10n.string("family.description", table: .account)) {
                        AccountErrorState { Task { await model.load() } }
                    }
                case .loaded(let payload):
                    if payload.isEnabled {
                        section(payload, model: model)
                    }
                }
            }
        }
        .toast(Binding(get: { model?.notice }, set: { model?.notice = $0 }))
        .sessionsConfirmation($confirmation)
        .sheet(item: $sheet) { sheet in
            if let model {
                Group {
                    switch sheet {
                    case .add:
                        FamilyMemberSheet(model: model, member: nil)
                    case .update(let member):
                        FamilyMemberSheet(model: model, member: member)
                    case .consent(let member):
                        GiveConsentSheet(model: model, member: member)
                    case .graduate(let member):
                        FamilyEmailSheet(
                            heading: L10n.string("family.graduate.heading", table: .account),
                            description: L10n.string("family.graduate.description", table: .account),
                            action: L10n.string("family.graduate.action", table: .account),
                            submit: { await model.graduate(member, email: $0) }
                        )
                    case .invite:
                        FamilyEmailSheet(
                            heading: L10n.string("family.invite.heading", table: .account),
                            description: L10n.string("family.invite.description", table: .account),
                            action: L10n.string("family.invite.action", table: .account),
                            submit: { await model.invite(email: $0) }
                        )
                    }
                }
                .brandedSheet(brand)
            }
        }
        .task {
            if model == nil {
                let model = FamilyModel(host: host)
                self.model = model
            }
            // A load cancelled because the screen was left goes back to `.idle`;
            // run it again on return rather than leaving the skeleton up.
            if let model, model.status.needsLoad { await model.load() }
        }
    }

    private func section(_ payload: FamilyModel.Payload, model: FamilyModel) -> some View {
        AccountSection(L10n.string("family.heading", table: .account), description: L10n.string("family.description", table: .account)) {
            VStack(spacing: SessionsSpacing.sm) {
                if payload.isEmpty {
                    AccountEmptyState(
                        systemImage: "person.2",
                        heading: L10n.string("family.empty", table: .account),
                        subheading: L10n.string("family.emptySubheading", table: .account)
                    )
                } else {
                    VStack(spacing: 0) {
                        let members = payload.children + payload.adults
                        ForEach(members) { member in
                            memberRow(member, model: model)
                                .transition(.opacity.combined(with: .move(edge: .leading)))
                            if member.id != members.last?.id || !payload.invites.isEmpty {
                                Divider().padding(.leading, 60)
                            }
                        }
                        ForEach(payload.invites) { invite in
                            inviteRow(invite, model: model)
                                .transition(.opacity.combined(with: .move(edge: .leading)))
                            if invite.id != payload.invites.last?.id { Divider().padding(.leading, 60) }
                        }
                    }
                    .sessionsCardSurface(padding: 0)
                    .animation(.snappy, value: payload)
                }
                if payload.canGrow {
                    HStack(spacing: SessionsSpacing.sm) {
                        Button(L10n.string("family.addChild", table: .account)) { sheet = .add }
                            .buttonStyle(.sessions(.secondary))
                        Button(L10n.string("family.invite", table: .account)) { sheet = .invite }
                            .buttonStyle(.sessions(.primary))
                    }
                }
            }
        }
    }

    private func memberRow(_ member: FamilyModel.Member, model: FamilyModel) -> some View {
        HStack(spacing: SessionsSpacing.md) {
            Avatar(name: member.name, url: member.avatarURL, thumbHash: member.avatarThumbHash, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(member.name)
                    .font(SessionsTypography.rowTitle)
                    .foregroundStyle(brand.surfacePrimaryText)
                Text(member.subtitle)
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
                if member.consentPending || member.consentMissing || member.hasAllergies {
                    HStack(spacing: SessionsSpacing.xs) {
                        if member.consentPending {
                            StatusBadge(L10n.string("family.consentPending", table: .account), tone: .warning)
                        }
                        if member.consentMissing {
                            StatusBadge(L10n.string("family.consentMissing", table: .account), tone: .warning)
                        }
                        if member.hasAllergies {
                            StatusBadge(L10n.string("family.allergies", table: .account), tone: .critical)
                        }
                    }
                }
            }
            Spacer(minLength: SessionsSpacing.sm)
            Menu {
                memberActions(member, model: model)
            } label: {
                AccountRowMenuLabel()
            }
            .accessibilityLabel(L10n.format("common.actionsFor", table: .account, member.name))
        }
        .padding(SessionsSpacing.md)
        // A press and hold anywhere on the row: the ⋯'s own items.
        .contentShape(Rectangle())
        .contextMenu { memberActions(member, model: model) }
    }

    /// The member's ⋯ items, and its press and hold's: Update, the consent
    /// steps, Graduate, then Remove.
    @ViewBuilder
    private func memberActions(_ member: FamilyModel.Member, model: FamilyModel) -> some View {
        if member.isChild {
            Button { sheet = .update(member) } label: {
                Label(L10n.string("common.update", table: .account), systemImage: "pencil")
            }
        }
        if member.consentPending {
            Button { Task { await model.resendConsent(member) } } label: {
                Label(L10n.string("family.resendConsent", table: .account), systemImage: "paperplane")
            }
        }
        if member.consentMissing {
            Button { sheet = .consent(member) } label: {
                Label(L10n.string("family.giveConsent", table: .account), systemImage: "signature")
            }
        }
        if member.canGraduate {
            Button { sheet = .graduate(member) } label: {
                Label(L10n.string("family.graduate", table: .account), systemImage: "person.badge.shield.checkmark")
            }
        }
        Divider()
        Button(role: .destructive) {
            confirmation = ConfirmationRequest(
                title: L10n.format("family.removeHeading", table: .account, member.name),
                message: L10n.format("family.removeBody", table: .account, member.name),
                confirmLabel: L10n.string("family.removeConfirm", table: .account),
                illustration: .remove,
                successMessage: L10n.format("family.removed", table: .account, member.name),
                failureMessage: L10n.format("family.removeFailed", table: .account, member.name),
                perform: { try await model.remove(member) }
            )
        } label: {
            Label(L10n.string("common.remove", table: .account), systemImage: "person.badge.minus")
        }
    }

    private func inviteRow(_ invite: FamilyModel.Invite, model: FamilyModel) -> some View {
        HStack(spacing: SessionsSpacing.md) {
            Avatar(name: invite.email, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(invite.email)
                    .font(SessionsTypography.rowTitle)
                    .foregroundStyle(brand.surfacePrimaryText)
                Text("\(L10n.string(forKey: invite.role == "manager" ? "family.roleManager" : "family.roleGuardian", table: .account)) · \(L10n.string("family.invitePending", table: .account))")
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
            Spacer(minLength: SessionsSpacing.sm)
            Menu {
                inviteActions(invite, model: model)
            } label: {
                AccountRowMenuLabel()
            }
            .accessibilityLabel(L10n.format("common.actionsFor", table: .account, invite.email))
        }
        .padding(SessionsSpacing.md)
        .contentShape(Rectangle())
        .contextMenu { inviteActions(invite, model: model) }
    }

    /// The invite's ⋯ item, and its press and hold's: Revoke.
    @ViewBuilder
    private func inviteActions(_ invite: FamilyModel.Invite, model: FamilyModel) -> some View {
        Button(role: .destructive) {
            confirmation = ConfirmationRequest(
                title: L10n.format("family.revokeHeading", table: .account, invite.email),
                message: L10n.string("family.revokeBody", table: .account),
                confirmLabel: L10n.string("family.revokeConfirm", table: .account),
                illustration: .lock,
                successMessage: L10n.format("family.revoked", table: .account, invite.email),
                failureMessage: L10n.format("family.revokeFailed", table: .account, invite.email),
                perform: { try await model.revoke(invite) }
            )
        } label: {
            Label(L10n.string("family.revokeInvite", table: .account), systemImage: "xmark.circle")
        }
    }
}

// MARK: - Add / update a child

private struct FamilyMemberSheet: View {
    let model: FamilyModel
    let member: FamilyModel.Member?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @State private var draft: FamilyModel.ChildDraft
    @State private var error: String?
    @State private var acknowledgeError = false
    @State private var saving = false

    init(model: FamilyModel, member: FamilyModel.Member?) {
        self.model = model
        self.member = member
        _draft = State(initialValue: member.map(FamilyModel.ChildDraft.init) ?? FamilyModel.ChildDraft())
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(SessionsTypography.rowSubtitle)
                            .foregroundStyle(Color.sessionsCriticalText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(SessionsSpacing.md)
                            .background(Color.sessionsCriticalText.opacity(0.12), in: RoundedRectangle(cornerRadius: brand.radii.md, style: .continuous))
                    }
                    VStack(spacing: SessionsSpacing.sm) {
                        SessionsFieldGroup([
                            SessionsField(label: L10n.string("profile.name", table: .account), kind: .name, text: $draft.name),
                        ])
                        DatePicker(
                            L10n.string("family.sheet.dateOfBirth", table: .account),
                            selection: Binding(get: { draft.dateOfBirth ?? .now }, set: { draft.dateOfBirth = $0 }),
                            in: ...Date.now,
                            displayedComponents: .date
                        )
                        .font(SessionsTypography.rowTitle)
                        .padding(SessionsSpacing.md)
                        .sessionsCardSurface(padding: 0, cornerRadius: \.field)
                    }
                    SessionsFormSection(L10n.string("family.sheet.healthHeading", table: .account), footer: L10n.string("family.sheet.healthDescription", table: .account)) {
                        VStack(spacing: 0) {
                            healthField("family.sheet.allergies", text: $draft.allergies)
                            Divider()
                            healthField("family.sheet.conditions", text: $draft.conditions)
                            Divider()
                            healthField("family.sheet.medications", text: $draft.medications)
                            Divider()
                            healthField("family.sheet.dietary", text: $draft.dietary)
                            Divider()
                            healthField("family.sheet.notes", text: $draft.notes)
                        }
                        .sessionsCardSurface(padding: 0, cornerRadius: \.field)
                    }
                    SessionsFormSection(L10n.string("family.sheet.consentsHeading", table: .account), footer: L10n.string("family.sheet.consentsDescription", table: .account)) {
                        VStack(spacing: 0) {
                            ForEach(FamilyModel.ChildDraft.consentTypes, id: \.self) { type in
                                Toggle(L10n.string(forKey: "family.consent.\(type)", table: .account), isOn: Binding(
                                    get: { draft.consents[type] ?? false },
                                    set: { draft.consents[type] = $0 }
                                ))
                                .tint(brand.accentTextColor)
                                .padding(SessionsSpacing.md)
                                if type != FamilyModel.ChildDraft.consentTypes.last { Divider() }
                            }
                        }
                        .sessionsCardSurface(padding: 0, cornerRadius: \.field)
                    }
                    contactsSection
                    if member == nil { noticeSection }
                    Button(L10n.string(forKey: member == nil ? "family.sheet.add" : "common.save", table: .account)) { Task { await save() } }
                        .buttonStyle(.sessions(.primary, isLoading: saving))
                        .disabled(saving)
                }
                .padding()
                .animation(.snappy, value: draft.contacts)
            }
            .brandedSheetSurface(brand)
            .navigationTitle(member.map { L10n.format("family.sheet.editHeading", table: .account, $0.name) } ?? L10n.string("family.sheet.addHeading", table: .account))
            .accountInlineTitle()
            .toolbar {
                SessionsCloseToolbarItem()
            }
        }
    }

    private func healthField(_ key: String, text: Binding<String>) -> some View {
        TextField(L10n.string(forKey: key, table: .account), text: text, axis: .vertical)
            .lineLimit(1...4)
            .padding(SessionsSpacing.md)
    }

    private var contactsSection: some View {
        SessionsFormSection(L10n.string("family.sheet.emergencyHeading", table: .account), footer: L10n.string("family.sheet.emergencyDescription", table: .account)) {
            VStack(spacing: SessionsSpacing.sm) {
                if draft.contacts.isEmpty {
                    Text(L10n.string("family.sheet.noContacts", table: .account))
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(SessionsSpacing.md)
                        .sessionsCardSurface(padding: 0, cornerRadius: \.field)
                }
                ForEach($draft.contacts) { $contact in
                    HStack(spacing: SessionsSpacing.sm) {
                        VStack(spacing: 0) {
                            TextField(L10n.string("family.sheet.contactName", table: .account), text: $contact.name)
                                .padding(SessionsSpacing.md)
                            Divider()
                            TextField(L10n.string("family.sheet.contactPhone", table: .account), text: $contact.phone)
                                .accountPhoneField()
                                .padding(SessionsSpacing.md)
                        }
                        .sessionsCardSurface(padding: 0, cornerRadius: \.field)
                        Button {
                            draft.contacts.removeAll { $0.id == contact.id }
                        } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(Color.sessionsCriticalText)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L10n.string("common.remove", table: .account))
                    }
                    .transition(.opacity)
                }
                HStack(spacing: SessionsSpacing.lg) {
                    Button(L10n.string("family.sheet.addContact", table: .account)) {
                        draft.contacts.append(.init())
                    }
                    if let viewer = model.payload?.viewerName?.accountNilIfBlank,
                       !draft.contacts.contains(where: { $0.name.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(viewer) == .orderedSame }) {
                        Button(L10n.string("family.sheet.addMe", table: .account)) {
                            draft.contacts.append(.init(name: viewer))
                        }
                    }
                }
                .font(SessionsTypography.rowSubtitle.weight(.semibold))
                .tint(brand.accentTextColor)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var noticeSection: some View {
        SessionsFormSection(L10n.string("family.sheet.noticeHeading", table: .account)) {
            ParentalConsentNotice(
                body: L10n.string("family.sheet.noticeBody", table: .account),
                acknowledged: $draft.acknowledged,
                showsError: acknowledgeError
            )
        }
        .onChange(of: draft.acknowledged) { _, on in if on { acknowledgeError = false } }
    }

    private func save() async {
        if member == nil, !draft.acknowledged {
            acknowledgeError = true
            return
        }
        saving = true
        error = if let member {
            await model.update(member, with: draft)
        } else {
            await model.addChild(draft)
        }
        saving = false
        if error == nil { dismiss() }
    }
}

/// The parental-consent notice, its acknowledgement switch, and the error
/// shown when someone submits without turning it on.
private struct ParentalConsentNotice: View {
    let body_: String
    @Binding var acknowledged: Bool
    let showsError: Bool

    @Environment(\.brandTheme) private var brand

    init(body: String, acknowledged: Binding<Bool>, showsError: Bool) {
        self.body_ = body
        _acknowledged = acknowledged
        self.showsError = showsError
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            Text(body_)
                .font(SessionsTypography.caption)
                .foregroundStyle(Color.sessionsSubduedText)
            Toggle(isOn: $acknowledged) {
                Text(L10n.string("family.sheet.acknowledge", table: .account))
                    .font(SessionsTypography.rowSubtitle)
            }
            .tint(brand.accentTextColor)
            .padding(SessionsSpacing.md)
            .sessionsCardSurface(padding: 0, cornerRadius: \.field)
            if showsError {
                Text(L10n.string("family.sheet.consentRequired", table: .account))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsCriticalText)
                    .transition(.opacity)
            }
        }
        .animation(.snappy, value: showsError)
    }
}

// MARK: - Give consent

private struct GiveConsentSheet: View {
    let model: FamilyModel
    let member: FamilyModel.Member

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @State private var acknowledged = false
    @State private var showsError = false
    @State private var error: String?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                    if let error {
                        Text(error)
                            .font(SessionsTypography.rowSubtitle)
                            .foregroundStyle(Color.sessionsCriticalText)
                    }
                    SessionsFormSection(L10n.string("family.sheet.noticeHeading", table: .account)) {
                        ParentalConsentNotice(
                            body: L10n.format("family.giveConsent.body", table: .account, member.name),
                            acknowledged: $acknowledged,
                            showsError: showsError
                        )
                    }
                    Text(L10n.string("family.giveConsent.note", table: .account))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                    Button(L10n.string("family.giveConsent", table: .account)) {
                        guard acknowledged else { showsError = true; return }
                        Task {
                            saving = true
                            error = await model.giveConsent(member)
                            saving = false
                            if error == nil { dismiss() }
                        }
                    }
                    .buttonStyle(.sessions(.primary, isLoading: saving))
                    .disabled(saving)
                }
                .padding()
            }
            .onChange(of: acknowledged) { _, on in if on { showsError = false } }
            .brandedSheetSurface(brand)
            .navigationTitle(L10n.format("family.giveConsent.heading", table: .account, member.name))
            .accountInlineTitle()
            .toolbar {
                SessionsCloseToolbarItem()
            }
        }
    }
}

// MARK: - One email field (graduate a teen, invite an adult)

private struct FamilyEmailSheet: View {
    let heading: String
    let description: String
    let action: String
    let submit: (String) async -> String?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @State private var email = ""
    @State private var error: String?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                Text(description)
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
                SessionsFieldGroup([
                    SessionsField(label: L10n.string("email.label", table: .account), kind: .email, text: $email),
                ])
                if let error {
                    Text(error)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsCriticalText)
                }
                Button(action) {
                    Task {
                        saving = true
                        error = await submit(email)
                        saving = false
                        if error == nil { dismiss() }
                    }
                }
                .buttonStyle(.sessions(.primary, isLoading: saving))
                .disabled(saving)
                Spacer()
            }
            .padding()
            .brandedSheetSurface(brand)
            .navigationTitle(heading)
            .accountInlineTitle()
            .toolbar {
                SessionsCloseToolbarItem()
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Accepting an invite

/// The page a co-guardian lands on from their invite email
/// (`/account/family/accept?invite=<token>`): who invited them, and the way in.
public struct FamilyInviteView: View {
    let token: String
    let onFinish: () -> Void

    @Environment(AccountHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @State private var status: LoadStatus<FamilyInvitePreviewQuery.Data.Invite?> = .idle
    @State private var accepting = false
    @State private var error: String?
    @State private var notice: Toast?

    public init(token: String, onFinish: @escaping () -> Void) {
        self.token = token
        self.onFinish = onFinish
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: SessionsSpacing.lg) {
                switch status {
                case .idle, .loading:
                    VStack(spacing: SessionsSpacing.md) {
                        SkeletonView().frame(width: 56, height: 56).clipShape(Circle())
                        SkeletonView().frame(width: 220, height: 18)
                        SkeletonView().frame(height: 44)
                    }
                    .padding(SessionsSpacing.lg)
                    .sessionsCardSurface(padding: 0)
                case .failed:
                    AccountErrorState { Task { await load() } }
                case .loaded(nil):
                    ContentUnavailableView(
                        L10n.string("family.accept.invalidHeading", table: .account),
                        systemImage: "envelope.badge",
                        description: Text(L10n.string("family.accept.invalidBody", table: .account))
                    )
                case .loaded(let invite?):
                    card(invite)
                }
            }
            .padding()
        }
        .background(brand.surfaceSecondaryBackground)
        .navigationTitle(L10n.string("family.accept.heading", table: .account))
        .accountInlineTitle()
        .toast($notice)
        .task { await load() }
    }

    private func card(_ invite: FamilyInvitePreviewQuery.Data.Invite) -> some View {
        let inviter = invite.invitedBy?.name.full?.accountNilIfBlank ?? L10n.string("family.accept.someone", table: .account)
        let family = invite.familyName?.accountNilIfBlank ?? L10n.string("family.accept.theirFamily", table: .account)
        return VStack(spacing: SessionsSpacing.md) {
            if let invitedBy = invite.invitedBy {
                Avatar(
                    name: invitedBy.name.full,
                    url: invitedBy.avatar?.url.flatMap { URL(string: $0, relativeTo: host.origin)?.absoluteURL },
                    thumbHash: invitedBy.avatar?.thumbhash,
                    size: 56
                )
            } else {
                Image(systemName: "person.2.fill")
                    .font(.title)
                    .foregroundStyle(brand.accentTextColor)
                    .frame(width: 56, height: 56)
            }
            Text(L10n.format("family.accept.invitedBy", table: .account, inviter, family))
                .font(SessionsTypography.rowTitleStrong)
                .multilineTextAlignment(.center)
            if let error {
                Text(error)
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsCriticalText)
                    .multilineTextAlignment(.center)
            }
            Text(L10n.string("family.accept.explainer", table: .account))
                .font(SessionsTypography.rowSubtitle)
                .foregroundStyle(Color.sessionsSubduedText)
                .multilineTextAlignment(.center)
            Button(L10n.string("family.accept.confirm", table: .account)) { Task { await accept(family: family) } }
                .buttonStyle(.sessions(.primary, isLoading: accepting))
                .disabled(accepting)
            Button(L10n.string("family.accept.decline", table: .account)) { onFinish() }
                .buttonStyle(.sessions(.secondary))
                .disabled(accepting)
        }
        .padding(SessionsSpacing.lg)
        .sessionsCardSurface(padding: 0)
    }

    private func load() async {
        status = .loading
        do {
            let result = try await host.client.run(FamilyInvitePreviewQuery(variables: .init(token: token)))
            status = .loaded(result.familyInvite)
        } catch {
            status = error.isCancellation ? .idle : .failed(String(describing: error))
        }
    }

    private func accept(family: String) async {
        accepting = true
        error = nil
        defer { accepting = false }
        do {
            let result = try await host.client.run(AcceptFamilyInviteMutation(variables: .init(token: token)))
            if let message = result.acceptFamilyInvite.errors.combinedMessage {
                error = message
                return
            }
            notice = .success(L10n.format("family.accept.joined", table: .account, family))
            try? await Task.sleep(for: .seconds(1))
            onFinish()
        } catch {
            self.error = L10n.string("common.genericError", table: .account)
        }
    }
}

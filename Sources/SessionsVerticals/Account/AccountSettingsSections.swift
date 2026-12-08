import SwiftUI
import SessionsDesignSystem
import SessionsModels
#if canImport(UIKit)
import UIKit
#endif

/// The buyer account settings, in the web's order: profile, email, language,
/// passkeys, connected apps, the app's saved cards, family,
/// marketing emails, calendar, your data, sign-ins, then the app's way out.
///
/// Push notifications live on the Notifications page (``MyAlertsView``),
/// beside the alerts they deliver.
///
/// The two slots are what each app keeps for itself: saved cards go through
/// its own Stripe integration, and deleting the account signs the app out.
public extension EnvironmentValues {
    /// Set when the account card's "Add a passkey" opened account settings:
    /// the page starts the passkey sheet once it has loaded.
    @Entry var accountSettingsStartsPasskey: Bool = false
}

public struct AccountSettingsSections<PaymentMethods: View, DangerZone: View>: View {
    @Environment(AccountHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @Environment(\.sessionsAccountCardTone) private var accountCardTone
    @State private var model: AccountProfileModel?
    @State private var editingProfile = false
    @State private var changingEmail = false
    @State private var exporting = false
    @State private var naming: PasskeyNaming?
    @State private var confirmation: ConfirmationRequest?
    @Environment(\.accountSettingsStartsPasskey) private var startsPasskey
    /// The card's "Add a passkey" runs once, not on every return to the page.
    @State private var startedPasskey = false

    private let paymentMethods: PaymentMethods
    private let dangerZone: DangerZone

    public init(
        @ViewBuilder paymentMethods: () -> PaymentMethods,
        @ViewBuilder dangerZone: () -> DangerZone
    ) {
        self.paymentMethods = paymentMethods()
        self.dangerZone = dangerZone()
    }

    public var body: some View {
        // Spacing 0: each section puts its space under itself, so one that
        // hides (no connected apps, no family) leaves no gap behind.
        VStack(alignment: .leading, spacing: 0) {
            if let model {
                switch model.status {
                case .idle, .loading:
                    loading
                case .failed:
                    AccountErrorState { Task { await model.load() } }
                case .loaded(let payload):
                    content(payload, model: model)
                }
            } else {
                loading
            }
        }
        .selfHidingSectionSpacing(SessionsSpacing.xl)
        // The page's own controls (a field's caret, a menu, a switch) in the
        // brand's accent: white label leaves the window untinted so its bar
        // icons stay neutral, and the default is the Sessions indigo.
        .tint(brand.accentTextColor)
        .toast(Binding(get: { model?.notice }, set: { model?.notice = $0 }))
        .sessionsConfirmation($confirmation)
        // Made on appear, not only in the task, so a kept answer draws on
        // the first frame rather than after a skeleton.
        .onAppear { if model == nil { model = AccountProfileModel(host: host) } }
        .task {
            if model == nil {
                let model = AccountProfileModel(host: host)
                self.model = model
            }
            // A load cancelled because the screen was left goes back to `.idle`;
            // run it again on return rather than leaving the skeleton up.
            if let model, model.status.needsLoad || model.needsRefresh { await model.load() }
            // Opened from the account card's "Add a passkey": start it, once.
            if startsPasskey, !startedPasskey, let model, case .loaded = model.status {
                startedPasskey = true
                await addPasskey(model)
            }
        }
    }

    private var loading: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
            // The profile header's own metrics: the 88pt photo centred, the
            // name and email line boxes, and Update profile under them.
            VStack(spacing: SessionsSpacing.sm) {
                SkeletonView(cornerRadius: \.round).frame(width: 88, height: 88)
                SkeletonText(characters: 14, font: SessionsTypography.heroTitle)
                SkeletonText(characters: 12, font: SessionsTypography.rowSubtitle)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, SessionsSpacing.sm)
            AccountSkeletonList(rows: 2)
            AccountSkeletonList(rows: 3)
        }
    }

    @ViewBuilder
    private func content(_ payload: AccountProfileModel.Payload, model: AccountProfileModel) -> some View {
        profileHeader(payload.profile, model: model)
            .modifier(SelfHidingSectionPadding())
        accountSection(payload.profile, model: model)
            .modifier(SelfHidingSectionPadding())
        if host.supportsPasskeys {
            passkeysSection(payload.passkeys, model: model)
        }
        ConnectedAppsSection(onNotice: { model.notice = $0 })
        paymentMethods
            .modifier(SelfHidingSectionPadding())
        FamilySection()
        AccountMetadataSection(model: model, stored: payload.profile.metadata)
        calendarSection(payload.calendar, model: model)
        // Communication, your data and sign-ins: pages of their own, one
        // card of rows.
        VStack(spacing: 0) {
            NavigationLink {
                AccountCommunicationView(model: model)
            } label: {
                AccountLinkRow(L10n.string("settings.communication", table: .account), systemImage: "envelope")
            }
            AccountRowDivider()
            Button {
                exporting = true
            } label: {
                AccountLinkRow(L10n.string("settings.yourData", table: .account), systemImage: "square.and.arrow.down")
            }
            AccountRowDivider()
            NavigationLink {
                SignInsView()
            } label: {
                AccountLinkRow(L10n.string("settings.viewSignIns", table: .account), systemImage: "desktopcomputer")
            }
        }
        .buttonStyle(.plain)
        .sessionsCardSurface(padding: 0)
        .modifier(SelfHidingSectionPadding())
        .sheet(isPresented: $exporting) {
            AccountExportSheet()
                .brandedSheet(brand)
        }
        dangerZone
    }

    // MARK: Profile

    /// Who the account is: the photo large and centred, the name under it,
    /// and Update profile as a quiet link — the photo opens the same sheet.
    private func profileHeader(_ profile: AccountProfileModel.Profile, model: AccountProfileModel) -> some View {
        VStack(spacing: SessionsSpacing.sm) {
            Button {
                editingProfile = true
            } label: {
                Avatar(name: profile.name.accountNilIfBlank ?? profile.email, url: profile.avatarURL, thumbHash: profile.avatarThumbHash, size: 88)
                    .overlay {
                        if model.isUploadingPhoto {
                            ProgressView().tint(.white)
                        }
                    }
                    // Whose account this is: Sessions. In Sessions' own apps
                    // its violet mark; inside a business's app the same S in
                    // the page's ink, as the sign-in sheet badges it, so
                    // Sessions' violet doesn't land on the business's colours.
                    .overlay(alignment: .bottomTrailing) {
                        Group {
                            if accountCardTone == .brand {
                                SessionsLanesMark(size: 24, animated: false)
                                    .foregroundStyle(brand.surfacePrimaryBackground)
                                    .frame(width: 26, height: 26)
                                    .clipShape(Circle())
                                    .background(brand.surfacePrimaryText, in: Circle())
                            } else {
                                SessionsMarkTile(size: 26)
                            }
                        }
                        .padding(2)
                        .background(brand.surfaceSecondaryBackground, in: Circle())
                        .offset(x: 2, y: 2)
                    }
            }
            .buttonStyle(.plain)
            // A tap shortcut; Update profile below is the one named control.
            .accessibilityHidden(true)
            VStack(spacing: 2) {
                Text(profile.name.accountNilIfBlank ?? profile.email)
                    .font(SessionsTypography.heroTitle)
                    .foregroundStyle(brand.surfacePrimaryText)
                    .multilineTextAlignment(.center)
                Text(L10n.string("settings.sessionsAccount", table: .account))
                    .font(SessionsTypography.caption.weight(.semibold))
                    .foregroundStyle(Color.sessionsSubduedText)
                // No email under the name: the Account card's Email row holds it.
            }
            Button(L10n.string("settings.updateProfile", table: .account)) { editingProfile = true }
                .font(SessionsTypography.rowSubtitle.weight(.semibold))
                .tint(brand.accentTextColor)
                .frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, SessionsSpacing.sm)
        .sheet(isPresented: $editingProfile) {
            ProfileSheet(model: model, profile: profile)
                .brandedSheet(brand)
        }
    }

    /// Email and language: one card of two rows, and one line under it.
    private func accountSection(_ profile: AccountProfileModel.Profile, model: AccountProfileModel) -> some View {
        // No heading: the page is Account, and this is its first card.
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            VStack(spacing: 0) {
                Button {
                    changingEmail = true
                } label: {
                    HStack(spacing: SessionsSpacing.md) {
                        Text(L10n.string("email.label", table: .account))
                            .font(SessionsTypography.rowTitle)
                            .foregroundStyle(brand.surfacePrimaryText)
                        Spacer(minLength: SessionsSpacing.sm)
                        Text(profile.email)
                            .font(SessionsTypography.rowTitle)
                            .foregroundStyle(Color.sessionsSubduedText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                    .padding(SessionsSpacing.md)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(L10n.string("common.update", table: .account))
                AccountRowDivider(inset: SessionsSpacing.md)
                HStack(spacing: SessionsSpacing.md) {
                    Text(L10n.string("language.label", table: .account))
                        .font(SessionsTypography.rowTitle)
                        .foregroundStyle(brand.surfacePrimaryText)
                    Spacer(minLength: SessionsSpacing.sm)
                    if model.isSavingLocale { ProgressView().controlSize(.small) }
                    Picker(L10n.string("language.label", table: .account), selection: Binding(
                        get: { profile.locale },
                        set: { locale in Task { await model.setLocale(locale) } }
                    )) {
                        ForEach(AccountProfileModel.locales, id: \.self) { locale in
                            Text(AccountProfileModel.languageName(locale)).tag(locale)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .tint(brand.accentTextColor)
                }
                .padding(.leading, SessionsSpacing.md)
                .padding(.trailing, SessionsSpacing.xs)
                .frame(minHeight: 44)
            }
            .sessionsCardSurface(padding: 0)
            if let error = model.localeError {
                AccountSectionFooter(error, tone: .sessionsCriticalText)
            } else {
                AccountSectionFooter(L10n.string("email.description", table: .account))
            }
        }
        .sheet(isPresented: $changingEmail) {
            if let model = self.model {
                EmailChangeSheet(model: model, currentEmail: profile.email)
                    .brandedSheet(brand)
            }
        }
    }

    // MARK: Passkeys

    /// The platform's passkey sheet, then the name prompt.
    private func addPasskey(_ model: AccountProfileModel) async {
        if let ceremony = await model.beginPasskey() {
            naming = PasskeyNaming(
                initialName: L10n.format(
                    "passkeys.defaultNameWithDate", table: .account,
                    Date.now.formatted(.dateTime.month(.wide).day().year())
                ),
                heading: L10n.string("passkeys.nameHeading", table: .account),
                message: L10n.string("passkeys.nameBody", table: .account),
                commit: { name in await model.finishPasskey(ceremony, name: name) }
            )
        }
    }

    private func passkeysSection(_ passkeys: [AccountProfileModel.Passkey], model: AccountProfileModel) -> some View {
        AccountSection(L10n.string("passkeys.heading", table: .account), description: L10n.string("passkeys.description", table: .account)) {
            VStack(spacing: 0) {
                ForEach(passkeys) { passkey in
                    passkeyRow(passkey, model: model)
                        .transition(.opacity.combined(with: .move(edge: .leading)))
                    AccountRowDivider()
                }
                Button {
                    Task { await addPasskey(model) }
                } label: {
                    AccountActionRow(
                        L10n.string("passkeys.add", table: .account),
                        systemImage: "plus",
                        isLoading: model.isCreatingPasskey
                    )
                }
                .buttonStyle(.plain)
                .disabled(model.isCreatingPasskey)
            }
            .sessionsCardSurface(padding: 0)
            .animation(.snappy, value: passkeys)
        }
        .sheet(item: $naming) { naming in
            PasskeyNameSheet(naming: naming)
                .brandedSheet(brand)
        }
    }

    private func passkeyRow(_ passkey: AccountProfileModel.Passkey, model: AccountProfileModel) -> some View {
        HStack(spacing: SessionsSpacing.md) {
            Image(systemName: "person.badge.key.fill")
                .foregroundStyle(brand.accentTextColor)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(passkey.displayName)
                    .font(SessionsTypography.rowTitle)
                    .foregroundStyle(brand.surfacePrimaryText)
                if let label = passkey.deviceLabel {
                    Text(label)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                Text(L10n.format("passkeys.added", table: .account, AccountDates.relativeDate(passkey.createdAt)))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
            Spacer(minLength: SessionsSpacing.sm)
            Menu {
                Button {
                    naming = PasskeyNaming(
                        initialName: passkey.name ?? "",
                        heading: L10n.string("passkeys.renameHeading", table: .account),
                        message: L10n.string("passkeys.renameBody", table: .account),
                        commit: { name in await model.rename(passkey, to: name) }
                    )
                } label: {
                    Label(L10n.string("passkeys.rename", table: .account), systemImage: "pencil")
                }
                Button(role: .destructive) {
                    confirmation = ConfirmationRequest(
                        title: L10n.format("passkeys.removeHeading", table: .account, passkey.displayName),
                        message: L10n.string("passkeys.removeBody", table: .account),
                        confirmLabel: L10n.string("passkeys.removeConfirm", table: .account),
                        illustration: .remove,
                        successMessage: L10n.format("passkeys.removed", table: .account, passkey.displayName),
                        failureMessage: L10n.format("passkeys.removeFailed", table: .account, passkey.displayName),
                        perform: { try await model.delete(passkey) }
                    )
                } label: {
                    Label(L10n.string("passkeys.remove", table: .account), systemImage: "trash")
                }
            } label: {
                AccountRowMenuLabel()
            }
            .accessibilityLabel(L10n.format("common.actionsFor", table: .account, passkey.displayName))
        }
        .padding(SessionsSpacing.md)
    }

    // MARK: Calendar

    @ViewBuilder
    private func calendarSection(_ calendar: AccountProfileModel.Calendar, model: AccountProfileModel) -> some View {
        if calendar.url != nil || calendar.googleURL != nil {
            AccountSection(L10n.string("calendar.heading", table: .account), description: L10n.string("calendar.description", table: .account)) {
                VStack(spacing: 0) {
                    if let google = calendar.googleURL {
                        Link(destination: google) {
                            AccountLinkRow(L10n.string("calendar.google", table: .account), systemImage: "calendar.badge.plus")
                        }
                        Divider().padding(.leading, 52)
                    }
                    if let url = calendar.url {
                        Link(destination: Self.webcal(url)) {
                            AccountLinkRow(L10n.string("calendar.subscribe", table: .account), systemImage: "calendar")
                        }
                        Divider().padding(.leading, 52)
                    }
                    Button {
                        confirmation = ConfirmationRequest(
                            title: L10n.string("calendar.resetHeading", table: .account),
                            message: L10n.string("calendar.resetBody", table: .account),
                            confirmLabel: L10n.string("calendar.reset", table: .account),
                            illustration: .link,
                            successMessage: L10n.string("calendar.resetDone", table: .account),
                            failureMessage: L10n.string("calendar.resetFailed", table: .account),
                            perform: { try await model.resetCalendar() }
                        )
                    } label: {
                        HStack(spacing: SessionsSpacing.md) {
                            Image(systemName: "arrow.clockwise").frame(width: 24)
                            Text(L10n.string("calendar.reset", table: .account))
                            Spacer()
                        }
                        .foregroundStyle(Color.sessionsCriticalText)
                        .padding(SessionsSpacing.md)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .sessionsCardSurface(padding: 0)
            }
        }
    }

    /// The feed as a `webcal:` link, which the system Calendar subscribes to.
    private static func webcal(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        components.scheme = "webcal"
        return components.url ?? url
    }

}

// MARK: - Communication

/// Who may email you: each business you've booked with that asks to send
/// marketing, with its own switch and the words you agree to. A page of its
/// own under settings, not a list on settings itself.
struct AccountCommunicationView: View {
    let model: AccountProfileModel
    @Environment(\.brandTheme) private var brand
    @Environment(\.accountPageBackground) private var pageBackground

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                let businesses = model.payload?.marketing ?? []
                // One list, its description once under the heading: each
                // row's consent words are its own second line, so nothing
                // stacks under the last of them.
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    SectionHeader(
                        L10n.string("marketing.heading", table: .account),
                        subtitle: L10n.string("marketing.description", table: .account)
                    )
                    if businesses.isEmpty {
                        AccountEmptyState(
                            systemImage: "envelope",
                            heading: L10n.string("communication.empty", table: .account),
                            subheading: nil
                        )
                    } else {
                        VStack(spacing: 0) {
                            ForEach(businesses) { business in
                                row(business)
                                if business.id != businesses.last?.id { AccountRowDivider(inset: 60) }
                            }
                        }
                        .sessionsCardSurface(padding: 0)
                    }
                }
            }
            .padding()
            .tint(brand.accentTextColor)
        }
        .background(pageBackground ?? brand.surfaceSecondaryBackground)
        .navigationTitle(L10n.string("settings.communication", table: .account))
        .accountInlineTitle()
        .toast(Binding(get: { model.notice }, set: { model.notice = $0 }))
    }

    private func row(_ business: AccountProfileModel.MarketingBusiness) -> some View {
        Toggle(isOn: Binding(
            get: { business.subscribed },
            set: { value in Task { await model.setSubscribed(business, value) } }
        )) {
            // Centred with the switch, as the Android row sits.
            HStack(alignment: .center, spacing: SessionsSpacing.md) {
                Avatar(name: business.name, url: business.iconURL, size: 36, rounded: true, brandFill: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(business.name)
                        .font(SessionsTypography.rowTitle)
                        .foregroundStyle(brand.surfacePrimaryText)
                    Text(business.disclosure)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .fixedSize(horizontal: false, vertical: true)
                    if let hint = business.withdrawalHint {
                        Text(hint)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .tint(brand.accentTextColor)
        .disabled(model.busyBusinessIds.contains(business.id))
        .padding(SessionsSpacing.md)
    }
}

// MARK: - Profile sheet

private struct ProfileSheet: View {
    let model: AccountProfileModel
    let profile: AccountProfileModel.Profile

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @State private var name: String
    @State private var firstName: String
    @State private var lastName: String
    @State private var showsNameParts: Bool
    @State private var gender: String
    @State private var customGender: Bool
    @State private var pronouns: String
    @State private var customPronouns: Bool
    @State private var phone: String
    @State private var error: String?
    @State private var saving = false
    #if canImport(UIKit)
    @State private var pickingPhoto = false
    #endif

    static let pronounKeys = ["sheHer", "heHim", "theyThem", "sheThey", "heThey", "any"]
    /// The web's `commonGenderChoices`, stored as the chosen label's text.
    static let genderKeys = ["woman", "man", "nonBinary", "preferNotToSay"]

    static func genderLabel(_ key: String) -> String {
        L10n.string(forKey: "profile.gender.\(key)", table: .commerce)
    }

    init(model: AccountProfileModel, profile: AccountProfileModel.Profile) {
        self.model = model
        self.profile = profile
        _name = State(initialValue: profile.name)
        _firstName = State(initialValue: profile.firstOverride)
        _lastName = State(initialValue: profile.lastOverride)
        // Open from the start when an override exists, as on the web.
        _showsNameParts = State(initialValue: !profile.firstOverride.isEmpty || !profile.lastOverride.isEmpty)
        _gender = State(initialValue: profile.gender)
        let genders = Self.genderKeys.map(Self.genderLabel)
        _customGender = State(initialValue: !profile.gender.isEmpty
            && !genders.contains { $0.caseInsensitiveCompare(profile.gender.trimmingCharacters(in: .whitespaces)) == .orderedSame })
        _pronouns = State(initialValue: profile.pronouns)
        let known = Self.pronounKeys.map { L10n.string(forKey: "profile.pronouns.\($0)", table: .account) }
        _customPronouns = State(initialValue: !profile.pronouns.isEmpty
            && !known.contains { $0.caseInsensitiveCompare(profile.pronouns.trimmingCharacters(in: .whitespaces)) == .orderedSame })
        _phone = State(initialValue: profile.phone)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                    photo
                    nameFields
                    genderPicker
                    pronounsPicker
                    Text(L10n.string("profile.visibilityNote", table: .account))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                    SessionsFormSection(footer: L10n.string("profile.phoneHelp", table: .account)) {
                        TextField(L10n.string("profile.phone", table: .account), text: $phone)
                            .accountPhoneField()
                            .padding(SessionsSpacing.md)
                            .sessionsCardSurface(padding: 0, cornerRadius: \.field)
                    }
                    if let error {
                        Text(error)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsCriticalText)
                    }
                    Button(L10n.string("common.save", table: .account)) {
                        Task {
                            saving = true
                            error = await model.saveProfile(.init(
                                name: name,
                                firstName: firstName,
                                lastName: lastName,
                                gender: gender,
                                pronouns: pronouns,
                                phone: phone
                            ))
                            saving = false
                            if error == nil { dismiss() }
                        }
                    }
                    .buttonStyle(.sessions(.primary, isLoading: saving))
                    .disabled(saving || model.isUploadingPhoto)
                }
                .padding()
            }
            .brandedSheetSurface(brand)
            .navigationTitle(L10n.string("profile.heading", table: .account))
            .accountInlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", table: .account)) { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }

    private var photo: some View {
        HStack(spacing: SessionsSpacing.md) {
            Avatar(name: profile.name, url: model.payload?.profile.avatarURL, thumbHash: model.payload?.profile.avatarThumbHash, size: 72)
                .overlay { if model.isUploadingPhoto { ProgressView().tint(.white) } }
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                #if canImport(UIKit)
                Button(L10n.string("profile.uploadPhoto", table: .account)) { pickingPhoto = true }
                    .buttonStyle(.sessions(.secondary, isLoading: model.isUploadingPhoto, fullWidth: false))
                    .sheet(isPresented: $pickingPhoto) {
                        AvatarPicker { data in
                            Task { await model.uploadPhoto(data, contentType: "image/jpeg") }
                        }
                        .ignoresSafeArea()
                    }
                #endif
                if model.payload?.profile.hasAvatar == true {
                    Button(L10n.string("profile.removePhoto", table: .account), role: .destructive) {
                        Task { await model.removePhoto() }
                    }
                    .font(SessionsTypography.rowSubtitle)
                    .disabled(model.isUploadingPhoto)
                }
            }
        }
    }

    /// The full name, and behind "Customize" the first and last name it
    /// otherwise splits into — the derived parts shown as placeholders.
    private var nameFields: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            SessionsFieldGroup([
                SessionsField(label: L10n.string("profile.name", table: .account), kind: .name, text: $name),
            ])
            if showsNameParts {
                let derived = AccountMetadataCatalog.derivedNameParts(name)
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    HStack(spacing: SessionsSpacing.sm) {
                        nameField(L10n.string("profile.firstName", table: .commerce), placeholder: derived.first, text: $firstName)
                        nameField(L10n.string("profile.lastName", table: .commerce), placeholder: derived.last, text: $lastName)
                    }
                    Text(L10n.string("profile.nameSplitHelp", table: .commerce))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .transition(.sessionsCollapse)
            } else {
                Button(L10n.string("profile.customizeName", table: .commerce)) { showsNameParts = true }
                    .font(SessionsTypography.rowSubtitle.weight(.semibold))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .tint(brand.accentTextColor)
                    .transition(.opacity)
            }
        }
        .sessionsAnimation(value: showsNameParts)
    }

    private func nameField(_ label: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
            Text(label)
                .font(SessionsTypography.caption)
                .foregroundStyle(Color.sessionsSubduedText)
            TextField(placeholder.isEmpty ? label : placeholder, text: text)
                .padding(SessionsSpacing.md)
                .sessionsCardSurface(padding: 0, cornerRadius: \.field)
        }
        .frame(maxWidth: .infinity)
    }

    /// Gender: a common choice, "Not specified", or "Other" with the buyer's
    /// own words — the web's `ChoiceSelect`.
    private var genderPicker: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            HStack {
                Text(L10n.string("profile.gender", table: .commerce))
                    .font(SessionsTypography.rowTitle)
                Spacer()
                Menu {
                    Button(L10n.string("common.notSpecified", table: .account)) { gender = ""; customGender = false }
                    ForEach(Self.genderKeys, id: \.self) { key in
                        let label = Self.genderLabel(key)
                        Button(label) { gender = label; customGender = false }
                    }
                    Button(L10n.string("common.other", table: .account)) {
                        if !customGender { gender = "" }
                        customGender = true
                    }
                } label: {
                    Text(customGender ? L10n.string("common.other", table: .account) : (gender.accountNilIfBlank ?? L10n.string("common.notSpecified", table: .account)))
                        .foregroundStyle(brand.accentTextColor)
                }
            }
            .padding(SessionsSpacing.md)
            .sessionsCardSurface(padding: 0, cornerRadius: \.field)
            if customGender {
                TextField(L10n.string("profile.gender.custom", table: .commerce), text: $gender)
                    .padding(SessionsSpacing.md)
                    .sessionsCardSurface(padding: 0, cornerRadius: \.field)
                    .transition(.opacity)
            }
        }
        .animation(.snappy, value: customGender)
    }

    private var pronounsPicker: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            HStack {
                Text(L10n.string("profile.pronouns", table: .account))
                    .font(SessionsTypography.rowTitle)
                Spacer()
                Menu {
                    Button(L10n.string("common.notSpecified", table: .account)) { pronouns = ""; customPronouns = false }
                    ForEach(Self.pronounKeys, id: \.self) { key in
                        let label = L10n.string(forKey: "profile.pronouns.\(key)", table: .account)
                        Button(label) { pronouns = label; customPronouns = false }
                    }
                    Button(L10n.string("common.other", table: .account)) { customPronouns = true }
                } label: {
                    Text(customPronouns ? L10n.string("common.other", table: .account) : (pronouns.accountNilIfBlank ?? L10n.string("common.notSpecified", table: .account)))
                        .foregroundStyle(brand.accentTextColor)
                }
            }
            .padding(SessionsSpacing.md)
            .sessionsCardSurface(padding: 0, cornerRadius: \.field)
            if customPronouns {
                TextField(L10n.string("profile.pronouns.custom", table: .account), text: $pronouns)
                    .accountNoAutocapitalization()
                    .padding(SessionsSpacing.md)
                    .sessionsCardSurface(padding: 0, cornerRadius: \.field)
                    .transition(.opacity)
            }
        }
        .animation(.snappy, value: customPronouns)
    }
}

#if canImport(UIKit)
/// The system photo picker, cropped to a square JPEG the upload accepts
/// (under the server's 5 MB cap).
private struct AvatarPicker: UIViewControllerRepresentable {
    let onPick: (Data) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.allowsEditing = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onPick: (Data) -> Void
        init(onPick: @escaping (Data) -> Void) { self.onPick = onPick }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            let image = (info[.editedImage] ?? info[.originalImage]) as? UIImage
            picker.dismiss(animated: true)
            guard let image, let data = Self.jpeg(image) else { return }
            onPick(data)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            picker.dismiss(animated: true)
        }

        private static func jpeg(_ image: UIImage) -> Data? {
            let side: CGFloat = 1024
            let scale = min(1, side / max(image.size.width, image.size.height))
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let resized = UIGraphicsImageRenderer(size: size).image { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            return resized.jpegData(compressionQuality: 0.85)
        }
    }
}
#endif

// MARK: - Email change

private struct EmailChangeSheet: View {
    let model: AccountProfileModel
    let currentEmail: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @State private var email: String
    @State private var code = ""
    @State private var awaitingCode = false
    @State private var working = false
    @State private var error: String?
    @State private var resendAvailableAt = Date.distantPast

    init(model: AccountProfileModel, currentEmail: String) {
        self.model = model
        self.currentEmail = currentEmail
        _email = State(initialValue: currentEmail)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                    if awaitingCode { codeStep } else { emailStep }
                    if let error {
                        Text(error)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsCriticalText)
                    }
                }
                .padding()
                .animation(.snappy, value: awaitingCode)
            }
            .brandedSheetSurface(brand)
            .navigationTitle(L10n.string("email.sheet.heading", table: .account))
            .accountInlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", table: .account)) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var emailStep: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            SessionsFormSection(footer: L10n.string("email.sheet.description", table: .account)) {
                SessionsFieldGroup([
                    SessionsField(label: L10n.string("email.label", table: .account), kind: .email, text: $email),
                ])
            }
            Button(L10n.string("email.sheet.send", table: .account)) { Task { await send() } }
                .buttonStyle(.sessions(.primary, isLoading: working))
                .disabled(working)
        }
        .transition(.opacity)
    }

    private var codeStep: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            Text(L10n.string("email.sheet.codeHeading", table: .account))
                .font(SessionsTypography.rowTitleStrong)
            SessionsFormSection(footer: L10n.format("email.sheet.codeSent", table: .account, email.trimmingCharacters(in: .whitespaces))) {
                SessionsFieldGroup([
                    SessionsField(label: L10n.string("email.sheet.codeLabel", table: .account), kind: .code, text: $code),
                ])
            }
            .onChange(of: code) { _, value in
                if value.trimmingCharacters(in: .whitespaces).count == 6 { Task { await confirm() } }
            }
            HStack(spacing: SessionsSpacing.lg) {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Button(L10n.string("email.sheet.resend", table: .account)) { Task { await send() } }
                        .disabled(working || context.date < resendAvailableAt)
                }
                Button(L10n.string("email.sheet.changeEmail", table: .account)) {
                    awaitingCode = false
                    code = ""
                    error = nil
                }
                .disabled(working)
            }
            .font(SessionsTypography.rowSubtitle.weight(.semibold))
            .tint(brand.accentTextColor)
            Button(L10n.string("email.sheet.confirm", table: .account)) { Task { await confirm() } }
                .buttonStyle(.sessions(.primary, isLoading: working))
                .disabled(working || code.trimmingCharacters(in: .whitespaces).count != 6)
        }
        .transition(.opacity)
    }

    private func send() async {
        working = true
        error = await model.requestEmailChange(email)
        working = false
        if error == nil {
            code = ""
            awaitingCode = true
            resendAvailableAt = .now.addingTimeInterval(5)
        }
    }

    private func confirm() async {
        let trimmed = code.trimmingCharacters(in: .whitespaces)
        guard trimmed.count == 6, !working else { return }
        working = true
        error = await model.confirmEmailChange(email, code: trimmed)
        working = false
        if error == nil { dismiss() }
    }
}

// MARK: - Passkey name

struct PasskeyNaming: Identifiable {
    let id = UUID()
    let initialName: String
    let heading: String
    let message: String
    let commit: @MainActor (String) async -> Void
}

/// Names a new passkey, or renames one. Saving and dismissing both commit,
/// the way the web prompt does: a passkey the platform already created is
/// registered either way.
private struct PasskeyNameSheet: View {
    let naming: PasskeyNaming

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @State private var name: String
    @State private var committed = false

    init(naming: PasskeyNaming) {
        self.naming = naming
        _name = State(initialValue: naming.initialName)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                Text(naming.message)
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
                SessionsFieldGroup([
                    SessionsField(
                        label: L10n.string("passkeys.nameField", table: .account),
                        placeholder: L10n.string("passkeys.defaultName", table: .account),
                        text: $name
                    ),
                ])
                Button(L10n.string("common.save", table: .account)) { commit(); dismiss() }
                    .buttonStyle(.sessions(.primary))
                Spacer()
            }
            .padding()
            .brandedSheetSurface(brand)
            .navigationTitle(naming.heading)
            .accountInlineTitle()
            // A visible way out: Cancel top leading leaves the name as it was.
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", table: .account)) {
                        committed = true
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .onDisappear { commit() }
    }

    private func commit() {
        guard !committed else { return }
        committed = true
        let name = name
        Task { await naming.commit(name) }
    }
}

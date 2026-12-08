import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// The fields a buyer can keep on their own account — the web's
/// `wellKnownFieldsFor('user')`, which for a person is the social and link
/// fields — with their labels, and the key and value rules the server stores.
enum AccountMetadataCatalog {
    struct Field: Identifiable, Hashable {
        let key: String
        let slug: String
        let platform: String
        var id: String { key }
        /// The localized name, or the slug humanized ("Strava Route") when
        /// there is no translation — never the raw key.
        var label: String {
            let key = "metadata.field.\(slug)"
            let localized = L10n.string(forKey: key, table: .commerce)
            return localized == key ? SocialLinks.defaultLabel(forKey: self.key) : localized
        }
    }

    /// The links a person keeps on their own account: their profiles, not a
    /// business's (a club, a route, a WhatsApp group) or an artist's
    /// listening links. Fields outside it, and custom keys an app wrote,
    /// stay stored but aren't edited here.
    static let personalSlugs: [String] = [
        "instagram", "tiktok", "x", "facebook", "youtube", "mastodon", "bluesky", "threads",
        "website", "strava", "komoot", "alltrails", "garmin",
    ]

    static let accountFields: [Field] = personalSlugs.compactMap { slug in
        fields.first { $0.slug == slug }
    }

    static func isAccountField(_ key: String) -> Bool {
        let normalized = SocialLinks.normalizedKey(key)
        return accountFields.contains { $0.key == normalized }
    }

    /// The stored metadata split for the account editor: the rows it shows,
    /// and the rest, which every save must carry through untouched (a key
    /// with no row is deleted).
    nonisolated static func accountRows(
        stored: [AccountMetadataEntryData]
    ) -> (shown: [AccountProfileModel.MetadataRow], hidden: [AccountProfileModel.MetadataRow]) {
        let all = stored.map { AccountProfileModel.MetadataRow(key: $0.name, value: $0.values.first ?? "") }
        let personal = Set(personalSlugs.map { SocialLinks.namespace + $0 })
        let isShown: (AccountProfileModel.MetadataRow) -> Bool = { personal.contains(SocialLinks.normalizedKey($0.key)) }
        return (all.filter(isShown), all.filter { !isShown($0) })
    }

    /// What Save writes: the shown rows as edited, with the hidden ones
    /// alongside so none of them is deleted.
    nonisolated static func accountWrite(
        stored: [AccountMetadataEntryData],
        shown: [AccountProfileModel.MetadataRow]
    ) -> [UpdateMeMutation.MetadataValueInput] {
        AccountProfileModel.metadataWrite(stored: stored, rows: shown + accountRows(stored: stored).hidden)
    }

    /// Every well-known field a user can carry, in the web catalog's order.
    static let fields: [Field] = SocialLinks.fields.map { field in
        Field(key: SocialLinks.namespace + field.slug, slug: field.slug, platform: field.platform)
    }

    static func field(forKey key: String) -> Field? {
        let normalized = SocialLinks.normalizedKey(key)
        return fields.first { $0.key == normalized }
    }

    /// The web's `SOCIAL_PLACEHOLDER_SAMPLE`: a representative stored value
    /// per platform, linked the real way to hint the shape to type.
    private static let placeholderSamples: [String: String] = [
        "instagram": "username", "tiktok": "username", "x": "username", "facebook": "username",
        "youtube": "handle", "mastodon": "username@mastodon.social", "bluesky": "username.bsky.social",
        "threads": "username", "website": "example.com", "strava": "athletes/12345", "meetup": "your-group",
        "discord": "invite-code", "whatsapp": "invite-code", "komoot": "user/12345",
        "alltrails": "members/username", "garmin": "profile/username",
    ]

    /// `instagram.com/username` for a link field — the web's
    /// `socialValuePlaceholder` — or nil for a custom key.
    static func placeholder(forKey key: String) -> String? {
        guard let field = field(forKey: key),
              let sample = placeholderSamples[field.platform],
              let url = SocialLinks.href(platform: field.platform, value: sample)
        else { return nil }
        return url.absoluteString.replacingOccurrences(of: "^https?://", with: "", options: .regularExpression)
    }

    /// "Instagram", "Strava Route" — or the raw key for a custom field.
    static func label(forKey key: String) -> String {
        field(forKey: key)?.label ?? key
    }

    /// The value as the server stores it: trimmed, and for a link field the
    /// handle, origin or path a pasted URL comes down to (the web's
    /// `normalizeSocialValue`).
    nonisolated static func normalizeValue(_ raw: String, forKey key: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = SocialLinks.normalizedKey(key)
        guard normalized.hasPrefix(SocialLinks.namespace),
              let platform = SocialLinks.fields.first(where: { SocialLinks.namespace + $0.slug == normalized })?.platform
        else { return trimmed }
        return SocialLinks.normalize(platform: platform, trimmed)
    }

    /// The first and last name the server derives from a full name when no
    /// override is set — the web's `personName`: the first word, then the rest.
    nonisolated static func derivedNameParts(_ full: String) -> (first: String, last: String) {
        let tokens = full.split(whereSeparator: \.isWhitespace).map(String.init)
        return (tokens.first ?? "", tokens.dropFirst().joined(separator: " "))
    }
}

/// The links the buyer keeps on their account — the account page's
/// metadata editor on web, limited to a person's own profiles. Each row is a
/// platform and its handle or address; Add link picks the platform; Save
/// writes only what changed and leaves every key it doesn't show alone.
struct AccountMetadataSection: View {
    let model: AccountProfileModel
    let stored: [AccountMetadataEntryData]

    @Environment(\.brandTheme) private var brand
    @Environment(AccountHost.self) private var host
    @State private var rows: [AccountProfileModel.MetadataRow] = []
    @State private var saving = false
    @State private var error: String?
    @State private var adding = false
    @FocusState private var focused: UUID?

    private var isDirty: Bool {
        !AccountMetadataCatalog.accountWrite(stored: stored, shown: rows).isEmpty
    }

    private var remaining: [AccountMetadataCatalog.Field] {
        let used = Set(rows.map { SocialLinks.normalizedKey($0.key) })
        return AccountMetadataCatalog.accountFields.filter { !used.contains($0.key) }
    }

    var body: some View {
        AccountSection(
            L10n.string("metadata.linksHeading", table: .commerce),
            description: error == nil ? L10n.string("metadata.linksDescription", table: .commerce) : nil,
            accessory: {
                // Save trails the heading while there's something to save,
                // so the caption stays right under the card.
                if isDirty || saving {
                    if saving {
                        ProgressView().controlSize(.small)
                    } else {
                        Button(L10n.string("metadata.save", table: .commerce)) {
                            Task { await save() }
                        }
                        .font(SessionsTypography.rowSubtitle.weight(.semibold))
                        .tint(brand.accentTextColor)
                        .transition(.opacity)
                    }
                }
            }
        ) {
            VStack(spacing: 0) {
                ForEach($rows) { $row in
                    rowView($row)
                        .transition(.sessionsCollapse)
                    AccountRowDivider()
                }
                Button {
                    adding = true
                } label: {
                    AccountActionRow(L10n.string("metadata.addLink", table: .commerce), systemImage: "plus")
                }
                .buttonStyle(.plain)
                .disabled(remaining.isEmpty)
            }
            .sessionsCardSurface(padding: 0)
            if let error { SessionsInlineError(error) }
        }
        .sessionsAnimation(value: rows.map(\.id))
        .sessionsAnimation(value: isDirty)
        .sessionsAnimation(value: error)
        .task(id: stored) { seed() }
        .sheet(isPresented: $adding) {
            AddLinkSheet(fields: remaining, origin: host.origin) { field in
                let row = AccountProfileModel.MetadataRow(key: field.key, value: "")
                rows.append(row)
                focused = row.id
            }
            .brandedSheet(brand)
        }
    }

    private func seed() {
        rows = AccountMetadataCatalog.accountRows(stored: stored).shown
        error = nil
    }

    private func rowView(_ row: Binding<AccountProfileModel.MetadataRow>) -> some View {
        let id = row.wrappedValue.id
        let field = AccountMetadataCatalog.field(forKey: row.wrappedValue.key)
        return HStack(spacing: SessionsSpacing.md) {
            SocialGlyph(platform: field?.platform ?? "website", origin: host.origin)
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(AccountMetadataCatalog.label(forKey: row.wrappedValue.key))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
                TextField(
                    AccountMetadataCatalog.placeholder(forKey: row.wrappedValue.key)
                        ?? L10n.string("metadata.valuePlaceholder", table: .commerce),
                    text: row.value
                )
                .font(SessionsTypography.rowTitle)
                .foregroundStyle(brand.surfacePrimaryText)
                .accountNoAutocapitalization()
                .autocorrectionDisabled()
                .focused($focused, equals: id)
                // The field says which link it is; the placeholder only hints.
                .accessibilityLabel(AccountMetadataCatalog.label(forKey: row.wrappedValue.key))
                #if os(iOS)
                .keyboardType(.URL)
                #endif
            }
            Button {
                rows.removeAll { $0.id == id }
            } label: {
                Image(systemName: "minus.circle.fill")
                    .symbolRenderingMode(.palette)
                    .font(.title3)
                    .foregroundStyle(.white, Color.sessionsCriticalText)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.format(
                "metadata.removeNamed", table: .commerce,
                AccountMetadataCatalog.label(forKey: row.wrappedValue.key)
            ))
        }
        .padding(.leading, SessionsSpacing.md)
        .padding(.vertical, SessionsSpacing.xs)
    }

    private func save() async {
        saving = true
        error = nil
        defer { saving = false }
        error = await model.saveMetadata(rows + AccountMetadataCatalog.accountRows(stored: stored).hidden)
    }
}

/// Add link: the platforms not yet on the account, each with its mark.
private struct AddLinkSheet: View {
    let fields: [AccountMetadataCatalog.Field]
    let origin: URL
    let onPick: (AccountMetadataCatalog.Field) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(fields) { field in
                        Button {
                            onPick(field)
                            dismiss()
                        } label: {
                            HStack(spacing: SessionsSpacing.md) {
                                SocialGlyph(platform: field.platform, origin: origin)
                                    .frame(width: 24, height: 24)
                                Text(field.label)
                                    .font(SessionsTypography.rowTitle)
                                    .foregroundStyle(brand.surfacePrimaryText)
                                Spacer()
                            }
                            .padding(SessionsSpacing.md)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if field.id != fields.last?.id { AccountRowDivider() }
                    }
                }
                .sessionsCardSurface(padding: 0)
                .padding()
            }
            .brandedSheetSurface(brand)
            .tint(brand.accentTextColor)
            .navigationTitle(L10n.string("metadata.addLink", table: .commerce))
            .accountInlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", table: .account)) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// A platform's mark: the service's own icon where the web serves one, the
/// bundled vector for the music services, else a matching symbol.
struct SocialGlyph: View {
    let platform: String
    let origin: URL
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        if let name = SocialLinks.bundledIconName(platform: platform) {
            Image.sessionsBrandGlyph(name).resizable().scaledToFit()
        } else if let url = SocialLinks.iconURL(platform: platform, origin: origin, scale: displayScale) {
            AsyncImage(url: url, scale: displayScale) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFit()
                } else if phase.error != nil {
                    symbol
                } else {
                    Color.clear
                }
            }
        } else {
            symbol
        }
    }

    private var symbol: some View {
        Image(systemName: Self.symbolName(platform))
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(.secondary)
    }

    static func symbolName(_ platform: String) -> String {
        switch platform {
        case "website": "globe"
        case "strava": "figure.run"
        case "komoot": "map"
        case "alltrails": "mountain.2"
        case "garmin": "heart.text.square"
        default: "link"
        }
    }
}

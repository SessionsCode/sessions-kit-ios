import PhotosUI
import SwiftUI
import CoreGraphics
#if canImport(UIKit)
import UIKit
#endif
import SessionsDesignSystem
import SessionsModels

/// A player marking themselves out, or a captain marking anyone on the
/// roster. Available or out first; the details of an absence only once it is
/// one — the web's `TeamMemberAvailabilitySheet`.
struct TeamAvailabilitySheet: View {
    let model: TeamModel
    let member: TeamDetail.Member

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @State private var draft: AvailabilityDraft
    @State private var hasReturn: Bool

    init(model: TeamModel, member: TeamDetail.Member) {
        self.model = model
        self.member = member
        let draft = AvailabilityDraft(member.absence)
        _draft = State(initialValue: draft)
        _hasReturn = State(initialValue: draft.expectedReturn != nil)
    }

    private static let reasons = ["injured", "away", "other"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    // An inline menu row (label leading, value trailing), not
                    // a segmented control: each status carries its icon, as on
                    // web's inline select row.
                    Picker(selection: $draft.isOut) {
                        ForEach([false, true], id: \.self) { isOut in
                            Label(Self.statusLabel(isOut: isOut), systemImage: Self.statusIcon(isOut: isOut))
                                .tag(isOut)
                        }
                    } label: {
                        Label {
                            Text(L10n.string("leagues.availability.status", table: .leagues))
                        } icon: {
                            Image(systemName: Self.statusIcon(isOut: draft.isOut))
                        }
                    }
                    .pickerStyle(.menu)
                }

                if draft.isOut {
                    Section {
                        Picker(L10n.string("leagues.availability.reason", table: .leagues), selection: $draft.reason) {
                            Text(L10n.string("leagues.availability.reasonNone", table: .leagues)).tag(String?.none)
                            ForEach(Self.reasons, id: \.self) { reason in
                                Text(Self.reasonLabel(reason)).tag(String?.some(reason))
                            }
                        }
                        // An inline menu row like the status, as on web.
                        .pickerStyle(.menu)
                        Toggle(L10n.string("leagues.availability.expectedBack", table: .leagues), isOn: $hasReturn.animation())
                        if hasReturn {
                            DatePicker(
                                L10n.string("leagues.availability.expectedBack", table: .leagues),
                                selection: Binding(
                                    get: { draft.expectedReturn ?? Calendar.current.startOfDay(for: .now) },
                                    set: { draft.expectedReturn = $0 }
                                ),
                                in: Calendar.current.startOfDay(for: .now)...,
                                displayedComponents: .date
                            )
                            .labelsHidden()
                        }
                    }
                    Section {
                        TextField(L10n.string("leagues.availability.note", table: .leagues), text: $draft.note, axis: .vertical)
                            .lineLimit(2...5)
                    } header: {
                        Text(L10n.string("leagues.availability.note", table: .leagues))
                    } footer: {
                        Text(L10n.string("leagues.availability.noteHelp", table: .leagues))
                    }
                }

                if let error = model.actionError {
                    Section {
                        Label(error, systemImage: "exclamationmark.circle.fill")
                            .foregroundStyle(Color.sessionsCriticalText)
                    }
                }
            }
            .animation(.default, value: draft.isOut)
            .brandedSheetSurface(brand)
            // Headed by the button that opened it; whose, beneath.
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                // The player's photo beside the heading, as web's sheet
                // header draws it, so whose availability it is reads at a
                // glance.
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 8) {
                        Avatar(name: member.name, url: member.photoURL, thumbHash: member.thumbHash, size: 32)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(title)
                                .font(.headline)
                            if !member.isViewer {
                                Text(member.name)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if model.isSaving {
                        ProgressView()
                    } else {
                        Button(L10n.string("common.save")) {
                            var toSave = draft
                            if !hasReturn { toSave.expectedReturn = nil }
                            Task {
                                if await model.setAvailability(member, draft: toSave) { dismiss() }
                            }
                        }
                    }
                }
            }
        }
    }

    private var title: String {
        member.isViewer
            ? L10n.string("leagues.availability.ownAction", table: .leagues)
            : L10n.string("leagues.availability.action", table: .leagues)
    }

    static func statusLabel(isOut: Bool) -> String {
        isOut
            ? L10n.string("leagues.availability.out", table: .leagues)
            : L10n.string("leagues.availability.available", table: .leagues)
    }

    /// The status's glyph — web's `UserCheckIcon` / `UserRemoveIcon`.
    static func statusIcon(isOut: Bool) -> String {
        isOut ? "person.crop.circle.badge.minus" : "person.crop.circle.badge.checkmark"
    }

    static func reasonLabel(_ reason: String) -> String {
        switch reason {
        case "injured": L10n.string("leagues.availability.reason.injured", table: .leagues)
        case "away": L10n.string("leagues.availability.reason.away", table: .leagues)
        default: L10n.string("leagues.availability.reason.other", table: .leagues)
        }
    }
}

/// Hand this teammate one or more of the leagues the viewer captains. With
/// one league it is a confirmation; with several, a choice — a captain
/// stepping back from one season keeps the others.
struct TransferCaptaincySheet: View {
    let model: TeamModel
    let member: TeamDetail.Member
    let leagues: [TeamDetail.CaptainedLeague]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @State private var selected: Set<ID>

    init(model: TeamModel, member: TeamDetail.Member, leagues: [TeamDetail.CaptainedLeague]) {
        self.model = model
        self.member = member
        self.leagues = leagues
        _selected = State(initialValue: Set(leagues.map(\.id)))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(leagues.count == 1
                        ? L10n.format("leagues.handOver.bodyOne %@ %@", table: .leagues, leagues[0].name, member.name)
                        : L10n.format("leagues.handOver.bodyMany %@", table: .leagues, member.name))
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                if leagues.count > 1 {
                    Section {
                        ForEach(leagues) { league in
                            Button {
                                if selected.contains(league.id) {
                                    selected.remove(league.id)
                                } else {
                                    selected.insert(league.id)
                                }
                            } label: {
                                HStack {
                                    Label(league.name, systemImage: "trophy")
                                        .foregroundStyle(brand.surfacePrimaryText)
                                    Spacer()
                                    if selected.contains(league.id) {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(brand.accentTextColor)
                                    }
                                }
                            }
                            .accessibilityAddTraits(selected.contains(league.id) ? .isSelected : [])
                        }
                    }
                }
                if let error = model.actionError {
                    Section {
                        Label(error, systemImage: "exclamationmark.circle.fill")
                            .foregroundStyle(Color.sessionsCriticalText)
                    }
                }
                Section {
                    Button {
                        let chosen = leagues.filter { selected.contains($0.id) }
                        Task {
                            if await model.transferCaptaincy(to: member, leagues: chosen) { dismiss() }
                        }
                    } label: {
                        Text(L10n.string("leagues.handOver.submit", table: .leagues))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.sessions(.primary, isLoading: model.isSaving))
                    .disabled(selected.isEmpty || model.isSaving)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .brandedSheetSurface(brand)
            .navigationTitle(L10n.string("leagues.handOver.heading", table: .leagues))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { dismiss() }
                }
            }
        }
    }
}

/// A captain's update of the team's branding: its icon, its abbreviation and
/// its three colour sets, saved together — they are one design decision. A
/// picked icon uploads straight away (as the web's image well does) but is
/// only attached by Save.
struct TeamBrandingSheet: View {
    let model: TeamModel
    let branding: TeamBranding

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var icon: TeamIconImage?
    @State private var abbreviation: String
    @State private var primary: [String]
    @State private var homeJersey: [String]
    @State private var awayJersey: [String]

    init(model: TeamModel, branding: TeamBranding) {
        self.model = model
        self.branding = branding
        _icon = State(initialValue: branding.icon)
        _abbreviation = State(initialValue: branding.authoredAbbreviation ?? "")
        _primary = State(initialValue: branding.primary)
        _homeJersey = State(initialValue: branding.homeJersey)
        _awayJersey = State(initialValue: branding.awayJersey)
    }

    private var isDirty: Bool {
        icon?.id != branding.icon?.id
            || abbreviation.trimmingCharacters(in: .whitespaces) != (branding.authoredAbbreviation ?? "")
            || primary != branding.primary
            || homeJersey != branding.homeJersey
            || awayJersey != branding.awayJersey
    }

    var body: some View {
        NavigationStack {
            Form {
                iconSection
                Section {
                    TextField(branding.abbreviation, text: $abbreviation)
                        #if os(iOS)
                        .textInputAutocapitalization(.characters)
                        #endif
                        .autocorrectionDisabled()
                } header: {
                    Text(L10n.string("leagues.branding.abbreviation", table: .leagues))
                }
                ColorSetSection(title: L10n.string("leagues.branding.colors", table: .leagues), colors: $primary)
                ColorSetSection(title: L10n.string("leagues.branding.homeJersey", table: .leagues), colors: $homeJersey)
                ColorSetSection(title: L10n.string("leagues.branding.awayJersey", table: .leagues), colors: $awayJersey)
                if let error = model.actionError {
                    Section {
                        Label(error, systemImage: "exclamationmark.circle.fill")
                            .foregroundStyle(Color.sessionsCriticalText)
                    }
                }
            }
            .brandedSheetSurface(brand)
            .navigationTitle(L10n.string("leagues.branding.heading", table: .leagues))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if model.isSaving {
                        ProgressView()
                    } else {
                        Button(L10n.string("common.save")) {
                            Task {
                                if await model.updateBranding(
                                    icon: icon,
                                    abbreviation: abbreviation,
                                    primary: primary,
                                    homeJersey: homeJersey,
                                    awayJersey: awayJersey
                                ) { dismiss() }
                            }
                        }
                        .disabled(!isDirty || model.isUploadingIcon)
                    }
                }
            }
        }
    }

    /// The mark as the team will wear it, with upload / replace / remove —
    /// the web's `TeamIconWell`.
    private var iconSection: some View {
        Section {
            TeamIconWell(
                icon: icon,
                name: abbreviation.nilIfBlank ?? branding.abbreviation,
                isUploading: model.isUploadingIcon,
                isDisabled: model.isSaving,
                onPicked: { data in
                    guard let data else {
                        model.actionError = L10n.string("leagues.branding.iconUploadFailed", table: .leagues)
                        return
                    }
                    if let uploaded = await model.uploadTeamIcon(data) {
                        withAnimation(SessionsMotion.animation(SessionsMotion.swap, reduceMotion: reduceMotion)) { icon = uploaded }
                    }
                },
                onRemove: { withAnimation(SessionsMotion.animation(SessionsMotion.swap, reduceMotion: reduceMotion)) { icon = nil } }
            )
        } header: {
            Text(L10n.string("leagues.branding.icon", table: .leagues))
        }
    }
}

/// A team's icon slot: the mark as it will be drawn — the picture, or the
/// lettering when there is none — beside the system photo picker and, once
/// there is a picture, Remove. `onPicked` gets the picture already squared
/// and compressed for the upload (nil when it couldn't be read).
struct TeamIconWell: View {
    let icon: TeamIconImage?
    let name: String
    let isUploading: Bool
    var isDisabled = false
    let onPicked: @MainActor (Data?) async -> Void
    let onRemove: () -> Void

    @State private var picked: PhotosPickerItem?

    var body: some View {
        HStack(spacing: SessionsSpacing.md) {
            Avatar(name: name, url: icon?.url, thumbHash: icon?.thumbhash, size: 56, rounded: true)
                .overlay {
                    if isUploading { ProgressView() }
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                PhotosPicker(selection: $picked, matching: .images) {
                    Text(icon == nil
                        ? L10n.string("leagues.branding.uploadIcon", table: .leagues)
                        : L10n.string("leagues.branding.replaceIcon", table: .leagues))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .disabled(isUploading || isDisabled)
                .accessibilityValue(isUploading ? L10n.string("leagues.branding.iconUploading", table: .leagues) : "")
                if icon != nil {
                    Button(role: .destructive, action: onRemove) {
                        Text(L10n.string("leagues.branding.removeIcon", table: .leagues))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .disabled(isUploading || isDisabled)
                }
            }
            Spacer(minLength: 0)
        }
        // The progress sits on the (hidden) mark, so say when it starts and lands.
        .onChange(of: isUploading) { _, uploading in
            AccessibilityNotification.Announcement(L10n.string(
                uploading ? "leagues.branding.iconUploading" : "leagues.branding.iconUploaded",
                table: .leagues
            )).post()
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                await onPicked(data.flatMap(TeamIconCrop.squaredForUpload(from:)))
            }
        }
    }
}

/// Fits a picked picture to what the icon slot draws and the upload takes: a
/// centred square, at most 512 px a side, well under the server's 5 MB cap —
/// a PNG when the picture has transparency (most crests do), else a JPEG.
enum TeamIconCrop {
    static let side: CGFloat = 512

    /// The upload's content type, read from the encoded bytes.
    static func contentType(of data: Data) -> String {
        data.starts(with: [0x89, 0x50, 0x4E, 0x47]) ? "image/png" : "image/jpeg"
    }

    static func squaredForUpload(from data: Data) -> Data? {
        #if canImport(UIKit)
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        let shortest = min(image.size.width, image.size.height) * image.scale
        let target = min(side, shortest)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let scale = target / shortest
        let drawn = CGSize(width: image.size.width * image.scale * scale, height: image.size.height * image.scale * scale)
        let hasAlpha: Bool = {
            switch image.cgImage?.alphaInfo {
            case .first?, .last?, .premultipliedFirst?, .premultipliedLast?, .alphaOnly?: true
            default: false
            }
        }()
        format.opaque = !hasAlpha
        let squared = UIGraphicsImageRenderer(size: CGSize(width: target, height: target), format: format).image { _ in
            image.draw(in: CGRect(
                x: (target - drawn.width) / 2,
                y: (target - drawn.height) / 2,
                width: drawn.width,
                height: drawn.height
            ))
        }
        return hasAlpha ? squared.pngData() : squared.jpegData(compressionQuality: 0.85)
        #else
        return nil
        #endif
    }
}

/// One colour set: its swatches in order (the first is dominant), each
/// removable, and a picker to add up to the server's four.
private struct ColorSetSection: View {
    let title: String
    @Binding var colors: [String]

    @State private var adding: Color = .accentColor

    var body: some View {
        Section {
            ForEach(Array(colors.enumerated()), id: \.offset) { index, hex in
                HStack(spacing: SessionsSpacing.md) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color(hex: hex) ?? .clear)
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.sessionsSeparator))
                        .frame(width: 28, height: 28)
                    Text(hex.uppercased())
                        .font(SessionsTypography.rowSubtitle.monospaced())
                    Spacer()
                    Button(role: .destructive) {
                        _ = withAnimation { colors.remove(at: index) }
                    } label: {
                        Image(systemName: "minus.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.sessionsCriticalText)
                    .accessibilityLabel(L10n.format("leagues.branding.removeColor %@", table: .leagues, hex.uppercased()))
                }
            }
            if colors.count < TeamBranding.maxColors {
                ColorPicker(L10n.string("leagues.branding.addColor", table: .leagues), selection: $adding, supportsOpacity: false)
                    .onChange(of: adding) { _, color in
                        guard let hex = color.sessionsHex, !colors.contains(hex) else { return }
                        withAnimation { colors.append(hex) }
                    }
            }
        } header: {
            Text(title)
        }
    }
}

extension Color {
    /// `#rrggbb` in sRGB, for a colour picked in the system picker.
    var sessionsHex: String? {
        let resolved = resolve(in: EnvironmentValues())
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let converted = resolved.cgColor.converted(to: space, intent: .defaultIntent, options: nil),
              let components = converted.components, components.count >= 3
        else { return nil }
        func byte(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(components[0]), byte(components[1]), byte(components[2]))
    }
}

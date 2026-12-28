import SwiftUI
import MapKit
import SessionsDesignSystem
import SessionsModels

// What a press and hold on the booked session page shows: each card's own
// content, larger, on ``SessionsPeekCard`` — the place's map, the door code,
// what paid, the party's room, who leads it, the class's details. One family:
// a picture edge to edge on top (``SessionsPeekMedia``) when the card has
// one, then its words (``SessionsPeekCaption``) at one inset and one type
// scale. A tap on the card still opens what it opened. Android's
// `SessionPeeks.kt` draws the same peeks.

/// The check-in place: its map, large, with the place's name and address.
struct CheckInPlacePeek: View {
    let place: SessionPlace

    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(spacing: 0) {
            if let coordinate = place.coordinate {
                SessionsPeekMedia(height: 220) {
                    Map(initialPosition: .camera(MapCamera(centerCoordinate: coordinate, distance: 1400)), interactionModes: []) {
                        // The brand's pin, as the card under it draws it.
                        Marker(place.name, coordinate: coordinate)
                            .tint(brand.accentTextColor)
                    }
                }
            }
            SessionsPeekCaption(title: place.name, subtitle: place.address?.nilIfBlank)
        }
    }
}

/// The place card's peek, with its ⋯'s items under it (Open in Maps,
/// Google Maps, Copy address) — the card's tap is the first of them.
struct CheckInPlacePeekModifier: ViewModifier {
    let place: SessionPlace

    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        // Only with a map to show larger: otherwise it repeats the card's line.
        content.sessionsPeek(isEnabled: place.coordinate != nil) {
            ForEach(place.fact(openURL: openURL).menu) { item in
                Button(action: item.action) { Label(item.title, systemImage: item.systemImage) }
            }
        } preview: {
            CheckInPlacePeek(place: place)
        }
    }
}

/// The door code at the size it is scanned at, on the card's wash, with
/// what it is and the spot it checks in to under it.
struct CheckInCodePeek: View {
    let model: BookingManagementModel
    let url: URL

    var body: some View {
        VStack(spacing: 0) {
            SessionsPeekMedia {
                CheckInQRCode(url: url, booking: model.booking, size: 232)
                    .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
                    .padding(.vertical, SessionsSpacing.xl)
            }
            SessionsPeekCaption(
                title: L10n.string(model.hasGuestCodes ? "checkIn.headingPlural" : "checkIn.heading"),
                subtitle: spot
            )
        }
    }

    /// "Spot A2", as the stub says it.
    private var spot: String? {
        model.booking?.spotLabel.map { "\(L10n.string(model.spotIsSeat ? "tickets.seat" : "manage.spot")) \($0)" }
    }
}

/// What paid, whole: each method's card large with its full name (the
/// booked card's chip cuts a long pass name short), what it has left and the
/// amount; then the confirmation code large enough to read out.
struct BookedPaymentPeek: View {
    let lines: [BookedPaymentChipLine]
    let code: String?

    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !lines.isEmpty {
                VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                    ForEach(lines) { line in
                        row(line)
                    }
                }
                .padding(SessionsPeekCaption.inset)
                .background(brand.surfacePrimaryText.opacity(0.05))
            }
            if let code {
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    Text(L10n.string("booking.confirmationCode.eyebrow"))
                        .font(SessionsTypography.captionSmall.weight(.semibold))
                        .textCase(.uppercase)
                        .tracking(0.6)
                        .foregroundStyle(brand.surfacePrimaryTextSubdued)
                    Text(code)
                        .font(SessionsTypography.codeDigit)
                        .foregroundStyle(brand.surfacePrimaryText)
                        .speechSpellsOutCharacters()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(SessionsPeekCaption.inset)
            }
        }
    }

    private func row(_ line: BookedPaymentChipLine) -> some View {
        HStack(alignment: .center, spacing: SessionsSpacing.md) {
            tile(line.method)
                .frame(width: 64)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                // A hyphen in a pass's name ("6-Month") never breaks it.
                Text(line.label.replacingOccurrences(of: "-", with: "\u{2011}"))
                    .font(SessionsTypography.rowTitleStrong)
                    .foregroundStyle(brand.surfacePrimaryText)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = line.detail?.nilIfBlank {
                    Text(detail)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(brand.surfacePrimaryTextSubdued)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let amount = line.amount {
                Text(amount)
                    .font(SessionsTypography.rowTitleStrong)
                    .monospacedDigit()
                    .foregroundStyle(brand.surfacePrimaryText)
                    .fixedSize()
            }
        }
    }

    /// The chip's own tiles at the peek's size, in the same proportions.
    @ViewBuilder private func tile(_ method: BookedPaymentChipLine.Method?) -> some View {
        switch method {
        case .pass(let art):
            AppIssuerMiniCard(kind: .pass, size: .large, artURL: art)
        case .membership(let art):
            AppIssuerMiniCard(kind: .membership, size: .large, artURL: art)
        case .card(let cardBrand, let wallet):
            // The chip's mark at the peek's size: the wallet's own mark, or
            // the card as its brand's little card.
            if PaymentWalletMark.hasMark(wallet) {
                PaymentWalletMark(wallet: wallet, width: 64)
            } else {
                SessionsCardBrandTile(brand: cardBrand, width: 64, height: 64 / 1.586)
            }
        case .later:
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(brand.surfacePrimaryText.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .frame(width: 64, height: 40)
        case nil:
            Image(systemName: "receipt")
                .font(.title3)
                .foregroundStyle(brand.accentTextColor)
                .frame(width: 44, height: 44)
                .background(brand.accentTextColor.opacity(0.14), in: Circle())
        }
    }
}

/// The party's room, large: it fills the card edge to edge, upright, with
/// the party's spots lit and the capsule naming their places — whole when the
/// room is the card's shape, its long side cut around the party when it is
/// much wider, so the spots draw large and the card has no empty band.
struct BookedRoomPeek: View {
    let room: BookedPartyRoom

    var body: some View {
        room.preview
            .filling()
            .flush()
            .drawnHeight(height)
    }

    /// The room's own shape at the card's width, kept between a third of a
    /// screen and a square-ish card.
    private var height: CGFloat {
        let aspect = SpotMapPartyPreview.aspect(of: room.room) ?? 0.75
        return min(max(SessionsPeekCard<EmptyView>.width * aspect, 240), 360)
    }
}

/// Who leads it, as the instructor sheet opens (#6805's header): the photo
/// over their name and role, the start of their bio, then their next few
/// sessions on date tiles. The profile loads with the page
/// (``StaffPeekModifier``), so the peek opens already filled.
struct StaffPeek: View {
    let instructors: [SessionDetailContent.Instructor]
    let sessionId: ID
    let timeZone: TimeZone
    let host: VerticalsHost

    @Environment(\.brandTheme) private var brand
    /// The app's language, whatever the phone's region.
    private var locale: Locale { SessionsDateFormat.locale }
    @State private var model: StaffProfileModel?

    private var loaded: StaffProfile? {
        if case .loaded(let profile) = model?.status { profile } else { nil }
    }

    /// The upcoming rows shown, past the session the page is about.
    private static let rows = 3

    var body: some View {
        if let only = instructors.first, instructors.count == 1 {
            single(only)
        } else {
            many
        }
    }

    private func single(_ instructor: SessionDetailContent.Instructor) -> some View {
        let profile = loaded
        let role = SessionStaffRole.label(role: instructor.role, pronouns: instructor.pronouns)
        return VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            SessionsResourceHeader(instructor.name, subtitle: [role, profile?.pronouns?.nilIfBlank].compactMap { $0 }.joined(separator: " · ")) {
                Avatar(name: instructor.name, url: instructor.photoURL, thumbHash: instructor.photoThumbHash, size: 72)
            }
            if let bio = profile?.bio?.nilIfBlank {
                Text(bio)
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(brand.surfacePrimaryText)
                    .lineLimit(2)
            } else if profile == nil {
                // The bio's two lines held while the profile is read, so the
                // card doesn't grow under the hold when it lands.
                SkeletonText(characters: 40, font: SessionsTypography.rowSubtitle, lines: 2)
            }
            upcoming(profile)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(SessionsPeekCaption.inset)
        .task {
            let model = model ?? StaffProfileModel(host: host, sessionId: sessionId, staffId: instructor.id)
            self.model = model
            if case .loaded = model.status {} else { await model.load() }
        }
    }

    /// Their next sessions after this one, or the rows' placeholders while
    /// the profile is still on its way: the card never grows under the hold.
    @ViewBuilder private func upcoming(_ profile: StaffProfile?) -> some View {
        let sessions = profile.map { Array($0.upcomingSessions.filter { $0.id != sessionId }.prefix(Self.rows)) }
        if sessions?.isEmpty != true {
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                Text(L10n.string("staff.upcoming"))
                    .font(SessionsTypography.captionSmall.weight(.semibold))
                    .textCase(.uppercase)
                    .tracking(0.6)
                    .foregroundStyle(brand.surfacePrimaryTextSubdued)
                VStack(spacing: 0) {
                    if let sessions {
                        ForEach(Array(sessions.enumerated()), id: \.element.id) { index, row in
                            upcomingRow(row)
                            if index < sessions.count - 1 { divider }
                        }
                    } else {
                        ForEach(0..<Self.rows, id: \.self) { index in
                            upcomingRow(nil)
                            if index < Self.rows - 1 { divider }
                        }
                    }
                }
                .background(brand.surfacePrimaryText.opacity(0.05), in: RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous))
            }
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(brand.surfacePrimaryText.opacity(0.1))
            .frame(height: 1 / 3)
            .padding(.leading, SessionsSpacing.md + StaffDateTile.width + SessionsSpacing.md)
    }

    private func upcomingRow(_ row: StaffUpcomingSession?) -> some View {
        HStack(spacing: SessionsSpacing.md) {
            StaffDateTile(date: row?.startAt, timeZone: timeZone)
            VStack(alignment: .leading, spacing: 2) {
                if let row {
                    Text(row.title)
                        .font(SessionsTypography.rowTitle)
                        .foregroundStyle(brand.surfacePrimaryText)
                        .lineLimit(1)
                    Text(SessionFact.timeRange(start: row.startAt, end: row.endAt, timeZone: timeZone, locale: locale))
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(brand.surfacePrimaryTextSubdued)
                        .lineLimit(1)
                } else {
                    SkeletonText(characters: 16, font: SessionsTypography.rowTitle)
                    SkeletonText(characters: 12, font: SessionsTypography.rowSubtitle)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, SessionsSpacing.md)
        .padding(.vertical, SessionsSpacing.sm)
    }

    /// Several people: a row each, face, name and role.
    private var many: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            ForEach(instructors) { instructor in
                HStack(spacing: SessionsSpacing.md) {
                    Avatar(name: instructor.name, url: instructor.photoURL, thumbHash: instructor.photoThumbHash, size: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(instructor.name)
                            .font(SessionsTypography.sectionTitle)
                            .foregroundStyle(brand.surfacePrimaryText)
                        if let role = SessionStaffRole.label(role: instructor.role, pronouns: instructor.pronouns) {
                            Text(role)
                                .font(SessionsTypography.rowSubtitle)
                                .foregroundStyle(brand.surfacePrimaryTextSubdued)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(SessionsPeekCaption.inset)
    }
}

/// The staff chip's (and a More from row's) peek: ``StaffPeek``, with the
/// tap's own action under it, and the profile it shows read as the page
/// appears, so holding the chip opens on the whole card at once.
struct StaffPeekModifier: ViewModifier {
    let instructors: [SessionDetailContent.Instructor]
    let sessionId: ID
    let timeZone: TimeZone
    let isEnabled: Bool
    let onOpen: (SessionDetailContent.Instructor) -> Void

    @Environment(VerticalsHost.self) private var host

    func body(content: Content) -> some View {
        content
            .sessionsPeek(isEnabled: isEnabled) {
                ForEach(instructors) { instructor in
                    Button { onOpen(instructor) } label: {
                        Label(String(format: L10n.string("sessionDetail.moreFrom %@"), instructor.name), systemImage: "person.crop.circle")
                    }
                }
            } preview: {
                StaffPeek(instructors: instructors, sessionId: sessionId, timeZone: timeZone, host: host)
            }
            .task(id: isEnabled ? sessionId : nil) {
                guard isEnabled, let first = instructors.first else { return }
                await StaffProfileModel(host: host, sessionId: sessionId, staffId: first.id).load()
            }
    }
}

/// The class itself, as About this class opens it: its photo across the
/// top, its title and when, and the description's opening lines. No label:
/// the photo and the title say what it is.
struct SessionAboutPeek: View {
    let title: String
    let when: String?
    let description: String?
    let coverURL: URL?
    let coverThumbHash: String?

    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let coverURL {
                SessionsPeekMedia(height: 176) {
                    SessionCoverArt(BookingRowCard.Cover(url: coverURL, thumbHash: coverThumbHash), pointSize: 480)
                        .frame(width: SessionsPeekCard<EmptyView>.width, height: 176)
                        .clipped()
                }
            }
            SessionsPeekCaption(title: title, subtitle: when) {
                if let description = description?.nilIfBlank {
                    Text(description)
                        .font(SessionsTypography.body)
                        .foregroundStyle(brand.surfacePrimaryText)
                        .lineLimit(5)
                        .padding(.top, SessionsSpacing.sm)
                }
            }
        }
    }
}

import SwiftUI
import SessionsDesignSystem
import SessionsModels
import SessionsLiveSurfaces

// The web session sheet's "See more" as an iPhone detail sheet: the
// class whole — its cover, the full date over start–end and length, the
// whole description, every detail row, and the lineup as its own section —
// presented over the page with large detents, never a page pushed in place.

/// What the details sheet holds that the page doesn't — "Lineup · Trailer" —
/// for the See more row's subtitle. Empty when it would only repeat the page.
enum SessionDetailsSheetParts {
    static func parts(_ content: SessionDetailContent) -> [String] {
        var parts: [String] = []
        // The web's See more names the business's apps first: "Music".
        if content.playlist != nil {
            parts.append(L10n.string("sessionDetail.seeMoreParts.music"))
        }
        if let lineup = content.lineup, !lineup.sets.isEmpty {
            parts.append(L10n.string("sessionDetail.seeMoreParts.lineup"))
        }
        parts.append(L10n.string("sessionDetail.seeMoreParts.details"))
        return parts
    }

    /// Whether the sheet holds anything the page doesn't already draw: the
    /// lineup, the catalog fields and the playlist, which only the sheet
    /// carries.
    static func hasMore(_ content: SessionDetailContent) -> Bool {
        (content.lineup.map { !$0.sets.isEmpty } ?? false) || !content.metadata.isEmpty || content.playlist != nil
    }
}

/// The class's full details, over the page: what "See more" and "About this
/// class" open. It is the page's card opened up — the same full-bleed photo,
/// the business's mark, the title with its day and leader, the same floating
/// header once that heading has scrolled away, in the business's colours —
/// then everything the page leaves out: the whole description, every detail
/// row, the catalog fields, the trailer and the lineup.
struct SessionDetailsSheet: View {
    let content: SessionDetailContent
    let facts: [SessionFact]
    /// The business the session is at: its mark leads the heading.
    var business: BookingRowCard.Business? = nil
    /// The staff chip: the sheet closes and their profile opens.
    var onOpenStaff: () -> Void = {}

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    /// The heading is on screen; once it has gone, the floating header names
    /// the session.
    @State private var headingVisible = true
    @State private var alertOffer = SessionAlertOffer()

    /// The page's own band: a class's photo, a show's one-sheet whole in
    /// front of its photo blurred (``CoverBandArt``).
    private var bandArt: CoverBandArt? {
        content.bandArt(against: host.webOrigin)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                if let bandArt {
                    // Crisp as it scrolls, as the card's photo is.
                    SessionPhotoCover(
                        art: bandArt,
                        mark: SessionBandMark(business: business, poster: bandArt.posterMark, headingBarBottom: SessionFloatingHeader.height)
                    )
                        .padding(.horizontal, -SessionsSpacing.lg)
                }
                SessionDetailHeading(
                    content: content,
                    business: business,
                    overPhoto: bandArt != nil,
                    headingBarBottom: SessionFloatingHeader.height,
                    onOpenStaff: onOpenStaff,
                    onVisibilityChange: { headingVisible = $0 }
                )
                if let description = content.description, !description.isEmpty {
                    Text(description)
                        .font(SessionsTypography.rowSubtitle)
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if !facts.isEmpty {
                    SessionFactList(facts: facts)
                }
                if !content.metadata.isEmpty {
                    MetadataTiles(tiles: content.metadata)
                }
                // The business's apps' rows, in a group of their own after
                // the details, as the web's See more draws them.
                if let playlist = content.playlist {
                    SessionPlaylistRow(sessionID: content.id, playlist: playlist)
                }
                AdmissionAgeFact(content.admissionAge)
                if let trailer = content.trailer {
                    TrailerTile(link: trailer)
                }
                if let lineup = content.lineup, !lineup.sets.isEmpty {
                    LineupSection(lineup: lineup, origin: host.webOrigin)
                }
            }
            .padding(.horizontal, SessionsSpacing.lg)
            .padding(.bottom, SessionsSpacing.xl)
            // A photo runs to the sheet's top edge, under the grabber;
            // without one the heading clears the close button.
            .padding(.top, bandArt == nil ? SessionFloatingHeader.height + SessionsSpacing.sm : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollEdgeEffectHidden(true, for: .top)
        .background(brand.surfaceSecondaryBackground)
        .overlay(alignment: .top) {
            // Drawn over the page, read first: close before the photo and words.
            Group {
            if headingVisible {
                // At rest, the page's close: the same glass circle the
                // header keeps, in the same place.
                // and the ⋯ menu ("Notify me about new sessions") trailing.
                HStack {
                    SessionHeaderButton(SessionsCloseButton.label, systemImage: "xmark") { dismiss() }
                    Spacer(minLength: 0)
                    SessionMoreMenu(onShare: nil)
                }
                    .padding(.horizontal, SessionsSpacing.lg)
                    .padding(.top, SessionFloatingHeader.rowTop)
            } else {
                SessionFloatingHeader(
                    topInset: 0,
                    businessName: business?.name,
                    iconURL: business?.iconURL,
                    title: content.title,
                    when: headerWhen,
                    onShare: nil,
                    onClose: { dismiss() }
                )
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
            }
            .accessibilitySortPriority(1)
        }
        .sessionsAnimation(.smooth(duration: 0.3), value: headingVisible)
        // Its own alert model: the page's can't present over this sheet.
        .sessionAvailabilityAlert(sessionId: content.isPreview ? nil : content.id, offer: alertOffer)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(brand.surfaceSecondaryBackground)
        .tint(brand.accentTextColor)
    }

    /// "Thu, Dec 10 · 7:00 PM", on the business's clock: the header's
    /// second line once the heading has gone.
    private var headerWhen: String? {
        guard let start = content.startAt else { return content.eventDateLine }
        if let line = content.eventDateLine { return line }
        let zone = content.timeZone ?? .autoupdatingCurrent
        return "\(SessionsDateFormat.shortDay(start, timeZone: zone)) · \(SessionsDateFormat.time(start, timeZone: zone))"
    }
}

extension SessionFact {
    /// "12:00 – 12:50 PM"; across midnight, each end's own time ("10:00 PM –
    /// 6:00 AM"), never the dates an interval style adds when the day
    /// changes. A start with no end, or one a day or more on, is the start.
    static func timeRange(start: Date, end: Date?, timeZone: TimeZone, locale: Locale) -> String {
        // The platform's one formatter for a session's times.
        SessionsDateFormat.timeRange(start: start, end: end, timeZone: timeZone, locale: locale)
    }

    /// The booked page's About line: start to end and how long, "10:00 PM –
    /// 6:00 AM · 8 hours". Nil for a session with no start, or one running a
    /// day or more (its heading says its dates).
    static func timeLine(start: Date?, end: Date?, timeZone: TimeZone? = nil) -> String? {
        guard let start else { return nil }
        if let end, end.timeIntervalSince(start) >= 24 * 60 * 60 { return nil }
        let locale = SessionsDateFormat.locale
        let range = timeRange(start: start, end: end, timeZone: timeZone ?? .autoupdatingCurrent, locale: locale)
        return [range, durationText(start: start, end: end, locale: locale)].compactMap { $0 }.joined(separator: " · ")
    }

    /// The time row: "12:00 – 12:50 PM" over "50 minutes" — the heading above
    /// already says the day. A start with no end is the start alone.
    static func time(start: Date?, end: Date?, timeZone: TimeZone? = nil) -> SessionFact? {
        guard let start else { return nil }
        let locale = SessionsDateFormat.locale
        let zone = timeZone ?? .autoupdatingCurrent
        let title = timeRange(start: start, end: end, timeZone: zone, locale: locale)
        return SessionFact(
            id: "time",
            systemImage: "clock",
            title: Text(title),
            subtitle: durationText(start: start, end: end, locale: locale)
        )
    }
}

extension BookingSummaryCard where Trailing == EmptyView {
    /// The card for a session being booked, at the top of "Your booking"
    /// and of Update booking: a show's poster (else the business's mark),
    /// or a class's staff.
    init(detail: BookableSession, posterURL: URL?) {
        self.init(detail: detail, posterURL: posterURL) { EmptyView() }
    }
}

extension BookingSummaryCard {
    /// The session's card with something trailing it: "Your booking"'s
    /// chevron back to the session beneath.
    init(detail: BookableSession, posterURL: URL?, @ViewBuilder trailing: () -> Trailing) {
        let names = detail.staff.map(\.name)
        let with = names.isEmpty ? nil : String(
            format: L10n.string("session.summaryWith %@"),
            L10n.names(names)
        )
        let parts = [detail.locationName?.nilIfBlank, with].compactMap { $0 }
        self.init(
            title: detail.title,
            // The day the short way, "jeu. 24 déc. · 12 h 00 – 12 h 50", as
            // the web's and Android's summary cards write it: the card's line
            // has the time to say too.
            when: detail.eventDateLine ?? [
                SessionsDateFormat.shortDay(detail.startAt, timeZone: detail.timeZone),
                SessionFact.timeRange(start: detail.startAt, end: detail.endAt, timeZone: detail.timeZone, locale: SessionsDateFormat.locale),
            ].joined(separator: " · "),
            detail: parts.isEmpty ? nil : parts.joined(separator: " · "),
            // A show is the business's own: its poster leads, else the
            // business's mark — never the host's face. A class leads with
            // who runs it.
            staff: detail.isPerformance ? [] : detail.staff.enumerated().map { index, person in
                BookingFace(id: "staff-\(index)", name: person.name, url: person.imageURL)
            },
            posterURL: detail.isPerformance ? posterURL : nil,
            businessMark: BookingFace(id: "business", name: detail.businessName, url: detail.businessIconURL),
            trailing: trailing
        )
    }
}

extension SessionBookingModel {
    /// What the places come to, as the bar says it: in credits when a pass or
    /// membership covers them — "2 credits", "Included" on an unlimited
    /// pass or membership, "1 credit + $4.52" when a fee or tax is still charged —
    /// and never a dollar figure for places a pass paid for. Nil when no pass
    /// is spent: the money total stands.
    func creditTotal(money: (Int) -> String) -> String? {
        guard let id = spendingCreditId,
              let option = creditOptions.first(where: { $0.id == id }) else { return nil }
        let covered = option.creditsRemaining == nil
            ? L10n.string("booking.creditTotal.included")
            : L10n.string("booking.creditCount \(option.credits(for: placesCount))")
        guard amountDue > 0 else { return covered }
        return L10n.format("booking.creditTotal.plusMoney %@ %@", covered, money(amountDue))
    }

    /// Pay's label on the checkout bar: its verb, and the amount after a
    /// hairline — the one place a checkout says what it charges, since the
    /// bar's header never repeats it. Money due reads "Pay | $16.95";
    /// places a pass or membership covers, "Book | 1 credit" (or "Book | 1
    /// credit + $3.00" with a fee or tax still charged). A free order, or one
    /// a gift card pays in full, reads "Book" with no amount, as does the
    /// waitlist's Join.
    func payButtonLabel(money: (Int) -> String) -> PayButtonLabel {
        if joinsWaitlist { return PayButtonLabel(verb: L10n.string("session.waitlist.join"), amount: nil) }
        // A seated class books; only a performance buys tickets.
        let book = detail?.saysTicketsForPlaces == true ? L10n.string("showtimes.buy") : L10n.string("booking.book")
        if let credits = creditTotal(money: money) { return PayButtonLabel(verb: book, amount: credits) }
        if giftCardPaysInFull || amountDue <= 0 { return PayButtonLabel(verb: book, amount: nil) }
        return PayButtonLabel(verb: L10n.string("checkout.pay", table: .products), amount: money(amountDue))
    }
}

/// What a checkout's Pay says: "Pay | $16.95", "Book | 1 credit", or the
/// verb alone ("Book") when nothing is charged.
struct PayButtonLabel: Equatable {
    let verb: String
    let amount: String?

    /// The whole label as VoiceOver says it: "Pay, $16.95".
    var spoken: String { [verb, amount].compactMap { $0 }.joined(separator: ", ") }
}

extension SessionBookingModel {
    /// The booking just made, as the Live Activity and the next-booking
    /// widget draw it. Nil until there is a session to describe.
    var nextBooking: NextBooking? {
        guard let detail else { return nil }
        return NextBooking(
            sessionId: sessionId.rawValue,
            title: detail.title,
            businessName: detail.businessName,
            businessHandle: detail.businessHandle,
            placeName: detail.locationName?.nilIfBlank,
            address: detail.locationAddress,
            startAt: detail.startAt,
            endAt: detail.endAt,
            spots: bookedSeatLabels.sorted { $0.localizedStandardCompare($1) == .orderedAscending },
            places: max(1, bookedAdmissions),
            seats: detail.isTicketed && !bookedSeatLabels.isEmpty,
            ticketed: detail.isTicketed || detail.isPerformance,
            confirmationCode: confirmationCode,
            bookedAt: .now
        )
    }
}

/// The booked view's map card under its earlier name: the design system's
/// `SpotMapPartyPreview` for the booking just made, with `faces` in the
/// capsule on the corner away from the party's spots. The booked sheet itself
/// draws `model.justBookedRoom?.preview`, whose capsule also says the places.
struct BookedMapCard<Faces: View>: View {
    let model: SessionBookingModel
    @ViewBuilder let faces: Faces

    static var height: CGFloat { SpotMapPartyPreview.height }

    var body: some View {
        if let room = model.justBookedRoom {
            room.preview.capsule { faces }
        }
    }
}


extension SessionsDesignSystem.BookingSummaryCard where Trailing == EmptyView {
    /// The booked map card's initializer: the place line as `place`, the staff as
    /// `BookingInstructor`s, the business by name and icon.
    init(
        title: String,
        when: String,
        place: String?,
        staff: [BookingInstructor] = [],
        posterURL: URL? = nil,
        businessName: String,
        businessIconURL: URL? = nil
    ) {
        self.init(
            title: title,
            when: when,
            detail: place,
            staff: staff.enumerated().map { BookingFace(id: "staff-\($0.offset)", name: $0.element.name, url: $0.element.imageURL) },
            posterURL: posterURL,
            businessMark: BookingFace(id: "business", name: businessName, url: businessIconURL)
        )
    }
}

/// The activity's catalog fields as labelled tiles, two to a row — the web
/// See more's `MetadataDisplay appearance="tiles"`.
struct MetadataTiles: View {
    let tiles: [SessionDetailContent.MetadataTile]

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: SessionsSpacing.sm), GridItem(.flexible(), spacing: SessionsSpacing.sm)], spacing: SessionsSpacing.sm) {
            ForEach(tiles) { tile in
                VStack(alignment: .leading, spacing: 2) {
                    Text(tile.name)
                        .font(SessionsTypography.captionSmall.weight(.semibold))
                        .textCase(.uppercase)
                        .foregroundStyle(Color.sessionsSubduedText)
                    Text(tile.value)
                        .font(SessionsTypography.rowTitle)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .topLeading)
                .padding(SessionsSpacing.md)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

extension SessionDetailContent {
    /// The session on the device's clock, as every session time reads
    /// (#4086), with its catalog fields.
    public func withCatalog(metadata: [MetadataTile]) -> SessionDetailContent {
        var content = self
        content.timeZone = .autoupdatingCurrent
        content.metadata = metadata
        return content
    }

    /// The same content with the Music app's playlist, for its row in the
    /// details sheet.
    public func withPlaylist(_ playlist: Playlist?) -> SessionDetailContent {
        var content = self
        content.playlist = playlist
        return content
    }
}

/// The session's playlist, as the web's Music row draws it: the service's
/// mark, the playlist's name over the service, and out to the service's own
/// app on a tap. The name is looked up on the service, so it arrives on its
/// own after the row: a skeleton until then, and "Playlist" when the lookup
/// finds none or takes too long — the row never waits on it.
struct SessionPlaylistRow: View {
    let sessionID: ID
    let playlist: SessionDetailContent.Playlist

    @Environment(VerticalsHost.self) private var host
    @Environment(\.openURL) private var openURL
    @State private var name: String?
    @State private var settled = false

    /// How long the row waits for the name before it says "Playlist".
    private static let nameTimeout: Duration = .seconds(6)

    var body: some View {
        var fact = SessionFact(
            id: "playlist",
            systemImage: "music.note",
            title: Text(name ?? L10n.string(settled ? "sessionDetail.playlist" : "sessionDetail.playlistLoading")),
            subtitle: playlist.service.name,
            action: { openURL(playlist.url) },
            titleIsPlaceholder: !settled
        )
        fact.leading = AnyView(MusicServiceMark(service: playlist.service, size: 24))
        return SessionFactList(facts: [fact])
            .task(id: playlist) { await loadName() }
    }

    private func loadName() async {
        let client = host.client
        let query = SessionPlaylistNameQuery(variables: .init(id: sessionID))
        let found: String? = await withTaskGroup(of: String?.self) { group in
            group.addTask { try? await client.run(query).session?.playlist?.name }
            group.addTask {
                try? await Task.sleep(for: Self.nameTimeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard !Task.isCancelled else { return }
        name = found.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        settled = true
    }
}

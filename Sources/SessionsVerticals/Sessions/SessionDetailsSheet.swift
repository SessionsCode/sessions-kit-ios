import SwiftUI
import SessionsDesignSystem
import SessionsModels
import SessionsLiveSurfaces

// The web session sheet's "See more" as an iPhone detail sheet: the
// class whole — its cover, the full date over start–end and length, the
// whole description, every detail row, and the lineup as its own section —
// presented over the page with large detents, never a page pushed in place.

/// The instructors as compact two-line chips under the title: the photo, the
/// name, and under it their pronouns and role. One horizontal row that
/// scrolls past what fits, rather than a list row per person.
struct SessionStaffChips: View {
    let instructors: [SessionDetailContent.Instructor]
    let onOpen: (SessionDetailContent.Instructor) -> Void

    /// A role draws under a name only when the instructors' roles differ —
    /// two instructors who are both "Instructor" don't need it said twice.
    private var showsRoles: Bool {
        Set(instructors.map { $0.role ?? "" }).count > 1 || instructors.count == 1
    }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: SessionsSpacing.sm) {
                ForEach(instructors) { instructor in
                    SessionStaffChip(
                        instructor: instructor,
                        role: showsRoles
                            ? SessionStaffRole.label(role: instructor.role, pronouns: instructor.pronouns)
                            : nil
                    ) { onOpen(instructor) }
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
        .scrollClipDisabled()
    }
}

private struct SessionStaffChip: View {
    let instructor: SessionDetailContent.Instructor
    let role: String?
    let onOpen: () -> Void

    @Environment(\.brandTheme) private var brand

    private var subtitle: String? {
        let parts = [instructor.pronouns, role].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: SessionsSpacing.sm) {
                Avatar(
                    name: instructor.name,
                    url: instructor.photoURL,
                    thumbHash: instructor.photoThumbHash,
                    size: 32
                )
                VStack(alignment: .leading, spacing: 0) {
                    Text(instructor.name)
                        .font(SessionsTypography.rowSubtitle.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    // Always two lines tall, so a chip with no pronouns sits
                    // level with one that has them.
                    Text(subtitle ?? " ")
                        .font(SessionsTypography.captionSmall)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .lineLimit(1)
                }
            }
            .padding(.leading, 4)
            .padding(.trailing, SessionsSpacing.md)
            .padding(.vertical, 4)
            .frame(minHeight: 44)
            .background(Capsule().fill(Color.primary.opacity(0.06)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([instructor.name] + [subtitle].compactMap { $0 }).joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(Text(L10n.string("sessionDetail.staffChip.hint")))
    }
}

/// What the details sheet holds that the page doesn't — "Lineup · Trailer" —
/// for the See more row's subtitle. Empty when it would only repeat the page.
enum SessionDetailsSheetParts {
    static func parts(_ content: SessionDetailContent) -> [String] {
        var parts: [String] = []
        if let lineup = content.lineup, !lineup.sets.isEmpty {
            parts.append(L10n.string("sessionDetail.seeMoreParts.lineup"))
        }
        parts.append(L10n.string("sessionDetail.seeMoreParts.details"))
        return parts
    }

    /// Whether the sheet holds anything the page doesn't already draw: today
    /// that is the lineup, which only the sheet carries.
    static func hasMore(_ content: SessionDetailContent) -> Bool {
        (content.lineup.map { !$0.sets.isEmpty } ?? false) || !content.metadata.isEmpty
    }
}

/// The class's full details, over the page: what "See more" and "About this
/// class" open.
struct SessionDetailsSheet: View {
    let content: SessionDetailContent
    let facts: [SessionFact]

    @Environment(VerticalsHost.self) private var host
    @Environment(\.dismiss) private var dismiss

    private var coverURL: URL? {
        content.isLeagueFixture ? nil : content.coverImageURL?.resolvingAsset(against: host.webOrigin)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                    if let coverURL {
                        SessionPhotoCover(
                            url: coverURL,
                            thumbHash: content.coverThumbHash,
                            title: nil,
                            dateLine: nil,
                            showsWhole: content.eventDateLine != nil
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                        Text(content.title)
                            .font(SessionsTypography.heroTitle)
                            .accessibilityAddTraits(.isHeader)
                        if let startAt = content.startAt {
                            Text(content.eventDateLine ?? startAt.formatted(.dateTime.weekday(.wide).month(.wide).day().year()))
                                .font(SessionsTypography.rowSubtitle)
                                .foregroundStyle(Color.sessionsSubduedText)
                        }
                    }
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
                    AdmissionAgeFact(content.admissionAge)
                    if let trailer = content.trailer {
                        TrailerTile(link: trailer)
                    }
                    if let lineup = content.lineup, !lineup.sets.isEmpty {
                        LineupSection(lineup: lineup, origin: host.webOrigin)
                    }
                }
                .padding(SessionsSpacing.lg)
            }
            .navigationTitle(L10n.string("sessionDetail.detailsTitle"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                SessionsCloseToolbarItem { dismiss() }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

extension SessionFact {
    /// "12:00 – 12:50 PM"; across midnight, each end's own time ("10:00 PM –
    /// 6:00 AM"), never the dates an interval style adds when the day
    /// changes. A start with no end, or one a day or more on, is the start.
    static func timeRange(start: Date, end: Date?, timeZone: TimeZone, locale: Locale) -> String {
        let time = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone)
        guard let end, end > start, end.timeIntervalSince(start) < 24 * 60 * 60 else {
            return start.formatted(time)
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        if calendar.isDate(start, inSameDayAs: end) {
            return (start..<end).formatted(Date.IntervalFormatStyle(locale: locale, timeZone: timeZone).hour().minute())
        }
        return "\(start.formatted(time)) – \(end.formatted(time))"
    }

    /// The booked page's About line: start to end and how long, "10:00 PM –
    /// 6:00 AM · 8 hours". Nil for a session with no start, or one running a
    /// day or more (its heading says its dates).
    static func timeLine(start: Date?, end: Date?, timeZone: TimeZone? = nil) -> String? {
        guard let start else { return nil }
        if let end, end.timeIntervalSince(start) >= 24 * 60 * 60 { return nil }
        let locale = Locale(identifier: Bundle.module.preferredLocalizations.first ?? "en")
        let range = timeRange(start: start, end: end, timeZone: timeZone ?? .autoupdatingCurrent, locale: locale)
        return [range, durationText(start: start, end: end, locale: locale)].compactMap { $0 }.joined(separator: " · ")
    }

    /// The time row: "12:00 – 12:50 PM" over "50 minutes" — the heading above
    /// already says the day. A start with no end is the start alone.
    static func time(start: Date?, end: Date?, timeZone: TimeZone? = nil) -> SessionFact? {
        guard let start else { return nil }
        let locale = Locale(identifier: Bundle.module.preferredLocalizations.first ?? "en")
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
            names.formatted(.list(type: .and))
        )
        let parts = [detail.locationName?.nilIfBlank, with].compactMap { $0 }
        self.init(
            title: detail.title,
            when: detail.eventDateLine ?? BookableSession.bookingSubheading(
                startAt: detail.startAt,
                endAt: detail.endAt,
                locationName: nil,
                timeZone: detail.timeZone
            ),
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
    /// The session with the business's clock and its catalog fields.
    public func withBusinessClock(_ timeZoneIdentifier: String?, metadata: [MetadataTile]) -> SessionDetailContent {
        var content = self
        content.timeZone = timeZoneIdentifier.flatMap(TimeZone.init(identifier:))
        content.metadata = metadata
        return content
    }
}

import Foundation

/// What a session's link card draws: the card a shared session unfurls as in
/// a messaging app, which the Share sheet draws live in its bubble
/// (``SessionsLinkCard``). A port of the web's `SessionCardData`
/// (`packages/core/link-preview-card.ts`), already resolved: which artwork,
/// the date, time and venue lines, and the staff in name order. Build one
/// with ``session(theming:businessName:handle:iconURL:title:startAt:endAt:timeZone:locale:location:instructors:poster:cover:)``,
/// which makes the og-image worker's own choices.
public struct SessionsLinkCardContent: Sendable, Hashable {
    /// A staff member on the card's instructor row.
    public struct Instructor: Sendable, Hashable {
        public var name: String
        public var avatarURL: URL?
        public var initial: String

        public init(name: String, avatarURL: URL?) {
            self.name = name
            self.avatarURL = avatarURL
            self.initial = SessionsLinkCardLayout.initial(name)
        }
    }

    /// The artwork the card wears: never both.
    public enum Art: Sendable, Hashable {
        /// Portrait key art, shown whole at its fitted size beside the copy,
        /// over a blurred wash of itself.
        case poster(URL, width: Int, height: Int)
        /// A landscape photo that bleeds edge to edge under a scrim.
        case cover(URL)
    }

    /// An image the server described: where it is and its size.
    public struct Image: Sendable, Hashable {
        public var url: URL
        public var width: Int
        public var height: Int

        public init(url: URL, width: Int, height: Int) {
            self.url = url
            self.width = width
            self.height = height
        }
    }

    /// A venue: its name, then its city and region.
    public struct Location: Sendable, Hashable {
        public var name: String?
        public var city: String?
        public var region: String?

        public init(name: String?, city: String?, region: String?) {
            self.name = name
            self.city = city
            self.region = region
        }
    }

    /// The business's brand tokens (`BusinessBrand.theming`, every
    /// `--sessions-*` value the og-image worker themes the card with): its
    /// surface, accent and accent-on, gradient, secondary surface, card
    /// radius and heading weight. Anything missing falls back to the brand
    /// theme the card is drawn in.
    public var theming: [String: String]
    public var iconURL: URL?
    public var businessName: String
    public var initial: String
    public var title: String
    public var dateLine: String
    public var timeLine: String
    public var locationLine: String
    public var instructors: [Instructor]
    /// The business's own locale, which the instructor sentence is in.
    public var locale: String
    public var handle: String?
    public var art: Art?

    public init(
        theming: [String: String], iconURL: URL?, businessName: String, title: String,
        dateLine: String, timeLine: String, locationLine: String,
        instructors: [Instructor], locale: String, handle: String?, art: Art?
    ) {
        self.theming = theming
        self.iconURL = iconURL
        self.businessName = businessName
        self.initial = SessionsLinkCardLayout.initial(businessName)
        self.title = title
        self.dateLine = dateLine
        self.timeLine = timeLine
        self.locationLine = locationLine
        self.instructors = instructors
        self.locale = locale
        self.handle = handle
        self.art = art
    }

    /// A session's card from what a client loaded, making the og-image
    /// worker's choices (the web's `sessionCardData`): portrait key art if
    /// there is any, else a landscape cover, else none; the lines in the
    /// business's own locale and time zone; the staff in name order.
    public static func session(
        theming: [String: String],
        businessName: String,
        handle: String?,
        iconURL: URL?,
        title: String,
        startAt: Date?,
        endAt: Date?,
        timeZone: TimeZone,
        locale: String,
        location: Location?,
        instructors: [(name: String, avatarURL: URL?)],
        poster: Image?,
        cover: Image?
    ) -> SessionsLinkCardContent {
        let lines = SessionsLinkCardLayout.lines(
            startAt: startAt, endAt: endAt, timeZone: timeZone, locale: locale, location: location)
        let art: Art? = switch SessionsLinkCardLayout.art(
            poster: poster.map { (width: $0.width, height: $0.height) },
            cover: cover.map { (width: $0.width, height: $0.height) }
        ) {
        case .poster(let width, let height): poster.map { .poster($0.url, width: width, height: height) }
        case .cover: cover.map { .cover($0.url) }
        case nil: nil
        }
        return SessionsLinkCardContent(
            theming: theming,
            iconURL: iconURL,
            businessName: businessName,
            title: title,
            dateLine: lines.date,
            timeLine: lines.time,
            locationLine: lines.location,
            instructors: instructors
                .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
                .map { Instructor(name: $0.name, avatarURL: $0.avatarURL) },
            locale: locale,
            handle: handle,
            art: art
        )
    }

    /// This card with its pictures resolved against `origin`, for the
    /// host-relative URLs the API sends (`/assets/images/…`).
    public func resolved(against origin: URL?) -> SessionsLinkCardContent {
        var card = self
        card.iconURL = iconURL?.resolved(against: origin)
        card.instructors = instructors.map { instructor in
            var instructor = instructor
            instructor.avatarURL = instructor.avatarURL?.resolved(against: origin)
            return instructor
        }
        card.art = switch art {
        case .poster(let url, let width, let height): .poster(url.resolved(against: origin), width: width, height: height)
        case .cover(let url): .cover(url.resolved(against: origin))
        case nil: nil
        }
        return card
    }

    /// Every picture the card draws, so a client can fetch them before it
    /// does: the logo, the artwork, and the staff photos it shows.
    public var imageURLs: [URL] {
        var urls: [URL] = []
        if let iconURL { urls.append(iconURL) }
        switch art {
        case .poster(let url, _, _), .cover(let url): urls.append(url)
        case nil: break
        }
        urls.append(contentsOf: instructors.prefix(SessionsLinkCardLayout.maxInstructorAvatars).compactMap(\.avatarURL))
        return urls
    }
}

/// The session link card's layout, ported from the web's
/// `packages/core/link-preview-card.ts` so the native card is sized exactly
/// as the og-image worker draws it: the same 1200×630 frame, the same bands,
/// and the same headline fitting (`fitHeadingSize`). Pure, so it is tested
/// against the web's own numbers.
public enum SessionsLinkCardLayout {
    /// Standard Open Graph large-image card dimensions.
    public static let width: Double = 1200
    public static let height: Double = 630

    public static let padding: Double = 80
    public static let contentWidth: Double = width - 2 * padding

    static let footerHeight: Double = 52
    static let headerHeight: Double = 72
    public static let ledePaddingTop: Double = 24
    public static let ledePaddingBottom: Double = 24
    public static let titleMetaGap: Double = 28
    public static let instructorHeight: Double = 64
    public static let instructorGap: Double = 36
    static let ledeHeight: Double = height - 2 * padding - footerHeight

    static let posterMaxHeight: Double = height - 2 * padding
    static let posterMaxWidth: Double = 300
    /// Space between the poster and the content column beside it.
    public static let posterGap: Double = 56

    /// Line height for the fitted headlines.
    public static let headingLineHeight: Double = 1.1

    /// Instructor avatars drawn before the rest collapse into a "+N" chip.
    public static let maxInstructorAvatars = 3

    /// Footer width the Sessions badge takes from the URL.
    static let badgeWidth: Double = 150

    // MARK: Artwork

    /// Whether an image can carry a full-bleed cover: only a landscape one.
    public static func canBleed(width: Int, height: Int) -> Bool {
        width > height
    }

    /// Portrait key art fitted whole into the poster box, or nil for a
    /// landscape (or empty) image, which belongs in the cover slot.
    public static func fitPoster(width: Int, height: Int) -> (width: Int, height: Int)? {
        guard width > 0, height > 0, width < height else { return nil }
        let scale = min(posterMaxWidth / Double(width), posterMaxHeight / Double(height))
        return (Int((Double(width) * scale).rounded()), Int((Double(height) * scale).rounded()))
    }

    public enum ArtChoice: Equatable, Sendable {
        case poster(width: Int, height: Int)
        case cover
    }

    /// Which artwork a session card wears: portrait key art at its fitted
    /// size, else a landscape cover, else none (the web's `sessionCardArt`).
    public static func art(
        poster: (width: Int, height: Int)?, cover: (width: Int, height: Int)?
    ) -> ArtChoice? {
        if let poster, let size = fitPoster(width: poster.width, height: poster.height) {
            return .poster(width: size.width, height: size.height)
        }
        if let cover, canBleed(width: cover.width, height: cover.height) { return .cover }
        return nil
    }

    // MARK: Headline fitting

    /// Per-character advance as a fraction of the font size, for the face
    /// the worker draws the card in (DejaVu Sans Bold) — the web's
    /// `advanceRatio`, so both fit the same size.
    static func advanceRatio(_ scalar: Unicode.Scalar) -> Double {
        let code = scalar.value
        if (0x1100...0x11ff).contains(code)
            || (0x2e80...0xa4cf).contains(code)
            || (0xac00...0xd7a3).contains(code)
            || (0xf900...0xfaff).contains(code)
            || (0xfe30...0xfe4f).contains(code)
            || (0xff00...0xff60).contains(code)
            || (0xffe0...0xffe6).contains(code) {
            return 1
        }
        if scalar == " " { return 0.35 }
        if "ilj|!.,;:'\u{2019}`".unicodeScalars.contains(scalar) { return 0.38 }
        if "frt()[]{}/-".unicodeScalars.contains(scalar) { return 0.49 }
        if "mwMW\u{2014}\u{2013}".unicodeScalars.contains(scalar) { return 0.93 }
        if ("A"..."Z").contains(scalar) { return 0.73 }
        if ("0"..."9").contains(scalar) { return 0.7 }
        return 0.67
    }

    static func textAdvance<S: Sequence>(_ scalars: S) -> Double where S.Element == Unicode.Scalar {
        scalars.reduce(0) { $0 + advanceRatio($1) }
    }

    /// How many lines `text` takes at `size` in a `width` column, by the
    /// greedy line breaking a browser does (the web's `lineCount`).
    static func lineCount(_ text: String, size: Double, width: Double) -> Int {
        if text.isEmpty { return 0 }
        let measure = width / size
        let words = text.unicodeScalars
            .split(whereSeparator: { $0.properties.isWhitespace })
        if words.count <= 1 {
            return max(1, Int((textAdvance(text.unicodeScalars) / measure).rounded(.up)))
        }
        let space = advanceRatio(" ")
        var lines = 1
        var used: Double = 0
        for word in words {
            let wordWidth = textAdvance(word)
            if used == 0 {
                used = wordWidth
            } else if used + space + wordWidth <= measure {
                used += space + wordWidth
            } else {
                lines += 1
                used = wordWidth
            }
            while used > measure {
                lines += 1
                used -= measure
            }
        }
        return lines
    }

    /// The largest size in `min...max` at which `text` fits `maxLines`
    /// lines of `width` points and, given one, `heightBudget` (the web's
    /// `fitHeadingSize`).
    public static func fitHeadingSize(
        _ text: String, width: Double, maxLines: Int, max: Int, min: Int,
        heightBudget: Double = .infinity, lineHeight: Double = headingLineHeight
    ) -> Int {
        if text.isEmpty { return max }
        var size = max
        while size > min {
            let lines = lineCount(text, size: Double(size), width: width)
            if lines <= maxLines, Double(lines) * Double(size) * lineHeight <= heightBudget {
                return size
            }
            size -= 1
        }
        return min
    }

    // MARK: The card's words

    /// The public URL the card links to, as its footer prints it.
    public static func footerURL(handle: String?) -> String? {
        guard let handle, !handle.isEmpty else { return nil }
        return "go.sessions.website/@\(handle)"
    }

    /// Footer width left for the URL once the Sessions badge has its share.
    static func footerURLWidth(contentWidth: Double) -> Double {
        contentWidth - badgeWidth - 24
    }

    /// The letter a logo or avatar falls back to.
    public static func initial(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() } ?? "·"
    }

    /// The card's static copy in the business's own language (the web's
    /// `CARD_COPY`): the card is drawn before any viewer exists.
    struct Copy {
        let with: (String) -> String
        let more: (Int) -> String
    }

    static func copy(for locale: String) -> Copy {
        switch locale.split(whereSeparator: { $0 == "-" || $0 == "_" }).first?.lowercased() {
        case "fr": Copy(with: { "avec \($0)" }, more: { "\($0) autres" })
        case "es": Copy(with: { "con \($0)" }, more: { "\($0) más" })
        default: Copy(with: { "with \($0)" }, more: { "\($0) more" })
        }
    }

    /// "with A, B, and 2 more": the same cut as the avatar row, joined as the
    /// business's locale joins a list (the web's `formatInstructorNames`).
    public static func instructorNames(_ names: [String], locale: String) -> String {
        guard !names.isEmpty else { return "" }
        let copy = copy(for: locale)
        let shown = Array(names.prefix(maxInstructorAvatars))
        let overflow = names.count - shown.count
        let parts = overflow > 0 ? shown + [copy.more(overflow)] : shown
        let formatter = ListFormatter()
        formatter.locale = Locale(identifier: locale)
        return copy.with(formatter.string(from: parts) ?? parts.joined(separator: ", "))
    }

    /// The date, time and venue lines, in the business's locale and time
    /// zone (the web's `sessionCardLines`): "Friday, November 27",
    /// "10:00 PM – 6:00 AM" and "Studio · Ottawa, ON".
    public static func lines(
        startAt: Date?, endAt: Date?, timeZone: TimeZone, locale: String,
        location: SessionsLinkCardContent.Location?
    ) -> (date: String, time: String, location: String) {
        let place = [location?.city, location?.region]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        let venue = [location?.name, place]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        guard let startAt else { return ("", "", venue) }
        let locale = Locale(identifier: locale)
        func formatter(_ template: String) -> DateFormatter {
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.timeZone = timeZone
            formatter.setLocalizedDateFormatFromTemplate(template)
            return formatter
        }
        let date = formatter("EEEEMMMMd").string(from: startAt)
        let time = formatter("jmm")
        // The worker's `hour: 'numeric'` never pads the hour ("9:00" in
        // French and Spanish, where ICU's own pattern reads "09:00").
        func clock(_ date: Date) -> String {
            let text = time.string(from: date)
            guard text.count > 1, text.first == "0", text.dropFirst().first?.isNumber == true else { return text }
            return String(text.dropFirst())
        }
        let range = endAt.map { "\(clock(startAt)) – \(clock($0))" } ?? clock(startAt)
        return (date, range, venue)
    }

    // MARK: Sizes

    /// Every fitted size on a session card and the widths they were fitted
    /// against, from its words (the web's `renderSessionCard`).
    public struct Metrics: Equatable, Sendable {
        /// The copy column: the card's, less a poster and its gap.
        public var contentWidth: Double
        public var whenLine: String
        public var whenSize: Int
        public var instructorNames: String
        public var instructorNamesSize: Int
        public var titleSize: Int
        public var footerURL: String?
        public var footerURLSize: Int
        /// The poster's fitted size, when the card wears one.
        public var posterWidth: Int?
        public var posterHeight: Int?
    }

    public static func metrics(_ content: SessionsLinkCardContent) -> Metrics {
        var posterWidth: Int?
        var posterHeight: Int?
        if case .poster(_, let width, let height) = content.art {
            posterWidth = width
            posterHeight = height
        }
        let column = posterWidth.map { contentWidth - Double($0) - posterGap } ?? contentWidth

        let whenLine = [content.dateLine, content.timeLine].filter { !$0.isEmpty }.joined(separator: " · ")
        let whenSize = fitHeadingSize(whenLine, width: column, maxLines: 1, max: 34, min: 22)

        let shown = min(content.instructors.count, maxInstructorAvatars)
        let overflow = content.instructors.count - shown
        let names = instructorNames(content.instructors.map(\.name), locale: content.locale)
        let namesWidth = column - Double(shown + (overflow > 0 ? 1 : 0)) * 48 - 20
        let namesSize = fitHeadingSize(names, width: namesWidth, maxLines: 1, max: 30, min: 20)

        let hasLocation = !content.locationLine.isEmpty
        let metaHeight = (whenLine.isEmpty ? 0 : 44) + (hasLocation ? 40 : 0) + (!whenLine.isEmpty && hasLocation ? 8 : 0)
        let titleBudget = ledeHeight - headerHeight - ledePaddingTop - ledePaddingBottom
            - Double(metaHeight) - titleMetaGap
            - (content.instructors.isEmpty ? 0 : instructorHeight + instructorGap)
        let titleSize = fitHeadingSize(
            content.title, width: column, maxLines: 3, max: 92, min: 34, heightBudget: titleBudget)

        let url = footerURL(handle: content.handle)
        let urlSize = url.map {
            fitHeadingSize($0, width: footerURLWidth(contentWidth: column), maxLines: 1, max: 24, min: 15)
        } ?? 24

        return Metrics(
            contentWidth: column, whenLine: whenLine, whenSize: whenSize,
            instructorNames: names, instructorNamesSize: namesSize, titleSize: titleSize,
            footerURL: url, footerURLSize: urlSize, posterWidth: posterWidth, posterHeight: posterHeight)
    }
}

import SwiftUI
import SessionsDesignSystem
import SessionsModels

// The session page's facts in one grammar, the web session sheet's
// `DetailList`: a leading icon column as wide as an instructor's avatar, so
// every row's text starts on the same edge as the names above; a title and a
// subdued subtitle; a chevron for a row that goes somewhere; and hairlines
// between rows inset to that text edge, with one above the first row and one
// below the last.

/// The width of the leading column: an instructor's avatar, and the slot each
/// fact row's icon is centred in.
let sessionDetailLeadingColumn: CGFloat = 40

/// One row of a ``SessionFactList``.
struct SessionFact: Identifiable {
    let id: String
    let systemImage: String
    let title: Text
    var subtitle: String? = nil
    /// Where the row goes; nil for a row that only says something.
    var action: (() -> Void)? = nil
    /// Read in place of the title and subtitle, when they don't say it alone.
    var accessibilityLabel: String? = nil
    /// Stands in for the chevron while the row is finding where to go.
    var isWorking = false
    /// Holds a row's place while the session loads: its text as a skeleton.
    var isPlaceholder = false
    /// The title alone as a skeleton, while it is looked up after the row
    /// (a playlist's name).
    var titleIsPlaceholder = false
    /// A long press's other ways to act on the row.
    var menu: [MenuItem] = []
    /// Drawn in the leading column in place of the symbol: a person's photo.
    var leading: AnyView? = nil
    /// What a press and hold shows of where the row goes (``sessionsPeek``):
    /// the class's details, an instructor's face. Its menu, if any, under it.
    var peek: AnyView? = nil
    /// What the peek's one action says, when the row's own title would read
    /// wrong over it: the About peek's is the class's name, never "About this
    /// show" over a class.
    var peekActionTitle: String? = nil
    /// A receipt the row opens (host-relative, fetched with the viewer's
    /// session and shown in Quick Look), with "View receipt" at its end.
    var receiptLink: String? = nil
    /// Stands in for the chevron on a row that goes somewhere: a short link
    /// label in the accent ("View receipt").
    var trailingLabel: String? = nil
    /// Drawn in the secondary text colour, glyph and title alike: a way
    /// into more (See more) rather than a fact, as the web draws it.
    var isSubdued = false

    struct MenuItem: Identifiable {
        var id: String { title }
        let title: String
        let systemImage: String
        let action: () -> Void
    }
}

/// A group of fact rows between two hairlines.
struct SessionFactList: View {
    let facts: [SessionFact]

    var body: some View {
        VStack(spacing: 0) {
            SessionFactHairline(inset: 0)
            ForEach(Array(facts.enumerated()), id: \.element.id) { index, fact in
                if index > 0 {
                    SessionFactHairline(inset: sessionDetailLeadingColumn + SessionsSpacing.md)
                }
                SessionFactRow(fact: fact)
            }
            SessionFactHairline(inset: 0)
        }
    }
}

private struct SessionFactHairline: View {
    let inset: CGFloat

    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.1))
            .frame(height: 1 / 3)
            .padding(.leading, inset)
            .accessibilityHidden(true)
    }
}

private struct SessionFactRow: View {
    let fact: SessionFact

    /// The row glyphs' point size: 20 at the default text size, the pass's
    /// tile's height beside them, growing with Dynamic Type up to the
    /// leading column.
    @ScaledMetric(relativeTo: .body) private var glyphSize: CGFloat = 20

    @Environment(\.brandTheme) private var brand

    var body: some View {
        if let link = fact.receiptLink, fact.action == nil {
            SessionReceiptFactRow(fact: fact, link: link)
        } else {
            plain
        }
    }

    @ViewBuilder private var plain: some View {
        if let peek = fact.peek {
            tappable.sessionsPeek {
                // The row's own tap leads, then its other ways to act.
                if let action = fact.action {
                    Button(action: action) {
                        Label {
                            if let title = fact.peekActionTitle { Text(title) } else { fact.title }
                        } icon: {
                            Image(systemName: fact.systemImage)
                        }
                    }
                }
                ForEach(fact.menu) { item in
                    Button(action: item.action) { Label(item.title, systemImage: item.systemImage) }
                }
            } preview: {
                peek
            }
        } else if fact.menu.isEmpty {
            tappable
        } else {
            tappable.contextMenu {
                ForEach(fact.menu) { item in
                    Button(action: item.action) { Label(item.title, systemImage: item.systemImage) }
                }
            }
        }
    }

    @ViewBuilder private var tappable: some View {
        if let action = fact.action {
            Button(action: action) { row }
                .buttonStyle(.plain)
                .disabled(fact.isWorking)
                .accessibilityElement(children: .combine)
                .modifier(OptionalAccessibilityLabel(label: fact.accessibilityLabel))
        } else {
            row
                .accessibilityElement(children: .combine)
                .modifier(OptionalAccessibilityLabel(label: fact.accessibilityLabel))
        }
    }

    private var row: some View {
        HStack(spacing: SessionsSpacing.md) {
            Group {
                if let leading = fact.leading {
                    leading
                } else {
                    // Every row's glyph at one size and weight, in a box of
                    // one height, so a clock, a pin and a banknote line up
                    // as a set beside the pass's tile.
                    Image(systemName: fact.systemImage)
                        .font(.system(size: min(glyphSize, sessionDetailLeadingColumn - 6), weight: .regular))
                        .symbolRenderingMode(.monochrome)
                        .foregroundStyle(fact.isSubdued ? Color.sessionsSubduedText : .primary)
                        .frame(height: min(glyphSize, sessionDetailLeadingColumn - 6) + 4)
                }
            }
            .frame(width: sessionDetailLeadingColumn)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                fact.title
                    .font(SessionsTypography.rowTitle)
                    .foregroundStyle(fact.isSubdued ? Color.sessionsSubduedText : .primary)
                    .redacted(reason: fact.titleIsPlaceholder ? .placeholder : [])
                    // A redacted title is still read aloud: while it loads,
                    // VoiceOver reads the row by its subtitle alone.
                    .accessibilityHidden(fact.titleIsPlaceholder)
                if let subtitle = fact.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if fact.isWorking {
                ProgressView().controlSize(.small)
            } else if let label = fact.trailingLabel, fact.action != nil {
                Text(label)
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(brand.accentTextColor)
            } else if fact.action != nil {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.sessionsSubduedText)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, SessionsSpacing.md)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .redacted(reason: fact.isPlaceholder ? .placeholder : [])
        // A placeholder's stand-in text isn't the session's to read out.
        .accessibilityHidden(fact.isPlaceholder)
    }
}

/// A fact that opens the booking's receipt — "Paid $54.62" with "View
/// receipt" at its end, the web booked page's receipt link. The PDF needs the
/// viewer's session, so it comes down through the app's client into Quick
/// Look rather than out to Safari.
private struct SessionReceiptFactRow: View {
    let fact: SessionFact
    let link: String

    @State private var receipt = ReceiptOpener()

    var body: some View {
        var opening = fact
        opening.receiptLink = nil
        opening.isWorking = receipt.isOpening
        opening.action = { receipt.open(link) }
        opening.trailingLabel = L10n.string("orders.viewReceipt", table: .account)
        opening.menu = [SessionFact.MenuItem(
            title: L10n.string("orders.viewReceipt", table: .account),
            systemImage: "doc.text",
            action: { receipt.open(link) }
        )] + fact.menu
        return SessionFactRow(fact: opening)
            .receiptPreview(receipt)
    }
}

private struct OptionalAccessibilityLabel: ViewModifier {
    let label: String?

    func body(content: Content) -> some View {
        if let label {
            content.accessibilityLabel(label)
        } else {
            content
        }
    }
}

extension SessionFact {
    /// "$42.00" over "Per person + tax", "From $25" over "Per ticket",
    /// "Included"; or how to pay — the viewer's own pass, led by its tile, over
    /// what it has left ("Use your 10-class pass" over "4 left"), or "Passes
    /// available" over the drop-in price.
    static func price(_ price: SessionPrice, onBook: (() -> Void)? = nil) -> SessionFact {
        let title: Text
        if let name = price.emphasis, let range = price.label.range(of: name) {
            // "Use **Unlimited**": the pass's own name set apart, whatever
            // the language puts around it.
            title = Text("\(Text(verbatim: String(price.label[..<range.lowerBound])).fontWeight(.regular))\(Text(verbatim: name).fontWeight(.semibold))\(Text(verbatim: String(price.label[range.upperBound...])).fontWeight(.regular))")
        } else if price.plusTax {
            title = Text("\(Text(price.label)) \(Text(L10n.string("sessionPrice.plusTax")).font(SessionsTypography.rowSubtitle).foregroundStyle(Color.sessionsSubduedText))")
        } else {
            title = Text(price.label)
        }
        var fact = SessionFact(id: "price", systemImage: "banknote", title: title, subtitle: price.subtitle)
        if price.tile != nil, let onBook {
            // A way to pay is a way in: the row books, as Book does.
            fact.action = onBook
        }
        if let tile = price.tile {
            // The pass's own small card, at the row icons' size: the web's
            // wallet tile in the price glyph's place.
            fact.leading = AnyView(AppIssuerMiniCard(kind: tile))
        }
        return fact
    }

    /// What a booked buyer paid, in the price's row: "Paid $54.62", with what
    /// is still owed or came back under it.
    static func paid(_ payment: BookingPaymentLine) -> SessionFact {
        SessionFact(
            id: "price",
            systemImage: "banknote",
            title: Text(payment.title),
            subtitle: payment.subtitle,
            receiptLink: payment.receiptLink
        )
    }

    /// "50 minutes", as the web's row says it: the heading above carries the
    /// day and the times. Nil without an end, or for a length that isn't one
    /// sitting (a multi-day event says its dates in the heading).
    static func duration(
        start: Date?,
        end: Date?,
        // In the language the page's strings resolved to, not the device's.
        locale: Locale = Locale(identifier: Bundle.module.preferredLocalizations.first ?? "en")
    ) -> SessionFact? {
        durationText(start: start, end: end, locale: locale).map {
            SessionFact(id: "duration", systemImage: "clock", title: Text($0))
        }
    }

    static func durationText(start: Date?, end: Date?, locale: Locale) -> String? {
        guard let start, let end else { return nil }
        let seconds = end.timeIntervalSince(start)
        guard seconds > 0, seconds < 24 * 60 * 60 else { return nil }
        return Duration.seconds(seconds).formatted(
            .units(allowed: [.hours, .minutes], width: .wide, maximumUnitCount: 2).locale(locale)
        )
    }
}

/// What a staff member is on this session, under their name — "Instructor",
/// "Lead instructor", "Host" — the web's `sessionStaffRoleLabel`, gendered
/// from their pronouns where the language agrees ("Intervenante"). Nil for
/// a role the page has no word for.
enum SessionStaffRole {
    static func label(role: String?, pronouns: String?) -> String? {
        key(role: role, pronouns: pronouns).map { L10n.string(forKey: $0) }
    }

    /// The catalog key `label` reads: the role's, `.feminine` where it agrees.
    static func key(role: String?, pronouns: String?) -> String? {
        let key: String? = switch role {
        case "instructor.lead": "staffRole.leadInstructor"
        case "instructor": "staffRole.instructor"
        case "practitioner": "staffRole.practitioner"
        case "host": "staffRole.host"
        case "referee": "staffRole.referee"
        case "score_keeper": "staffRole.scoreKeeper"
        default: nil
        }
        guard let key else { return nil }
        // The web has no feminine referee; it reads the one word for both.
        let gendered = isFeminine(pronouns) && role != "referee"
        return gendered ? "\(key).feminine" : key
    }

    /// "she/her", "elle": feminine; a mixed set or anything else isn't —
    /// the web's `grammaticalGenderFrom`.
    static func isFeminine(_ pronouns: String?) -> Bool {
        guard let pronouns else { return false }
        let tokens = Set(
            pronouns.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                .split { !$0.isLetter }
                .map(String.init)
        )
        let feminine = !tokens.isDisjoint(with: ["she", "her", "elle"])
        let masculine = !tokens.isDisjoint(with: ["he", "him", "il"])
        return feminine && !masculine
    }
}

/// A description clamped to four lines, as the web's `SessionDescriptionPreview`.
/// When the clamp hides text, the last line fades out into a "See more" set on
/// it at the trailing edge, so the cut reads as a cut and the control takes no
/// row of its own. See more opens the rest in place, with "See less" under the
/// whole text, or elsewhere through `onSeeMore`. At an accessibility text size
/// it isn't clamped at all; four lines there are a handful of words.
struct SessionDescriptionText: View {
    let text: String
    /// Opens the whole text elsewhere (the details sheet) instead of in place.
    var onSeeMore: (() -> Void)? = nil

    @State private var expanded = false
    @State private var clampedHeight: CGFloat = 0
    @State private var fullHeight: CGFloat = 0
    @State private var actionWidth: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.brandTheme) private var brand

    private static let lines = 4
    private static let lineSpacing: CGFloat = 3
    /// How far ahead of See more the last line starts to fade.
    private static let fadeWidth: CGFloat = 44

    private var clamps: Bool { !typeSize.isAccessibilitySize }
    private var truncates: Bool { clamps && fullHeight > clampedHeight + 1 }
    /// Clamped with text out of sight: the last line fades into See more.
    private var cut: Bool { truncates && !expanded }
    /// See more (or See less) on a row of its own under the text.
    private var showsRow: Bool { !cut && expanded }

    var body: some View {
        VStack(alignment: .trailing, spacing: SessionsSpacing.xs) {
            if !text.isEmpty {
                Text(text)
                    .font(SessionsTypography.rowSubtitle)
                    .lineSpacing(Self.lineSpacing)
                    .foregroundStyle(.primary)
                    .lineLimit(expanded || !clamps ? nil : Self.lines)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
                        if !expanded { clampedHeight = height }
                    }
                    // The whole text at the same width, never drawn: whether the
                    // clamp hides anything.
                    .background(alignment: .topLeading) {
                        Text(text)
                            .font(SessionsTypography.rowSubtitle)
                            .lineSpacing(Self.lineSpacing)
                            .fixedSize(horizontal: false, vertical: true)
                            .hidden()
                            .onGeometryChange(for: CGFloat.self, of: \.size.height) { fullHeight = $0 }
                            .accessibilityHidden(true)
                    }
                    .mask(alignment: .bottom) { fade }
                    .overlay(alignment: .bottomTrailing) {
                        if cut {
                            action(on: .bottom)
                                .onGeometryChange(for: CGFloat.self, of: \.size.width) { actionWidth = $0 }
                                .transition(.opacity)
                        }
                    }
            }
            if showsRow {
                action(on: .center)
                    .transition(.sessionsCollapse)
            }
        }
    }

    /// Opaque, except the clamped text's last line, which fades out ahead of
    /// See more and is clear under it (so its own "…" never shows).
    private var fade: some View {
        let line = max(0, (clampedHeight - CGFloat(Self.lines - 1) * Self.lineSpacing) / CGFloat(Self.lines))
        return VStack(spacing: 0) {
            Rectangle()
            HStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .leading, endPoint: .trailing)
                    .frame(width: Self.fadeWidth)
                    .flipsForRightToLeftLayoutDirection(true)
                Color.clear.frame(width: actionWidth)
            }
            .frame(height: cut ? line + Self.lineSpacing : 0)
        }
    }

    /// See more or See less in the accent, with a 44-point target. On the
    /// last line it sits on the text's own line and reaches up over the line
    /// above for its target.
    private func action(on edge: VerticalAlignment) -> some View {
        Button {
            if let onSeeMore {
                onSeeMore()
            } else {
                withAnimation(SessionsMotion.animation(.snappy, reduceMotion: reduceMotion)) { expanded.toggle() }
            }
        } label: {
            Text(L10n.string(expanded ? "sessionDetail.seeLess" : "sessionDetail.seeMore"))
                .font(SessionsTypography.rowSubtitle.weight(.semibold))
                .padding(.leading, SessionsSpacing.xs)
                .frame(minHeight: 44, alignment: Alignment(horizontal: .trailing, vertical: edge))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(brand.accentTextColor)
    }
}

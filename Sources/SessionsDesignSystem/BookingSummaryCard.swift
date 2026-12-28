import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// What a booking is for, as one card: who runs it (their photos, the
/// business's mark on the corner) or the show's poster, the class's name,
/// when it runs start to end, and where and with whom — every value in hand
/// when it draws, so it never changes size. The web's `BookingSummaryCard`,
/// shared by the buyer's "Your booking" step and the staff Booking screen.
public struct BookingSummaryCard<Trailing: View>: View {
    /// How the card sits: on its own surface, or as a row of a list that
    /// already draws one.
    public enum Style: Sendable, Hashable {
        case card
        case row
    }

    /// "Sunrise Flow".
    let title: String
    /// "Wednesday, November 25 · 12:00–12:50 PM".
    let when: String
    /// "Harbour Yoga Downtown · with Maya Chen"; nil to leave the line out.
    let detail: String?
    /// Who runs it: their photos lead the card (three at most).
    let staff: [BookingFace]
    /// A production's poster, which leads instead of any photo. Never a
    /// class's photo: a class leads with who runs it.
    let posterURL: URL?
    /// The business's own mark, on the corner of the photos (or leading
    /// alone when nobody is named).
    let businessMark: BookingFace?
    let style: Style
    let trailing: Trailing

    @Environment(\.brandTheme) private var brand

    public init(
        title: String,
        when: String,
        detail: String?,
        staff: [BookingFace] = [],
        posterURL: URL? = nil,
        businessMark: BookingFace?,
        style: Style = .card,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.when = when
        self.detail = detail
        self.staff = staff
        self.posterURL = posterURL
        self.businessMark = businessMark
        self.style = style
        self.trailing = trailing()
    }

    public var body: some View {
        let row = HStack(spacing: SessionsSpacing.md) {
            lead.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(SessionsTypography.rowTitleStrong)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Text(when)
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                if let detail {
                    // One line on every client, the end giving way: "TREMBLE
                    // Ottawa · with Matthew Br…", never "with" left at a
                    // line's end over the name.
                    Text(detail)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .accessibilityElement(children: .combine)
        switch style {
        case .card: row.sessionsCardSurface(padding: SessionsSpacing.md)
        case .row: row.padding(.vertical, SessionsSpacing.xs)
        }
    }

    /// The surface the lead's rings cut into: the card's, or the list row's.
    private var ground: Color {
        style == .card ? brand.surfacePrimaryBackground : Color.sessionsBackground
    }

    @ViewBuilder private var lead: some View {
        if let posterURL {
            poster(posterURL)
                .overlay(alignment: .bottomTrailing) {
                    if let businessMark {
                        BookingBusinessMark(face: businessMark, size: 20, ground: ground).offset(x: 6, y: 6)
                    }
                }
        } else {
            BookingPeopleLead(staff: staff, businessMark: businessMark, ground: ground)
        }
    }

    private func poster(_ url: URL) -> some View {
        let width: CGFloat = 48
        return ZStack {
            RoundedRectangle(cornerRadius: brand.radii.nested.xs, style: .continuous)
                .fill(brand.accentColor.opacity(0.16))
            AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: {
                Text(title.prefix(1).uppercased())
                    .font(.system(size: width * 0.42, weight: .bold, design: .serif))
                    .foregroundStyle(brand.accentTextColor)
            }
        }
        .frame(width: width, height: width * 1.5)
        .clipShape(RoundedRectangle(cornerRadius: brand.radii.nested.xs, style: .continuous))
    }
}

/// Who a booking is with, as the summary card and the bookings list lead
/// with it — the web's `BookingSummaryCard` lead: the staff's photos (three
/// at most, overlapping; their initials while a photo loads or when there is
/// none) with the business's mark on the corner, or the mark alone when
/// nobody is named. Never the class's photo.
public struct BookingPeopleLead: View {
    /// How big the lead draws: the summary card's, or the compact one an
    /// order summary's line leads with (the web's `size="compact"`).
    public enum Size: Sendable, Hashable {
        case card
        case compact
    }

    let staff: [BookingFace]
    let businessMark: BookingFace?
    /// The surface the rings cut into.
    let ground: Color
    let size: Size
    /// A list row's lead: several staff fit the one face's 52pt square, so
    /// every row's text starts at the same x however many people run the
    /// session (the web row's fixed media box).
    let square: Bool

    public init(staff: [BookingFace], businessMark: BookingFace?, ground: Color, size: Size = .card, square: Bool = false) {
        self.staff = staff
        self.businessMark = businessMark
        self.ground = ground
        self.size = size
        self.square = square
    }

    public var body: some View {
        let compact = size == .compact
        Group {
            if square, !compact, staff.count > 1 {
                // Two faces on the square's diagonal: the lead in front at
                // the bottom leading corner, the next behind at the top
                // trailing one, leaving the bottom trailing corner clear for
                // the business's mark. The row's text says "+N" for anyone
                // past them.
                ZStack {
                    ForEach(Array(staff.prefix(2).enumerated()), id: \.offset) { index, person in
                        Avatar(name: person.name, url: person.url, thumbHash: person.thumbHash, size: 36)
                            .overlay(Circle().stroke(ground, lineWidth: 2))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: index == 0 ? .bottomLeading : .topTrailing)
                            .zIndex(Double(2 - index))
                    }
                }
                .frame(width: 52, height: 52)
                .overlay(alignment: .bottomTrailing) {
                    if let businessMark {
                        BookingBusinessMark(face: businessMark, size: 22, ground: ground)
                            .offset(x: 4, y: 4)
                    }
                }
            } else if !staff.isEmpty {
                let pictured = Array(staff.prefix(3))
                let side: CGFloat = compact ? (pictured.count > 1 ? 28 : 36) : (pictured.count > 1 ? 40 : 52)
                HStack(spacing: -side * 0.35) {
                    ForEach(Array(pictured.enumerated()), id: \.offset) { index, person in
                        Avatar(name: person.name, url: person.url, thumbHash: person.thumbHash, size: side)
                            .overlay(Circle().stroke(ground, lineWidth: 2))
                            .zIndex(Double(pictured.count - index))
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let businessMark {
                        BookingBusinessMark(face: businessMark, size: compact ? 16 : 22, ground: ground)
                            .offset(x: compact ? 3 : 4, y: compact ? 3 : 4)
                    }
                }
            } else if let businessMark {
                BookingBusinessMark(face: businessMark, size: compact ? 36 : 52, ground: ground)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The business's own mark: its logo, or its monogram on the brand's
/// gradient, cut out of the surface it sits on.
struct BookingBusinessMark: View {
    let face: BookingFace
    let size: CGFloat
    let ground: Color

    var body: some View {
        Avatar(name: face.name, url: face.url, thumbHash: face.thumbHash, size: size, rounded: true, brandFill: true)
            .padding(size < 30 ? 2 : 0)
            .background(
                RoundedRectangle(cornerRadius: size * 0.34, style: .continuous)
                    .fill(ground)
            )
    }
}

extension BookingSummaryCard where Trailing == EmptyView {
    public init(
        title: String,
        when: String,
        detail: String?,
        staff: [BookingFace] = [],
        posterURL: URL? = nil,
        businessMark: BookingFace?,
        style: Style = .card
    ) {
        self.init(
            title: title, when: when, detail: detail, staff: staff, posterURL: posterURL,
            businessMark: businessMark, style: style
        ) { EmptyView() }
    }
}

/// A booking's confirmation code as one quiet line at the foot of a booked
/// view — "Confirmation 75CR-YCXB" in subdued text, no chip — with a small
/// copy button beside it that turns to a check once copied. A reference,
/// not news. The web's `ConfirmationCodeLine`.
public struct ConfirmationCodeLine: View {
    let code: String
    let onCopy: (() -> Void)?

    @Environment(\.brandTheme) private var brand
    @State private var copied = false

    /// - Parameter onCopy: Told after the code is on the pasteboard (a toast,
    ///   a log); the button's own check is the confirmation either way.
    public init(code: String, onCopy: (() -> Void)? = nil) {
        self.code = code
        self.onCopy = onCopy
    }

    public var body: some View {
        HStack(spacing: SessionsSpacing.xs) {
            HStack(spacing: SessionsSpacing.xs) {
                Text(L10n.string("booking.confirmationCode.eyebrow"))
                Text(code)
                    .monospaced()
                    .textSelection(.enabled)
                    .speechSpellsOutCharacters()
            }
            .font(SessionsTypography.rowSubtitle)
            .foregroundStyle(Color.sessionsSubduedText)
            .accessibilityElement(children: .combine)
            #if canImport(UIKit)
            Button {
                UIPasteboard.general.string = code
                // The check (and the tick under the thumb) is the confirmation.
                copied = true
                onCopy?()
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    copied = false
                }
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(SessionsTypography.caption)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(brand.surfacePrimaryTextSubdued)
            .sensoryFeedback(.success, trigger: copied) { _, now in now }
            .accessibilityLabel(L10n.string("booking.confirmationCode.copy"))
            #endif
        }
    }
}

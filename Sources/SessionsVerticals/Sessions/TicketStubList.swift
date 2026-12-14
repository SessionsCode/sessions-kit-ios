import SwiftUI
import SessionsDesignSystem

/// A ticket order's tickets on the booked timeline's door step, one stub a
/// ticket — the web's `TicketStubList`. Each row reads like the top of a
/// printed ticket: the business across the head, the row and seat as the
/// headline, the type under it; then a torn edge, and a code glyph on the
/// stub that says what a tap does — open that ticket full size, in the sheet
/// of all of them. Past three, "Show all N tickets" stands in for the rest.
///
/// Drawn for a show's tickets, or a class's sold at ticket types, as the web
/// draws its stubs; a party at a plain class walks in on its tickets from the
/// step's button, with no stubs.
struct TicketStubList: View {
    let model: BookingManagementModel
    var maxVisible = 3
    /// Places just booked whose tickets are still being read: their rows'
    /// footprint holds the step's height until the stubs land.
    var pending = 0

    @Environment(\.brandTheme) private var brand

    /// Whether the booking's tickets show as stubs.
    static func shows(_ model: BookingManagementModel) -> Bool {
        guard model.doorAction == .tickets, let booking = model.booking, !booking.tickets.isEmpty else { return false }
        return booking.isPerformance || booking.tickets.contains { $0.typeName != nil }
    }

    /// Whether the stubs' footprint holds the step while a booking just made
    /// is read back. A read that came back empty-handed lets the step go,
    /// rather than shimmering for good.
    static func holdsPlace(_ model: BookingManagementModel, pending: Int) -> Bool {
        model.booking == nil && !model.loadSettled && pending > 0
    }

    /// A stub's height at the default text size: the band, the headline and
    /// the type line inside the face's padding, as the shots measure it.
    static let stubHeight: CGFloat = 84

    var body: some View {
        if Self.holdsPlace(model, pending: pending) {
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                ForEach(0..<min(pending, maxVisible), id: \.self) { _ in
                    RoundedRectangle(cornerRadius: brand.radii.lg, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                        .frame(height: Self.stubHeight)
                        .skeletonShimmer()
                }
                // The "Show all N tickets" link the list will add past three.
                if pending > maxVisible {
                    Color.clear.frame(height: ShowAllTicketsLink.height + ShowAllTicketsLink.overlap + ShowAllTicketsLink.trail)
                }
            }
            .frame(maxWidth: 448, alignment: .leading)
            .accessibilityHidden(true)
        } else if Self.shows(model), let booking = model.booking {
            let tickets = Self.inSeatOrder(booking.tickets)
            let visible = Array(tickets.prefix(max(1, maxVisible)))
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                ForEach(Array(visible.enumerated()), id: \.element.id) { offset, ticket in
                    Button {
                        open(ticket)
                    } label: {
                        TicketStubRow(
                            ticket: ticket,
                            position: offset + 1,
                            total: tickets.count,
                            booking: booking
                        )
                    }
                    .buttonStyle(TicketStubPressStyle())
                    .accessibilityLabel(String(format: L10n.string("tickets.openTicket %lld %lld"), offset + 1, tickets.count))
                    .accessibilityValue(
                        [ticket.title, ticket.typeName, ticket.checkedIn ? L10n.string("tickets.checkedIn") : nil]
                            .compactMap { $0 }
                            .joined(separator: ", ")
                    )
                }
                if tickets.count > visible.count, let first = tickets.first {
                    ShowAllTicketsLink(count: tickets.count) { open(first) }
                }
            }
            // A ticket's proportions, not the column's, as the web holds them.
            .frame(maxWidth: 448, alignment: .leading)
            .transition(.sessionsCollapse)
        }
    }

    /// Row by row, seat by seat ("C4, C5, C6"), then the unseated by type,
    /// as the web's `orderTickets` lists them (and numbers a wallet pass by);
    /// tickets alike keep the order they were read in.
    static func inSeatOrder(_ tickets: [ManagedTicket]) -> [ManagedTicket] {
        tickets.enumerated().sorted { lhs, rhs in
            let (l, r) = (lhs.element, rhs.element)
            switch (l.rowLabel.flatMap { row in l.seatLabel.map { (row, $0) } },
                    r.rowLabel.flatMap { row in r.seatLabel.map { (row, $0) } }) {
            case let ((lRow, lSeat)?, (rRow, rSeat)?):
                let rows = lRow.localizedStandardCompare(rRow)
                if rows != .orderedSame { return rows == .orderedAscending }
                let seats = lSeat.localizedStandardCompare(rSeat)
                return seats == .orderedSame ? lhs.offset < rhs.offset : seats == .orderedAscending
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil):
                let types = (l.typeName ?? "").localizedStandardCompare(r.typeName ?? "")
                return types == .orderedSame ? lhs.offset < rhs.offset : types == .orderedAscending
            }
        }
        .map(\.element)
    }

    private func open(_ ticket: ManagedTicket) {
        model.openingTicketId = ticket.id
        model.sheet = .tickets
    }
}

/// "Show all 5 tickets ›" under the stack: a compact link hugging its words,
/// set close under the last stub so it reads as the stack's own, its 44pt
/// target reaching up into the gap rather than pushing the step down.
private struct ShowAllTicketsLink: View {
    let count: Int
    let action: () -> Void

    @Environment(\.brandTheme) private var brand

    /// The link's tap height, and how far it reaches up into the stack's gap.
    static let height: CGFloat = 44
    static let overlap: CGFloat = -12
    static let trail: CGFloat = -8

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Text(String(format: L10n.string("tickets.showAll %lld"), count))
                    .font(SessionsTypography.rowSubtitle.weight(.medium))
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .accessibilityHidden(true)
            }
            // Subdued, as every "See more" is: the stubs are the news, this
            // only says there are more of them.
            .foregroundStyle(Color.sessionsSubduedText)
            .padding(.leading, 2)
            .frame(minHeight: Self.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, Self.overlap)
        // …and down into what follows, so the link's words sit as close
        // to the step below as the target allows.
        .padding(.bottom, Self.trail)
    }
}

/// One ticket's stub: the face in the business's accent, the torn edge, and
/// the stub with its code glyph and chevron, the notches cut through both.
private struct TicketStubRow: View {
    let ticket: ManagedTicket
    let position: Int
    let total: Int
    let booking: ManagedBooking

    @Environment(\.brandTheme) private var brand

    /// The stub's width past the tear.
    static let stubWidth: CGFloat = 68
    static let notchRadius: CGFloat = 5

    /// The headline, scaled with the reader's text size.
    @ScaledMetric(relativeTo: .title3) private var headlineSize: CGFloat = 20

    var body: some View {
        let accent = brand.accentColor
        let ink = brand.accentOnColor
        HStack(spacing: 0) {
            face(ink: ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    ZStack {
                        LinearGradient(
                            stops: [
                                .init(color: accent.mix(with: .white, by: 0.14, in: .perceptual), location: 0),
                                .init(color: accent, location: 0.48),
                                .init(color: accent.mix(with: .black, by: 0.2, in: .perceptual), location: 1),
                            ],
                            startPoint: UnitPoint(x: 0.1, y: 0),
                            endPoint: UnitPoint(x: 0.9, y: 1)
                        )
                        // The laminate's gloss, raking across the upper-left.
                        LinearGradient(
                            stops: [.init(color: .white.opacity(0.16), location: 0), .init(color: .clear, location: 0.6)],
                            startPoint: UnitPoint(x: 0.1, y: 0),
                            endPoint: UnitPoint(x: 0.9, y: 1)
                        )
                    }
                }
            stub
                .frame(width: Self.stubWidth)
                .frame(maxHeight: .infinity)
                // A wash of the accent over the page's own ink, so it reads on
                // a light page and a dark one alike.
                .background(accent.opacity(0.07))
                .background(Color.primary.opacity(0.05))
        }
        .frame(minHeight: 72)
        .fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .trailing) {
            // The tear, standing up, stopping just short of each notch.
            TicketTear()
                .stroke(ink.mix(with: accent, by: 0.45, in: .perceptual), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                .frame(width: 1.5)
                .padding(.vertical, Self.notchRadius + 3)
                .offset(x: -Self.stubWidth + 0.75)
        }
        // The brand's large radius, as the web's pass takes `--_qui-radius-lg`:
        // a brand that squares its corners squares its tickets too.
        .clipShape(TicketStubOutline(seamFromTrailing: Self.stubWidth, notchRadius: Self.notchRadius, cornerRadius: brand.radii.lg))
        .compositingGroup()
        // The shadow follows the cut edge into each notch.
        .shadow(color: .black.opacity(0.13), radius: 1.5, y: 1)
        .shadow(color: .black.opacity(0.16), radius: 0.5)
        .accessibilityElement(children: .combine)
    }

    private func face(ink: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            band(ink: ink)
            headline(ink: ink)
            HStack(spacing: SessionsSpacing.xs) {
                if let meta {
                    Text(meta)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(ink.opacity(0.82))
                        .lineLimit(1)
                }
                if ticket.checkedIn {
                    Text(L10n.string("tickets.checkedIn"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(ink)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(ink.opacity(0.18), in: Capsule())
                        .fixedSize()
                }
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .padding(.vertical, 10)
    }

    /// The business across the head, and "Admits one" only where it fits
    /// beside the name — never at the cost of truncating it.
    private func band(ink: Color) -> some View {
        let business = HStack(spacing: 6) {
            Avatar(name: booking.businessName, url: booking.businessIconURL, thumbHash: booking.businessIconThumbHash, size: 20, rounded: true, brandFill: true)
            Text(booking.businessName ?? "")
                .lineLimit(1)
        }
        let admits = Text(L10n.string("tickets.scanHint")).lineLimit(1).fixedSize()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: SessionsSpacing.sm) {
                business.fixedSize()
                Spacer(minLength: 0)
                admits
            }
            business
        }
        .font(.caption2.weight(.bold))
        .tracking(1.4)
        .textCase(.uppercase)
        .foregroundStyle(ink.opacity(0.82))
        // The business line is the quietest of the three: it grows with the
        // reader's text size, but stops short of crowding out the seat.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(minHeight: 20)
    }

    @ViewBuilder private func headline(ink: Color) -> some View {
        if let row = ticket.rowLabel, let seat = ticket.seatLabel {
            // On one line while it fits; at large text sizes the seat drops
            // under the row rather than truncating the number shown at the door.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    smallCaps(L10n.string("tickets.row"), ink: ink)
                    Text(row)
                    Spacer().frame(width: 12)
                    smallCaps(L10n.string("tickets.seat"), ink: ink)
                    Text(seat)
                }
                .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        smallCaps(L10n.string("tickets.row"), ink: ink)
                        Text(row)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        smallCaps(L10n.string("tickets.seat"), ink: ink)
                        Text(seat)
                    }
                }
            }
            .font(brand.headingFont(size: headlineSize, weight: .heavy).monospacedDigit())
            .foregroundStyle(ink)
            .lineLimit(1)
        } else {
            // No seat to name: the type is the headline.
            Text(ticket.typeName ?? L10n.string("tickets.ticket"))
                .font(brand.headingFont(size: headlineSize, weight: .heavy))
                .foregroundStyle(ink)
                .lineLimit(1)
        }
    }

    private func smallCaps(_ text: String, ink: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .tracking(1.1)
            .textCase(.uppercase)
            .foregroundStyle(ink.opacity(0.82))
            .padding(.trailing, 5)
    }

    /// Under a seat, its type; without one, the ticket's place in the order,
    /// which tells one row from the next.
    private var meta: String? {
        if ticket.rowLabel != nil, ticket.seatLabel != nil { return ticket.typeName }
        return String(format: L10n.string("tickets.position %lld %lld"), position, total)
    }

    private var stub: some View {
        HStack(spacing: 4) {
            Image(systemName: "qrcode")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Color(red: 0.08, green: 0.08, blue: 0.1))
                .frame(width: 30, height: 30)
                // White like the code it stands for, whatever the brand:
                // a code is always dark on white. Its corner follows the
                // brand's, ringed in a breath of the accent as the web's tile.
                .background(Color.white, in: RoundedRectangle(cornerRadius: min(7, brand.radii.sm), style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: min(7, brand.radii.sm), style: .continuous)
                        .strokeBorder(brand.accentColor.opacity(0.18), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.14), radius: 1, y: 1)
                .opacity(ticket.checkedIn ? 0.35 : 1)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.sessionsSubduedText)
        }
        .accessibilityHidden(true)
    }
}

/// The ticket's outline: a rounded card with a round bite out of its top and
/// bottom edges where the face meets the stub.
private struct TicketStubOutline: Shape {
    let seamFromTrailing: CGFloat
    let notchRadius: CGFloat
    let cornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let card = Path(roundedRect: rect, cornerRadius: cornerRadius, style: .continuous)
        let x = rect.maxX - seamFromTrailing
        let diameter = notchRadius * 2
        var notches = Path()
        notches.addEllipse(in: CGRect(x: x - notchRadius, y: rect.minY - notchRadius, width: diameter, height: diameter))
        notches.addEllipse(in: CGRect(x: x - notchRadius, y: rect.maxY - notchRadius, width: diameter, height: diameter))
        return card.subtracting(notches)
    }
}

/// The perforation's line, top to bottom of its frame.
private struct TicketTear: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return path
    }
}

/// A stub lifts a touch under the finger, as the web's row does on hover.
private struct TicketStubPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

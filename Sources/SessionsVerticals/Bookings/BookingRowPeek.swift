import SwiftUI
import SessionsDesignSystem
import SessionsModels

// A press and hold on a booking in a list (My Sessions, an account's
// Upcoming and Past, a business account's Schedule) shows the session it
// opens, larger, on ``SessionsPeekCard`` — its cover edge to edge, the title,
// when, where and who leads it, and the class's opening lines — the same
// family as the booked page's own peeks (`SessionPeeks.swift`). Under it: the
// tap's own View session first, then where the booking leads (the
// business's page, the account there) and the way to the door. A tap on the
// row still opens what it did.

/// What a booking row knows of its session, for its peek. Built from the
/// row's own fields: nothing is fetched to draw it.
public struct BookingRowPeekContent {
    public var title: String
    public var start: Date?
    public var end: Date?
    /// Who the booking is with, said over the title in an app that spans
    /// businesses (Go); nil inside one business.
    public var businessName: String?
    public var locationName: String?
    public var locationAddress: String?
    public var instructors: [String]
    public var cover: BookingRowCard.Cover?
    /// A waitlist place, an offer or a check-in: said under the title. A
    /// plain confirmed place says nothing.
    public var status: BookingRowCard.Status?
    public var description: String?

    public init(
        title: String,
        start: Date?,
        end: Date? = nil,
        businessName: String? = nil,
        locationName: String? = nil,
        locationAddress: String? = nil,
        instructors: [String] = [],
        cover: BookingRowCard.Cover? = nil,
        status: BookingRowCard.Status? = nil,
        description: String? = nil
    ) {
        self.title = title
        self.start = start
        self.end = end
        self.businessName = businessName
        self.locationName = locationName
        self.locationAddress = locationAddress
        self.instructors = instructors
        self.cover = cover
        self.status = status
        self.description = description
    }

    /// "Thu, Dec 10 · 7:00 – 8:00 PM", in the rows' own format.
    var when: String? {
        guard let start else { return nil }
        return "\(SessionsDateFormat.shortDay(start)) · \(SessionsDateFormat.timeRange(start: start, end: end))"
    }

    @MainActor
    var place: SessionPlace? {
        guard let name = (locationName?.nilIfBlank ?? locationAddress?.nilIfBlank) else { return nil }
        return SessionPlace(name: name, address: locationAddress?.nilIfBlank, latitude: nil, longitude: nil)
    }
}

public extension View {
    /// A press and hold shows ``BookingRowPeek`` with `open` (View session,
    /// what the row's tap opens) leading its menu; then `openBusiness` and `openAccount` when given,
    /// and Directions and Copy address when the row knows the place.
    func bookingRowPeek(
        _ content: BookingRowPeekContent,
        isEnabled: Bool = true,
        open: (() -> Void)?,
        openBusiness: (() -> Void)? = nil,
        openAccount: (() -> Void)? = nil
    ) -> some View {
        modifier(BookingRowPeekModifier(
            content: content,
            isEnabled: isEnabled,
            open: open,
            openBusiness: openBusiness,
            openAccount: openAccount
        ))
    }
}

private struct BookingRowPeekModifier: ViewModifier {
    let content: BookingRowPeekContent
    let isEnabled: Bool
    let open: (() -> Void)?
    let openBusiness: (() -> Void)?
    let openAccount: (() -> Void)?

    @Environment(\.openURL) private var openURL

    func body(content row: Content) -> some View {
        // SwiftUI draws no peek without an item under it.
        let hasItems = open != nil || openBusiness != nil || openAccount != nil || content.place != nil
        row.sessionsPeek(isEnabled: isEnabled && hasItems) {
            if let open {
                Button(action: open) {
                    Label(L10n.string("peek.viewSession", table: .bookings), systemImage: "calendar")
                }
            }
            if let openBusiness {
                Button(action: openBusiness) {
                    Label(
                        content.businessName.map { L10n.format("peek.openBusiness %@", table: .bookings, $0) }
                            ?? L10n.string("peek.businessPage", table: .bookings),
                        systemImage: "storefront"
                    )
                }
            }
            if let openAccount {
                Button(action: openAccount) {
                    Label(L10n.string("discover.favoriteAccount", table: .discovery), systemImage: "person.crop.circle")
                }
            }
            if let place = content.place {
                Divider()
                ForEach(place.fact(openURL: openURL).menu) { item in
                    Button(action: item.action) { Label(item.title, systemImage: item.systemImage) }
                }
            }
        } preview: {
            BookingRowPeek(content: content)
        }
    }
}

/// The booked session, larger: its cover across the top, who it's with,
/// the title and when, then where, who leads it and the opening lines of
/// what it is.
public struct BookingRowPeek: View {
    let content: BookingRowPeekContent

    @Environment(\.brandTheme) private var brand

    public init(content: BookingRowPeekContent) {
        self.content = content
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let cover = content.cover {
                SessionsPeekMedia(height: 176) {
                    SessionCoverArt(cover, pointSize: 480)
                        .frame(width: SessionsPeekCard<EmptyView>.width, height: 176)
                        .clipped()
                }
            }
            SessionsPeekCaption(eyebrow: content.businessName, title: content.title, subtitle: content.when) {
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    if let status = content.status {
                        StatusBadge(status.label, tone: status.tone)
                            .fixedSize()
                            .padding(.bottom, SessionsSpacing.xs)
                    }
                    if let place = content.locationName?.nilIfBlank ?? content.locationAddress?.nilIfBlank {
                        line(place, systemImage: "mappin.and.ellipse")
                    }
                    if !content.instructors.isEmpty {
                        line(content.instructors.listedNames(locale: L10n.locale), systemImage: "person")
                    }
                    if let description = content.description?.nilIfBlank {
                        Text(description)
                            .font(SessionsTypography.body)
                            .foregroundStyle(brand.surfacePrimaryText)
                            .lineLimit(4)
                            .padding(.top, SessionsSpacing.sm)
                    }
                }
                .padding(.top, SessionsSpacing.xs)
            }
        }
    }

    private func line(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(SessionsTypography.rowSubtitle)
            .foregroundStyle(brand.surfacePrimaryTextSubdued)
            .lineLimit(2)
    }
}

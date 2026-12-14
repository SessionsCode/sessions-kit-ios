import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// The business page's place switcher — the native counterpart of the web's
/// `PublicPlaceSwitcher`: the name of the place the page is for ("Downtown",
/// "All locations", "5 Harbour Yoga locations") behind its colour dot (else a map
/// pin), that opens a half-height sheet of the others. Rows carry each
/// place's colour dot (a business's own locations) or mark (a business's
/// brand icon), a street line and a marker like "Near you", grouped under
/// their headings ("Florida", "More from Harbour Yoga"); the current one is
/// checked.
///
/// A location row is a selection the host keeps (`onSelect`, nil: "All
/// locations"); a row for another business (`businessHandle`) opens that
/// business through `onOpenBusiness`.
public struct PublicPlaceSwitcher: View {
    /// Where it sits: under a navigation title (`.plain`, which takes the
    /// host's type and tint) or in the hero's secondary line (`.hero`, the
    /// name in bold in the hero's ink — the web's `HeroPlaceInline`).
    public enum Style: Sendable, Hashable {
        case plain
        case hero(dark: Bool)
    }

    private let data: PublicPlaceSwitcherData
    private let style: Style
    private let onSelect: @MainActor (ID?) -> Void
    private let onOpenBusiness: (@MainActor (_ handle: String, _ name: String) -> Void)?
    private let onOpenOrganization: (@MainActor (_ handle: String, _ name: String) -> Void)?

    @State private var isPresented = false

    public init(
        _ data: PublicPlaceSwitcherData,
        style: Style = .plain,
        onSelect: @MainActor @escaping (ID?) -> Void,
        onOpenBusiness: (@MainActor (_ handle: String, _ name: String) -> Void)? = nil,
        onOpenOrganization: (@MainActor (_ handle: String, _ name: String) -> Void)? = nil
    ) {
        self.data = data
        self.style = style
        self.onSelect = onSelect
        self.onOpenBusiness = onOpenBusiness
        self.onOpenOrganization = onOpenOrganization
    }

    public var body: some View {
        Button {
            isPresented = true
        } label: {
            chip
        }
        .buttonStyle(.plain)
        .sessionsAnimation(value: data.currentName)
        .accessibilityLabel(Text(verbatim: data.currentName == data.label ? data.label : "\(data.currentName), \(data.label)"))
        .sheet(isPresented: $isPresented) {
            PublicPlaceSheet(data: data) { place in
                isPresented = false
                if let handle = place.organizationHandle {
                    onOpenOrganization?(handle, place.name)
                } else if let handle = place.businessHandle {
                    if !place.isCurrent { onOpenBusiness?(handle, place.name) }
                } else {
                    onSelect(place.id)
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    @ViewBuilder
    private var chip: some View {
        switch style {
        case .plain:
            label(ink: nil)
        case .hero(let dark):
            let ink: Color = dark ? .black : .white
            label(ink: ink)
                .font(SessionsTypography.rowTitleStrong)
                .foregroundStyle(ink)
                .shadow(color: .black.opacity(dark ? 0 : 0.25), radius: 6, y: 1)
                .frame(minHeight: 32)
                // The line is short; the touch target isn't.
                .contentShape(Rectangle().inset(by: -6))
        }
    }

    private func label(ink: Color?) -> some View {
        HStack(spacing: ink == nil ? SessionsSpacing.xs : 7) {
            if let marker = data.currentMarker {
                PlaceDot(marker, size: ink == nil ? 9 : 10, ink: ink ?? .primary)
            } else {
                glyph("mappin.and.ellipse", ink: ink)
            }
            Text(data.currentName)
                .lineLimit(1)
                .truncationMode(.tail)
                // A place swap rolls the name rather than snapping it.
                .contentTransition(.opacity)
            glyph("chevron.down", ink: ink)
                .fontWeight(.semibold)
        }
    }

    /// A small glyph: the host's style under a title, the ink at 70% in the
    /// hero, as the web's `HeroPlaceInline > svg`.
    @ViewBuilder
    private func glyph(_ name: String, ink: Color?) -> some View {
        let image = Image(systemName: name).imageScale(.small)
        if let ink {
            image.foregroundStyle(ink.opacity(0.7))
        } else {
            image
        }
    }
}

/// The switcher's sheet: "All locations" first, then each group of places.
private struct PublicPlaceSheet: View {
    @Environment(\.dismiss) private var dismiss
    let data: PublicPlaceSwitcherData
    let onChoose: @MainActor (PublicPlaceSwitcherData.Place) -> Void
    /// The dot column's width, scaled as `PlaceDot` scales its dot, so a
    /// blank holds exactly a dot's room.
    @ScaledMetric(relativeTo: .caption) private var dotWidth: CGFloat = 10

    /// How the rows lead. Each row draws its own mark: a business's own
    /// location its colour dot, a brand's other business its icon (else a
    /// pin tile). A list with an icon anywhere sets every mark in the icon's
    /// square, the dot centred in it, so the names share one edge; a list of
    /// dots alone keeps them small. Rows with neither hold the column with a
    /// blank — never a grey dot that reads as a location. The web's
    /// `PublicPlaceSwitcher`.
    private enum MarkColumn { case none, dot, square }

    private var column: MarkColumn {
        if data.showsMarks { return .square }
        if data.showsDots { return .dot }
        return .none
    }

    private static let markSquare: CGFloat = 36

    var body: some View {
        NavigationStack {
            List {
                if let all = data.all {
                    Section {
                        row(all, glyph: "square.grid.2x2", isAll: true)
                    }
                }
                ForEach(Array(data.sections.enumerated()), id: \.offset) { _, section in
                    Section {
                        ForEach(section.places) { place in
                            row(place, glyph: "mappin.and.ellipse")
                        }
                    } header: {
                        if let heading = section.heading {
                            Text(heading)
                        }
                    }
                }
            }
            .navigationTitle(data.label)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                // A way out besides the swipe, for VoiceOver and Switch Control.
                // In the sheet's own ink: the accent is for the current row.
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                        .tint(.primary)
                }
            }
        }
        // Opaque, so the rows' second lines keep their contrast over a
        // bright hero photo instead of washing out on the glass.
        .presentationBackground(Color.sessionsSecondaryBackground)
    }

    private func row(_ place: PublicPlaceSwitcherData.Place, glyph: String, isAll: Bool = false) -> some View {
        Button {
            onChoose(place)
        } label: {
            // A list of dots alone sets each dot on its name's line, rather
            // than between the name and the street below it.
            HStack(alignment: column == .dot ? .firstTextBaseline : .center, spacing: SessionsSpacing.md) {
                mark(place, glyph: glyph, isAll: isAll)
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name)
                        .font(SessionsTypography.rowTitle)
                        .lineLimit(1)
                    // The street (or a city, or "3 locations"), then the
                    // marker ("Near you") on the same line, so it never
                    // squeezes the name.
                    HStack(spacing: SessionsSpacing.sm) {
                        if let detail = place.detail, !detail.isEmpty {
                            Text(detail)
                                .font(SessionsTypography.caption)
                                .foregroundStyle(Color.sessionsSubduedText)
                        }
                        if let badge = place.badge {
                            Text(badge)
                                .font(SessionsTypography.captionSmall.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                // The accent as a tint, the text in the
                                // sheet's own ink: legible on any brand.
                                .background(Color.accentColor.opacity(0.22), in: Capsule())
                                .foregroundStyle(.primary)
                        }
                    }
                }
                Spacer(minLength: SessionsSpacing.sm)
                if place.isCurrent {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.accentColor)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The current place: a faint accent fill as well as its check, over
        // the row's own (opaque) surface.
        .listRowBackground(place.isCurrent ? AnyView(Self.selectedFill) : nil)
        .accessibilityAddTraits(place.isCurrent ? .isSelected : [])
    }

    private static var selectedFill: some View {
        ZStack {
            Self.rowSurface
            Color.accentColor.opacity(0.12)
        }
    }

    /// An inset-grouped list row's own surface.
    private static var rowSurface: Color {
        #if canImport(UIKit)
        Color(uiColor: .secondarySystemGroupedBackground)
        #else
        Color.sessionsSecondaryBackground
        #endif
    }

    @ViewBuilder
    private func mark(_ place: PublicPlaceSwitcherData.Place, glyph: String, isAll: Bool) -> some View {
        switch column {
        case .none:
            EmptyView()
        case .dot:
            // An invisible line of the name's type gives the column that
            // line's height and baseline; the dot is centred on it. A row
            // without a dot ("All locations", a brand's business) keeps the
            // column blank, so the names line up.
            Text(verbatim: "\u{200B}")
                .font(SessionsTypography.rowTitle)
                .frame(width: dotWidth)
                .overlay {
                    if !isAll, let marker = place.marker {
                        PlaceDot(marker)
                    }
                }
                .accessibilityHidden(true)
        case .square:
            Group {
                if !isAll, let marker = place.marker {
                    // A location's dot, centred in the icons' square.
                    PlaceDot(marker)
                        .frame(width: Self.markSquare, height: Self.markSquare)
                } else if place.imageURL != nil {
                    Avatar(name: place.name, url: place.imageURL, size: Self.markSquare, rounded: true, brandFill: true)
                } else {
                    Image(systemName: glyph)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.sessionsSubduedText)
                        .frame(width: Self.markSquare, height: Self.markSquare)
                        .background(Color.sessionsTertiaryBackground, in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .accessibilityHidden(true)
        }
    }
}

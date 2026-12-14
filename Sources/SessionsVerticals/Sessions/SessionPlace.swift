import SwiftUI
import MapKit
import SessionsDesignSystem
#if canImport(UIKit)
import UIKit
#endif

/// Where a session happens, as its fact row: the place's name, its address
/// under it, and a tap into Maps. A long press offers Google Maps and
/// copying the address. The web's location row; the page draws no map of
/// its own.
@MainActor
struct SessionPlace {
    let name: String
    let address: String?
    let latitude: Double?
    let longitude: Double?

    func fact(openURL: OpenURLAction) -> SessionFact {
        var menu = [
            SessionFact.MenuItem(title: L10n.string("sessionDetail.openAppleMaps"), systemImage: "map") {
                openInAppleMaps(openURL: openURL)
            },
            SessionFact.MenuItem(title: L10n.string("sessionDetail.openGoogleMaps"), systemImage: "globe") {
                openInGoogleMaps(openURL: openURL)
            },
        ]
        #if canImport(UIKit)
        if let address, !address.isEmpty {
            menu.append(SessionFact.MenuItem(title: L10n.string("sessionDetail.copyAddress"), systemImage: "doc.on.doc") {
                UIPasteboard.general.string = "\(name), \(address)"
                ToastCenter.shared.show(.success(L10n.string("sessionDetail.addressCopied")))
            })
        }
        #endif
        return SessionFact(
            id: "place",
            systemImage: "mappin.and.ellipse",
            title: Text(name),
            subtitle: address,
            action: { openInAppleMaps(openURL: openURL) },
            menu: menu,
            // The web's map pin, a teardrop with its dot, as Android's
            // Place glyph draws it too — not SF's pushpin.
            leading: AnyView(SessionMapPinGlyph())
        )
    }

    /// What Voice Control answers to on the check-in card (WCAG 2.5.3): the
    /// address it shows, then its street line alone ("100 Harbour St" from
    /// "100 Harbour St, Ottawa, ON"), the place's name, and the spoken
    /// "Directions to …". The first is the name Voice Control shows.
    var inputLabelStrings: [String] {
        var labels: [String] = []
        if let address = address?.nilIfBlank {
            labels.append(address)
            // The street line as the card draws it.
            labels.append(Self.addressLines(address, name: name).street)
        }
        if let name = name.nilIfBlank {
            labels.append(name)
            labels.append(L10n.format("sessionDetail.directionsTo %@", name))
        }
        var seen = Set<String>()
        return labels.filter { seen.insert($0).inserted }
    }

    var inputLabels: [Text] { inputLabelStrings.map { Text($0) } }

    /// The address as the check-in card draws it: the street line ("390 Bank
    /// St"), then the rest ("Ottawa, ON K2P 1Y5"). With no address, the
    /// place's name alone.
    var addressLines: (street: String, locality: String?) {
        Self.addressLines(address, name: name)
    }

    nonisolated static func addressLines(_ address: String?, name: String) -> (street: String, locality: String?) {
        guard let address = address?.trimmingCharacters(in: .whitespacesAndNewlines), !address.isEmpty else {
            return (name, nil)
        }
        var parts = address.split(whereSeparator: { $0 == "," || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !parts.isEmpty else { return (name, nil) }
        // "390, rue Bank, Ottawa": a civic number set off by a comma, as
        // Québec writes it, stays with its street.
        if parts.count > 1, parts[0].range(of: #"^\d+[A-Za-z]?$"#, options: .regularExpression) != nil {
            parts[0] = "\(parts[0]), \(parts[1])"
            parts.remove(at: 1)
        }
        let rest = parts.dropFirst().joined(separator: ", ")
        return (parts[0], rest.isEmpty ? nil : rest)
    }

    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    func openInAppleMaps(openURL: OpenURLAction) {
        if let coordinate {
            let item = MKMapItem(location: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude), address: nil)
            item.name = name
            item.openInMaps()
        } else if let query, let url = URL(string: "http://maps.apple.com/?q=\(query)") {
            openURL(url)
        }
    }

    private func openInGoogleMaps(openURL: OpenURLAction) {
        let target: String
        if let coordinate {
            target = "\(coordinate.latitude),\(coordinate.longitude)"
        } else if let query {
            target = query
        } else {
            return
        }
        if let url = URL(string: "https://www.google.com/maps/search/?api=1&query=\(target)") { openURL(url) }
    }

    /// The name and address, URL-encoded, for when there are no coordinates.
    private var query: String? {
        let parts = [name, address].compactMap { $0 }.filter { !$0.isEmpty }
        guard !parts.isEmpty else { return nil }
        // `&`, `+`, `#` and `=` would end or split the query ("Smith & Co Arena").
        return parts.joined(separator: ", ")
            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+#=")))
    }
}

/// The check-in step's place: its address, and a small map of it that opens
/// Maps, with a menu to open it in Maps or copy the address — the web's
/// strong check-in row.
struct CheckInPlaceCard: View {
    let place: SessionPlace

    @Environment(\.openURL) private var openURL
    @Environment(\.brandTheme) private var brand

    var body: some View {
        // One card under the step's time: a small map on top, then a pin and
        // the address with ⋯ (Open in Maps, Copy address). The card itself
        // opens Maps — the web's `CheckInPlaceCard`.
        VStack(alignment: .leading, spacing: 0) {
            if let coordinate = place.coordinate {
                Map(initialPosition: .camera(MapCamera(centerCoordinate: coordinate, distance: 900)), interactionModes: []) {
                    Marker(place.name, coordinate: coordinate)
                }
                .allowsHitTesting(false)
                .frame(height: 112)
                .accessibilityHidden(true)
            }
            // The pin leads the address's first line in the cards' leading
            // column, as the payment card's mark does; the ⋯ sits on that line.
            HStack(alignment: .top, spacing: SessionsSpacing.sm) {
                Image(systemName: "mappin.circle.fill")
                    .foregroundStyle(brand.accentTextColor)
                    .frame(width: SessionsResourceCard.leadingColumn, height: SessionsResourceCard.lineHeight)
                    .accessibilityHidden(true)
                // The street on its own line, the city and postcode under it,
                // quieter: a long address reads at a glance rather than
                // wrapping mid-postcode.
                VStack(alignment: .leading, spacing: 1) {
                    Text(place.addressLines.street)
                        .font(SessionsTypography.rowSubtitle.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    if let locality = place.addressLines.locality {
                        Text(locality)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                            // Two, not one: at larger text sizes, or with
                            // "Ottawa (Ontario) K2P 1Y5", one line cut the
                            // postcode — what the split is there to keep.
                            .lineLimit(2)
                    }
                }
                    .frame(maxWidth: .infinity, minHeight: SessionsResourceCard.lineHeight, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    // The card's tap, spoken: "Directions to Studio A", then
                    // the address. The ⋯ beside it stays its own button.
                    .accessibilityLabel(Text(L10n.format("sessionDetail.directionsTo %@", place.name)))
                    .accessibilityValue(Text(place.address?.nilIfBlank ?? ""))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint(Text(L10n.string("sessionDetail.openAppleMaps")))
                    // Voice Control answers to what the card shows ("Tap 123
                    // Harbour St"), and to the place's name and the spoken label.
                    .accessibilityInputLabels(place.inputLabels)
                    .accessibilityAction { place.openInAppleMaps(openURL: openURL) }
                Menu {
                    ForEach(place.fact(openURL: openURL).menu) { item in
                        Button(action: item.action) { Label(item.title, systemImage: item.systemImage) }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(SessionsTypography.rowSubtitle.weight(.semibold))
                        .foregroundStyle(brand.surfacePrimaryTextSubdued)
                        .frame(width: 44, height: SessionsResourceCard.lineHeight + 2 * SessionsResourceCard.verticalPadding)
                        .contentShape(Rectangle().inset(by: -2))
                        .padding(.vertical, -SessionsResourceCard.verticalPadding)
                }
                .accessibilityLabel(L10n.string("sessionDetail.addressOptions"))
            }
            .padding(.vertical, SessionsResourceCard.verticalPadding)
            .padding(.leading, SessionsResourceCard.leadingPadding)
        }
        .sessionsResourceCard()
        .onTapGesture { place.openInAppleMaps(openURL: openURL) }
        // A group, not a button: as one unnamed button around the ⋯ menu,
        // VoiceOver read the card as "Button" with no name.
        .accessibilityElement(children: .contain)
    }
}

/// The location row's glyph: the web session sheet's `PinIcon` path (a
/// teardrop around its dot, on a 16-unit grid with a 1.5 stroke), drawn at
/// the row glyphs' 20 points with the stroke SF Symbols' regular weight
/// has there, so it sits with the clock and the banknote as one set.
struct SessionMapPinGlyph: View {
    /// Grows with Dynamic Type as the other rows' symbols do, up to the
    /// leading column.
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 20

    var body: some View {
        let side = min(size, sessionDetailLeadingColumn - 6)
        SessionMapPinShape()
            .stroke(style: StrokeStyle(lineWidth: 1.6 * side / 20, lineCap: .round, lineJoin: .round))
            .foregroundStyle(.primary)
            .frame(width: side, height: side)
    }
}

private struct SessionMapPinShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 16
        let o = CGPoint(x: rect.midX - 8 * s, y: rect.midY - 8 * s)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + x * s, y: o.y + y * s) }
        var path = Path()
        // M8 1.5 C5.24 1.5 3 3.74 3 6.5 c0 3.5 5 8 5 8 s5-4.5 5-8 c0-2.76-2.24-5-5-5Z
        path.move(to: p(8, 1.5))
        path.addCurve(to: p(3, 6.5), control1: p(5.24, 1.5), control2: p(3, 3.74))
        path.addCurve(to: p(8, 14.5), control1: p(3, 10), control2: p(8, 14.5))
        path.addCurve(to: p(13, 6.5), control1: p(8, 14.5), control2: p(13, 10))
        path.addCurve(to: p(8, 1.5), control1: p(13, 3.74), control2: p(10.76, 1.5))
        path.closeSubpath()
        path.addEllipse(in: CGRect(x: o.x + (8 - 1.75) * s, y: o.y + (6.5 - 1.75) * s, width: 3.5 * s, height: 3.5 * s))
        return path
    }
}

import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// `Lineup` as the buyer apps select it: who performs, in running order — the
/// web's `LineupData`. Decodes the GraphQL selection
/// `lineup { presentation sets { id headliner artists { id name image { url thumbhash } metadata { name values } } } }`.
public struct Lineup: Decodable, Sendable, Hashable {
    public struct Artist: Decodable, Sendable, Hashable, Identifiable {
        public struct MetadataEntry: Decodable, Sendable, Hashable {
            public let name: String
            public let values: [String]
        }

        public struct Photo: Decodable, Sendable, Hashable {
            public let url: String
            public let thumbhash: String?
        }

        public let id: String
        public let name: String
        /// Their photo; without one the row shows no avatar at all.
        public let image: Photo?
        public let metadata: [MetadataEntry]

        /// Their `sessions.social.*` links, in catalog order.
        public var links: [SocialLink] {
            SocialLinks.items(from: metadata.map { ($0.name, $0.values) })
        }
    }

    public struct Set: Decodable, Sendable, Hashable, Identifiable {
        public let id: String
        public let headliner: Bool
        public let artists: [Artist]
    }

    /// `lineup` for a concert or club night, `cast` for theatre — the server
    /// picks from the activity's type.
    public let presentation: String
    public let sets: [Set]

    /// "Lineup" / "Cast".
    public var heading: String {
        presentation == "cast" ? L10n.string("lineup.heading.cast") : L10n.string("lineup.heading.lineup")
    }
}

/// Who performs, as one row on the page — "Lineup" over the first names on
/// the bill ("VELVET NOISE, LUNAVALE +4"), beside a stack of their photos in
/// the same order — that opens the whole bill in a sheet of its own, the way
/// a music app credits an album's artists: the web's `Lineup` row. The stack
/// leads with the artists who have a photo, so a bill whose opener has none
/// still shows faces; a bill with no photos at all shows their initials.
public struct LineupSection: View {
    let lineup: Lineup
    let origin: URL

    @Environment(\.brandTheme) private var brand
    @State private var showsBill = false

    public init(lineup: Lineup, origin: URL) {
        self.lineup = lineup
        self.origin = origin
    }

    /// The order the row pictures and names its artists, so the first name is
    /// the first face: headliners first, then artists with a photo, then the
    /// rest, each group in running order and each artist once — the web's
    /// `lineupRowArtists`.
    var rowArtists: [Lineup.Artist] {
        var seen = Swift.Set<String>()
        let billed = lineup.sets.flatMap { set in set.artists.map { (artist: $0, headliner: set.headliner) } }
            .filter { seen.insert($0.artist.id).inserted }
        func rank(_ entry: (artist: Lineup.Artist, headliner: Bool)) -> Int {
            (entry.headliner ? 0 : 2) + (entry.artist.image != nil ? 0 : 1)
        }
        return (0...3).flatMap { group in billed.filter { rank($0) == group }.map(\.artist) }
    }

    /// The first two of ``rowArtists`` by name and the others as "+4" —
    /// "VELVET NOISE, LUNAVALE +4", the web's `lineupRowNames`. Names sell a
    /// night out; a count alone sent the buyer into the sheet to learn who was
    /// playing.
    var rowNames: (names: String, more: Int) {
        let ordered = rowArtists.map(\.name)
        return (ordered.prefix(2).joined(separator: ", "), max(0, ordered.count - 2))
    }

    public var body: some View {
        let stacked = Array(rowArtists.prefix(4))
        SessionsCard(padding: SessionsSpacing.md) {
            Button {
                showsBill = true
            } label: {
                HStack(spacing: SessionsSpacing.md) {
                    HStack(spacing: -14) {
                        ForEach(stacked) { artist in
                            Avatar(
                                name: artist.name,
                                url: artist.image.flatMap { URL(string: $0.url, relativeTo: origin)?.absoluteURL },
                                thumbHash: artist.image?.thumbhash,
                                size: 32
                            )
                            .padding(2)
                            .background(Circle().fill(brand.surfacePrimaryBackground))
                        }
                    }
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(lineup.heading)
                            .font(SessionsTypography.rowTitle)
                            .foregroundStyle(.primary)
                        // The names ellipsize; the "+4" never does, since it
                        // is the one part that says there is more to open.
                        let names = rowNames
                        HStack(spacing: 4) {
                            Text(names.names).lineLimit(1)
                            if names.more > 0 {
                                Text(verbatim: "+\(names.more)").fixedSize()
                            }
                        }
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.sessionsSubduedText)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
        }
        .sheet(isPresented: $showsBill) {
            NavigationStack {
                ScrollView {
                    LineupList(lineup: lineup, origin: origin)
                        .padding(.horizontal, SessionsSpacing.lg)
                        .padding(.vertical, SessionsSpacing.sm)
                }
                .brandedSheetSurface(brand)
                .navigationTitle(lineup.heading)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    SessionsCloseToolbarItem { showsBill = false }
                }
            }
            .presentationDetents([.medium, .large])
            .brandedSheet(brand)
        }
    }
}

/// The whole bill, in the sheet the lineup row opens, laid out like a printed
/// bill, one artist per row: their photo, their name, and under it a small
/// row of their links (muted glyphs that take their brand colour while
/// pressed, named "LUNAVALE on Spotify" for VoiceOver). Artists playing back to
/// back share a set, the later ones prefixed "b2b"; a headliner's set carries
/// a small "Headliner" eyebrow and a larger photo and name. When any artist has
/// a photo, one without gets their initials in its place so every name starts
/// on the same line; a bill with no photos at all reads as plain type.
struct LineupList: View {
    let lineup: Lineup
    let origin: URL

    var body: some View {
        let anyPhoto = lineup.sets.contains { $0.artists.contains { $0.image != nil } }
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lineup.sets.enumerated()), id: \.element.id) { index, set in
                if index > 0 { Divider() }
                LineupSetRow(set: set, origin: origin, initialsStandIn: anyPhoto)
                    .padding(.vertical, SessionsSpacing.sm)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct LineupSetRow: View {
    let set: Lineup.Set
    let origin: URL
    let initialsStandIn: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if set.headliner {
                Text(L10n.string("lineup.headliner").uppercased())
                    .font(.caption2.weight(.semibold))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
            }
            // One artist per row: their photo when they have one, their name, and
            // under the name a small row of their links, so each artist reads
            // as one unit and a b2b set stacks those units close together.
            ForEach(Array(set.artists.enumerated()), id: \.element.id) { index, artist in
                HStack(alignment: .center, spacing: 12) {
                    // Initials stand in for a missing photo only when others
                    // have one, so a lineup without photos reads as plain type.
                    if artist.image != nil || initialsStandIn {
                        Avatar(
                            name: artist.name,
                            url: artist.image.flatMap { URL(string: $0.url, relativeTo: origin)?.absoluteURL },
                            thumbHash: artist.image?.thumbhash,
                            size: set.headliner ? 52 : 40
                        )
                        // The name beside it is the label.
                        .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            if index > 0 {
                                Text(L10n.string("lineup.b2b"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text(artist.name)
                                .font(set.headliner ? .title2.weight(.bold) : .body.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if !artist.links.isEmpty {
                            HStack(spacing: 0) {
                                ForEach(artist.links) { link in
                                    LineupLinkButton(link: link, artistName: artist.name, origin: origin)
                                }
                            }
                            // The glyphs' own padding pulled back, so the first
                            // lines up with the name's first letter.
                            .padding(.leading, -3)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 2)
            }
        }
    }
}

/// One link glyph: the bundled vector mark for a music platform, the hosted
/// raster for the social ones, a globe for a website.
private struct LineupLinkButton: View {
    let link: SocialLink
    let artistName: String
    let origin: URL

    @Environment(\.displayScale) private var displayScale
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            openURL(link.url)
        } label: {
            // A small row nested under the name, glyphs 6pt apart, so the
            // targets are compact.
            glyph
                .frame(width: 14, height: 14)
                .frame(width: 20, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(LineupGlyphButtonStyle())
        .accessibilityLabel(Text(L10n.format("lineup.artistLink %@ %@", artistName, link.label)))
    }

    @ViewBuilder
    private var glyph: some View {
        let fallback = Image(systemName: link.platform == "website" ? "globe" : "link")
            .font(.system(size: 15))
            .foregroundStyle(.primary)
        if let name = SocialLinks.bundledIconName(platform: link.platform) {
            Image.sessionsBrandGlyph(name).resizable().scaledToFit()
        } else if let url = SocialLinks.iconURL(platform: link.platform, origin: origin, pointSize: 18, scale: displayScale) {
            AsyncImage(url: url, scale: displayScale) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFit()
                } else if phase.error != nil {
                    fallback
                } else {
                    Color.clear
                }
            }
        } else {
            fallback
        }
    }
}

/// The web's muted icon row: monochrome at rest, brand colour while pressed.
private struct LineupGlyphButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .saturation(configuration.isPressed ? 1 : 0)
            .opacity(configuration.isPressed ? 1 : 0.55)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

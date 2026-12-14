import SwiftUI

/// A music service a playlist or song lives on: the three the Music app and
/// Cue link to.
public enum MusicService: String, Codable, Sendable, Hashable, CaseIterable {
    case spotify, appleMusic, youtube

    /// The service's name, as each service writes it (never translated).
    public var name: String {
        switch self {
        case .spotify: "Spotify"
        case .appleMusic: "Apple Music"
        case .youtube: "YouTube"
        }
    }
}

/// A service's own mark: Spotify's and Apple Music's from the brand glyphs,
/// YouTube's red tile and play triangle drawn here. Cue's music rows and a
/// session's playlist row draw it alike.
public struct MusicServiceMark: View {
    let service: MusicService
    var size: CGFloat

    public init(service: MusicService, size: CGFloat = 24) {
        self.service = service
        self.size = size
    }

    public var body: some View {
        Group {
            switch service {
            case .spotify:
                Image.sessionsBrandGlyph("social-spotify").resizable()
            case .appleMusic:
                Image.sessionsBrandGlyph("social-apple-music").resizable()
            case .youtube:
                RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                    .fill(Color(red: 1, green: 0, blue: 0))
                    .overlay {
                        Image(systemName: "play.fill")
                            .font(.system(size: size * 0.42, weight: .bold))
                            .foregroundStyle(.white)
                    }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

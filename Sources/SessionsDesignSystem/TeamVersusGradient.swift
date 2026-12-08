import SwiftUI

/// Two sides' colours facing each other: the home colour holds the leading
/// fifth, the away colour the trailing fifth, and the two blend across the
/// middle on a slight slant. The one team-v-team paint every big matchup
/// draws — a fixture's cover at full strength, its card and ScoreKeep's
/// summary as a light tint (`.opacity` or a mask over it) — mirroring the
/// web's `linear-gradient(in oklab 100deg, home 0 22%, away 78% 100%)` and
/// Android's `teamVersusBrush`.
public struct TeamVersusGradient: View {
    private let home: Color
    private let away: Color

    public init(home: Color, away: Color) {
        self.home = home
        self.away = away
    }

    public var body: some View {
        LinearGradient(
            stops: [
                .init(color: home, location: 0),
                .init(color: home, location: 0.22),
                .init(color: away, location: 0.78),
                .init(color: away, location: 1),
            ],
            startPoint: UnitPoint(x: 0, y: 0.4),
            endPoint: UnitPoint(x: 1, y: 0.6)
        )
    }
}

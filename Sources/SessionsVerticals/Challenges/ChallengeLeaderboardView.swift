import SwiftUI
import SessionsDesignSystem

/// The challenge's board, as the web's details page draws it: the viewer's own
/// row lifted out and pinned above (with a "You" chip), then everyone else,
/// ranked, tied continuation rows in a hollow disc, the podium on an accent
/// tint and first place in the leader's colours. Hidden entirely when the
/// challenge keeps no public board.
struct ChallengeLeaderboardSection: View {
    let challenge: ChallengeDetail
    let registration: ChallengeViewerRegistration?

    var body: some View {
        let pinned = registration?.entry
        let entries = ChallengeBoardEntry.without(pinned, in: challenge.leaderboard)
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            SectionHeader(L10n.Challenges.leaderboardHeading)
            if let pinned {
                ChallengeSelfCard(
                    entry: pinned,
                    completed: registration?.completed == true,
                    goal: challenge.sessionCount,
                    appearance: challenge.appearance
                )
            }
            if !entries.isEmpty {
                ChallengeBoard(entries: entries, appearance: challenge.appearance)
            } else if pinned == nil {
                ChallengeBoardEmpty()
            }
        }
    }
}

/// The ranked rows, one card.
struct ChallengeBoard: View {
    let entries: [ChallengeBoardEntry]
    let appearance: ChallengeAppearance

    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                let startsGroup = index == 0 || entry.rank != entries[index - 1].rank
                HStack(spacing: SessionsSpacing.md) {
                    ChallengeRankDisc(
                        rank: entry.rank,
                        style: startsGroup ? (entry.rank <= 3 ? .highlight : .plain) : .tie,
                        appearance: appearance
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.name)
                            .font(SessionsTypography.rowTitle)
                            .foregroundStyle(brand.surfacePrimaryText)
                            .lineLimit(1)
                        Text(L10n.Challenges.leaderboardCount(vocabulary, entry.completedSessionCount))
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                    Spacer(minLength: SessionsSpacing.sm)
                    if entry.completed {
                        Image(systemName: "checkmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(appearance.finished.on)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(appearance.finished.base))
                            .accessibilityLabel(L10n.Challenges.completedTag)
                    }
                }
                .padding(.vertical, SessionsSpacing.sm + 2)
                .padding(.horizontal, SessionsSpacing.md)
                .accessibilityElement(children: .combine)
                if index < entries.count - 1 {
                    // Inset to start at the name, so the rank column reads as
                    // one unbroken group across a tie.
                    Divider().padding(.leading, SessionsSpacing.md + 32 + SessionsSpacing.md)
                }
            }
        }
        .sessionsCardSurface(padding: 0)
    }
}

/// A board with nobody on it yet.
struct ChallengeBoardEmpty: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary

    var body: some View {
        VStack(spacing: SessionsSpacing.sm) {
            Image(systemName: "trophy")
                .font(.title2)
                .foregroundStyle(brand.accentTextColor)
                .accessibilityHidden(true)
            Text(L10n.Challenges.leaderboardEmpty(vocabulary))
                .font(SessionsTypography.rowSubtitle)
                .foregroundStyle(Color.sessionsSubduedText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, SessionsSpacing.lg)
        .sessionsCardSurface()
    }
}

/// A row's rank number on its disc.
struct ChallengeRankDisc: View {
    enum Style { case plain, highlight, tie }

    let rank: Int
    let style: Style
    let appearance: ChallengeAppearance
    var size: CGFloat = 32

    @Environment(\.brandTheme) private var brand

    var body: some View {
        let accent = appearance.accent ?? brand.accentColor
        let leader = rank == 1 && style == .highlight ? appearance.leader : nil
        Text("\(rank)")
            .font(.system(size: size * 0.42, weight: style == .tie ? .medium : .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(leader?.on ?? (style == .tie ? Color.sessionsSubduedText : brand.surfacePrimaryText))
            .frame(width: size, height: size)
            .background {
                switch style {
                case .tie:
                    Circle().strokeBorder(brand.surfacePrimaryText.opacity(0.12), lineWidth: 1)
                case .plain:
                    Circle().fill(brand.surfacePrimaryText.opacity(0.06))
                case .highlight:
                    if let leader {
                        Circle().fill(LinearGradient(colors: [leader.base, leader.secondary], startPoint: .topLeading, endPoint: .bottomTrailing))
                    } else {
                        Circle().fill(accent.opacity(0.22))
                    }
                }
            }
    }
}

/// The finisher's minted medal — the challenge's finished (or winning)
/// material, carrying their rank when they have one.
struct ChallengeMedallion: View {
    let material: ChallengeAppearance.Material
    let rank: Int?
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [material.base, material.secondary], startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle()
                .strokeBorder(Color.white.opacity(0.45), lineWidth: max(1, size / 22))
                .padding(size * 0.08)
            if let rank {
                Text("\(rank)")
                    .font(.system(size: size * 0.4, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(material.on)
            } else {
                Image(systemName: "star.fill")
                    .font(.system(size: size * 0.38, weight: .bold))
                    .foregroundStyle(material.on)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: material.base.opacity(0.35), radius: size / 10, y: size / 20)
        .accessibilityHidden(true)
    }
}

/// The viewer's own row, pinned above the board: minted in the finished (or
/// winning) material once they've finished, the brand accent with a plain
/// rank disc while they're still climbing.
struct ChallengeSelfCard: View {
    let entry: ChallengeViewerEntry
    let completed: Bool
    let goal: Int
    let appearance: ChallengeAppearance

    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary

    var body: some View {
        let accent = appearance.accent ?? brand.accentColor
        let material = appearance.finish(won: entry.won)
        let tint = completed ? material.base : accent
        HStack(spacing: SessionsSpacing.md) {
            if completed {
                ChallengeMedallion(material: material, rank: entry.rank)
            } else {
                Text("\(entry.rank)")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(entry.rank == 1 ? (appearance.leader?.on ?? accent) : accent)
                    .frame(width: 44, height: 44)
                    .background {
                        if entry.rank == 1, let leader = appearance.leader {
                            Circle().fill(leader.base)
                        } else {
                            Circle().fill(accent.opacity(0.14))
                        }
                    }
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: SessionsSpacing.sm) {
                    Text(entry.name)
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(brand.surfacePrimaryText)
                        .lineLimit(1)
                    Text(L10n.Challenges.youChip)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, SessionsSpacing.sm)
                        .padding(.vertical, 2)
                        .background(brand.radii.roundShape.fill(accent.opacity(0.14)))
                }
                if goal > 0 {
                    Text(completed
                        ? L10n.Challenges.selfCardDetail(vocabulary, completed: min(entry.completedSessionCount, goal), goal: goal)
                        : L10n.Challenges.selfCardProgress(vocabulary, completed: entry.completedSessionCount, goal: goal))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(SessionsSpacing.md)
        .background {
            RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
                .fill(LinearGradient(
                    colors: [tint.opacity(0.16), tint.opacity(0.04), brand.surfacePrimaryBackground],
                    startPoint: .leading,
                    endPoint: .trailing
                ))
        }
        .overlay {
            RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
                .strokeBorder(tint.opacity(0.4), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }
}

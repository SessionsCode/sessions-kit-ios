import SwiftUI
import SessionsDesignSystem
import SessionsModels
import SessionsVerticals

// The challenges list (cards linking into each challenge) and the challenge
// leaderboard (one challenge's card plus its ranked top-N board). Both wear
// the challenge's own colours and cover, falling back to the brand.

// MARK: - Shared

enum ChallengeMeta {
    /// "Sep 8 — Nov 24 · 20 classes · 14 participants" (participants only once
    /// someone has joined), as the web cards read — in the business's own word
    /// for what the challenge counts.
    static func line(
        startAt: Date,
        endAt: Date,
        sessionCount: Int,
        registrationCount: Int,
        vocabulary: BusinessVocabulary
    ) -> String {
        let style = SessionsDateFormat.style().month(.abbreviated).day()
        var parts = [
            L10n.dateRange(startAt.formatted(style), endAt.formatted(style)),
            vocabulary.challengeCount(sessionCount),
        ]
        if registrationCount > 0 {
            parts.append(L10n.participants(registrationCount))
        }
        return parts.joined(separator: " · ")
    }
}

/// The challenge's band: its cover when it has one, otherwise a gradient in
/// its accent → secondary colours (the brand's accent when it set none).
struct ChallengeBand: View {
    let accentColor: String?
    let secondaryColor: String?
    let coverImage: HomeBlockImage?
    let context: HomeContext
    @Environment(\.brandTheme) private var brand

    var body: some View {
        let accent = CSSColor.parse(accentColor) ?? brand.accentColor
        let secondary = CSSColor.parse(secondaryColor) ?? accent.opacity(0.6)
        ZStack {
            LinearGradient(colors: [accent, secondary], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let cover = coverImage {
                RemoteImage(path: cover.url, base: context.assetBaseURL, thumbHash: cover.thumbhash)
            }
        }
        .frame(height: 120)
        .frame(maxWidth: .infinity)
        .clipped()
        .accessibilityHidden(true)
    }
}

// MARK: - Challenges list

struct ChallengesListView: View {
    let config: ChallengesListBlockConfig
    let context: HomeContext
    let actions: HomeBlockActions
    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary

    nonisolated static func hasContent(_ config: ChallengesListBlockConfig?) -> Bool {
        !(config?.items.isEmpty ?? true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            HomeBlockHeading(title: config.title.nonBlank ?? L10n.string("challengesList.title"))
            ForEach(config.items) { item in
                Button {
                    actions.onOpenChallenge(item.id)
                } label: {
                    card(item)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(item.name))
                .accessibilityHint(Text(L10n.string("challenge.view")))
            }
        }
        .padding(.horizontal, SessionsSpacing.lg)
    }

    private func card(_ item: HomeBlockChallengeSummary) -> some View {
        SessionsCard(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                ChallengeBand(
                    accentColor: item.accentColor,
                    secondaryColor: item.secondaryColor,
                    coverImage: item.coverImage,
                    context: context
                )
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    Text(item.name)
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(brand.surfacePrimaryText)
                    Text(ChallengeMeta.line(
                        startAt: item.startAt.date,
                        endAt: item.endAt.date,
                        sessionCount: item.sessionCount,
                        registrationCount: item.registrationCount,
                        vocabulary: vocabulary
                    ))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
                    if let description = item.description.nonBlank {
                        Text(description)
                            .font(SessionsTypography.rowSubtitle)
                            .foregroundStyle(brand.surfacePrimaryText)
                            .lineLimit(3)
                    }
                    HStack(spacing: SessionsSpacing.xs) {
                        Text(L10n.string("challenge.view"))
                        Image(systemName: "chevron.right")
                    }
                    .font(SessionsTypography.caption.weight(.semibold))
                    .foregroundStyle(CSSColor.parse(item.accentColor) ?? brand.accentTextColor)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(SessionsSpacing.lg)
            }
        }
    }
}

// MARK: - Challenge leaderboard

struct ChallengeLeaderboardView: View {
    let config: ChallengeLeaderboardBlockConfig
    let context: HomeContext
    let actions: HomeBlockActions
    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary

    nonisolated static func hasContent(_ config: ChallengeLeaderboardBlockConfig?) -> Bool {
        config?.challenge != nil
    }

    var body: some View {
        if let challenge = config.challenge {
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                HomeBlockHeading(title: config.title.nonBlank ?? L10n.string("challengeBoard.title"))
                SessionsCard(padding: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        ChallengeBand(
                            accentColor: challenge.accentColor,
                            secondaryColor: challenge.secondaryColor,
                            coverImage: challenge.coverImage,
                            context: context
                        )
                        VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                            summary(challenge)
                            board(challenge)
                        }
                        .padding(SessionsSpacing.lg)
                    }
                }
            }
            .padding(.horizontal, SessionsSpacing.lg)
        }
    }

    private func accent(_ challenge: HomeBlockChallenge) -> Color {
        CSSColor.parse(challenge.accentColor) ?? brand.accentColor
    }

    private func summary(_ challenge: HomeBlockChallenge) -> some View {
        let joined = challenge.entries.contains { $0.isViewer == true }
        return VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            Text(challenge.name)
                .font(SessionsTypography.sectionTitle)
            Text(ChallengeMeta.line(
                startAt: challenge.startAt.date,
                endAt: challenge.endAt.date,
                sessionCount: challenge.sessionCount,
                registrationCount: challenge.registrationCount,
                vocabulary: vocabulary
            ))
            .font(SessionsTypography.caption)
            .foregroundStyle(Color.sessionsSubduedText)
            if let description = challenge.description.nonBlank {
                Text(description)
                    .font(SessionsTypography.rowSubtitle)
            }
            // Joining happens on the challenge's own screen (sign-in, alias,
            // progress); a viewer already on the board goes straight there.
            Button(joined ? L10n.string("challenge.view") : L10n.string("challengeBoard.join")) {
                actions.onOpenChallenge(challenge.id)
            }
            .buttonStyle(.sessions(joined ? .secondary : .primary))
            .padding(.top, SessionsSpacing.xs)
        }
    }

    @ViewBuilder
    private func board(_ challenge: HomeBlockChallenge) -> some View {
        if challenge.entries.isEmpty {
            VStack(spacing: SessionsSpacing.xs) {
                Image(systemName: "trophy")
                    .font(.title2)
                    .foregroundStyle(accent(challenge))
                Text(L10n.string("challengeBoard.emptyTitle"))
                    .font(SessionsTypography.rowTitleStrong)
                Text(L10n.string("challengeBoard.emptyCaption"))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, SessionsSpacing.lg)
            .accessibilityElement(children: .combine)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(challenge.entries.enumerated()), id: \.offset) { index, entry in
                    row(entry, challenge: challenge)
                    if index < challenge.entries.count - 1 {
                        Divider()
                    }
                }
            }
        }
    }

    private func row(_ entry: HomeBlockChallengeEntry, challenge: HomeBlockChallenge) -> some View {
        let leader = entry.rank == 1
        return HStack(spacing: SessionsSpacing.md) {
            Text(verbatim: "\(entry.rank)")
                .font(SessionsTypography.rowTitleStrong.monospacedDigit())
                .foregroundStyle(leader ? brand.accentOnColor : brand.surfacePrimaryText)
                .frame(width: 28, height: 28)
                .background {
                    if leader {
                        brand.radii.roundShape.fill(accent(challenge))
                    }
                }
            Text(entry.anonymous ? L10n.string("challengeBoard.anonymous") : entry.displayName)
                .font(entry.isViewer == true ? SessionsTypography.rowTitleStrong : SessionsTypography.rowTitle)
                .lineLimit(1)
            Spacer(minLength: SessionsSpacing.sm)
            if entry.completed {
                StatusBadge(L10n.string("challengeBoard.done"), tone: .positive)
            }
            Text(vocabulary.challengeLeaderboardCount(entry.completedSessionCount))
                .font(SessionsTypography.caption)
                .foregroundStyle(Color.sessionsSubduedText)
        }
        .padding(.vertical, SessionsSpacing.sm)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - CSS colours

/// Parses the colour strings challenges store — `#rrggbb` or `oklch(L C H)`
/// (L as 0–1 or a percentage, H in degrees) — into a `Color`.
enum CSSColor {
    static func parse(_ raw: String?) -> Color? {
        guard let raw = raw?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        if raw.hasPrefix("#") { return Color(hex: raw) }
        guard raw.lowercased().hasPrefix("oklch("), raw.hasSuffix(")") else { return nil }
        let inner = raw.dropFirst(6).dropLast()
            .split(separator: "/").first.map(String.init) ?? ""
        let parts = inner.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
        guard parts.count >= 3 else { return nil }
        func number(_ value: String) -> Double? {
            value.hasSuffix("%") ? Double(value.dropLast()).map { $0 / 100 } : Double(value.replacingOccurrences(of: "deg", with: ""))
        }
        guard let l = number(parts[0]), let c = number(parts[1]), let h = number(parts[2]) else { return nil }
        let (r, g, b) = oklchToSRGB(l: l, c: c, h: h)
        return Color(red: r, green: g, blue: b)
    }

    /// OKLCH → gamma-encoded sRGB, clamped (Björn Ottosson's OKLab matrices).
    static func oklchToSRGB(l: Double, c: Double, h: Double) -> (Double, Double, Double) {
        let radians = h * .pi / 180
        let a = c * cos(radians)
        let b = c * sin(radians)
        let l1 = pow(l + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m1 = pow(l - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s1 = pow(l - 0.0894841775 * a - 1.2914855480 * b, 3)
        let linear = (
            4.0767416621 * l1 - 3.3077115913 * m1 + 0.2309699292 * s1,
            -1.2684380046 * l1 + 2.6097574011 * m1 - 0.3413193965 * s1,
            -0.0041960863 * l1 - 0.7034186147 * m1 + 1.7076147010 * s1
        )
        func encode(_ x: Double) -> Double {
            let clamped = min(max(x, 0), 1)
            return clamped <= 0.0031308 ? 12.92 * clamped : 1.055 * pow(clamped, 1 / 2.4) - 0.055
        }
        return (encode(linear.0), encode(linear.1), encode(linear.2))
    }
}

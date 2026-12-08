import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// A challenge's page, opened by id — the web's `ChallengeDetailsPage`: the
/// header band in the challenge's colours, the one next step (join, or the
/// viewer's standing once they're in), the description and headline figures,
/// and the leaderboard with the viewer's own row pinned above it. A finisher
/// can share their achievement from the standing panel.
///
/// Reach it with `VerticalsLink(.challenge(id:name:))`
/// on any stack that applies `.verticalsDestinations()`.
public struct ChallengeDetailView: View {
    let challengeId: ID
    let name: String?

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @State private var model: ChallengeDetailModel?
    @State private var share: AchievementShareModel?

    public init(challengeId: ID, name: String? = nil) {
        self.challengeId = challengeId
        self.name = name
    }

    public var body: some View {
        Group {
            switch model?.status ?? .idle {
            case .idle, .loading:
                ChallengeDetailSkeleton(name: name)
            case .failed:
                if model?.isNotFound == true {
                    SessionsEmptyState(
                        L10n.Challenges.notFoundHeading,
                        message: L10n.Challenges.notFoundText,
                        systemImage: "trophy"
                    )
                } else {
                    SessionsErrorState { Task { await model?.load() } }
                }
            case .loaded(let challenge):
                if let model {
                    content(challenge, model: model)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(brand.surfaceSecondaryBackground)
        // The hero names the challenge; the bar takes the name over once it
        // scrolls away.
        .sessionsResourceTitle(loadedName ?? name ?? L10n.Challenges.eyebrow) {
            SessionsResourceIconTile(systemImage: "trophy")
        }
        // Made on appear, not only in the task, so a kept answer draws on
        // the first frame rather than after a skeleton.
        .onAppear { if model == nil { model = ChallengeDetailModel(host: host, challengeId: challengeId) } }
        .task(id: host.isSignedIn) {
            let model = self.model ?? ChallengeDetailModel(host: host, challengeId: challengeId)
            self.model = model
            if share == nil { share = AchievementShareModel(client: host.client) }
            await model.load()
        }
        .achievementShareSheet(share)
    }

    private var loadedName: String? {
        if case .loaded(let challenge) = model?.status { return challenge.name }
        return nil
    }

    private func content(_ challenge: ChallengeDetail, model: ChallengeDetailModel) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                ChallengeHero(challenge: challenge)
                ChallengeStandingPanel(
                    challenge: challenge,
                    model: model,
                    share: share
                )
                if model.needsLeaderboardName {
                    ChallengeNameCallout(challenge: challenge, model: model)
                }
                ChallengeSummaryCard(
                    description: challenge.description,
                    sessionCount: "\(challenge.sessionCount)",
                    registrationCount: "\(challenge.registrationCount)"
                )
                if let attendance = model.registration?.attendance {
                    ChallengeAttendanceSection(attendance: attendance, appearance: challenge.appearance)
                }
                if challenge.showsLeaderboard {
                    ChallengeLeaderboardSection(challenge: challenge, registration: model.registration)
                }
            }
            .padding()
        }
        .refreshable { await model.load() }
        .sheet(item: Binding(get: { model.joining }, set: { model.joining = $0 })) { sheet in
            ChallengeJoinSheet(
                challenge: sheet,
                isJoining: model.isJoining,
                error: model.joinError,
                onJoin: { await model.performJoin(alias: $0) }
            )
            .environment(\.businessVocabulary, challenge.vocabulary)
            .brandedSheet(brand)
        }
        .toast(Binding(get: { model.toast }, set: { model.toast = $0 }))
        // The challenge's own business words the counts, as the web's
        // challenge page does — whichever stack pushed it.
        .environment(\.businessVocabulary, challenge.vocabulary)
    }
}

/// The header band: media, name and window, on the challenge's own gradient
/// (the business's when it has none).
private struct ChallengeHero: View {
    let challenge: ChallengeDetail

    @Environment(\.brandTheme) private var brand

    var body: some View {
        // The page's large header: media, name and its window, folding into
        // the bar on scroll.
        SessionsResourceHeader(challenge.name, subtitle: L10n.Challenges.dateRange(challenge.startAt, challenge.endAt)) {
            SessionsResourceIconTile(systemImage: "trophy")
                .frame(width: 64, height: 64)
        }
        .foregroundStyle(brand.surfacePrimaryText)
        .padding(SessionsSpacing.xl)
        .background {
            Group {
                if let accent = challenge.appearance.accent {
                    LinearGradient(
                        colors: [accent, challenge.appearance.secondary ?? accent],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                } else {
                    BrandGradient()
                }
            }
            .opacity(0.18)
            .clipShape(RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous))
        }
    }
}

/// The page's one next step: the invitation to join, or — once in — the
/// viewer's standing, gold (the finished material) once they've completed,
/// with the share action for a finisher.
private struct ChallengeStandingPanel: View {
    let challenge: ChallengeDetail
    let model: ChallengeDetailModel
    let share: AchievementShareModel?

    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary

    var body: some View {
        if let registration = model.registration {
            joined(registration)
        } else {
            join
        }
    }

    private var join: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                Text(L10n.Challenges.joinTitle)
                    .font(SessionsTypography.rowTitleStrong)
                    .foregroundStyle(brand.surfacePrimaryText)
                Text(L10n.Challenges.joinGoal(vocabulary, challenge.sessionCount))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
            Button(L10n.Challenges.joinTitle) { model.join() }
                .buttonStyle(.sessions(.primary, isLoading: model.isJoining))
                .disabled(model.isJoining)
                .tint(challenge.appearance.accent ?? brand.accentColor)
        }
        .sessionsCardSurface()
    }

    private func joined(_ registration: ChallengeViewerRegistration) -> some View {
        let won = registration.entry?.won == true
        let material = challenge.appearance.finish(won: won)
        let tint = registration.completed ? material.base : (challenge.appearance.accent ?? brand.accentColor)
        return VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            HStack(spacing: SessionsSpacing.lg) {
                ProgressRing(progress: registration.completed ? 1 : registration.fraction, lineWidth: 6) {
                    if registration.completed {
                        Image(systemName: "checkmark")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(tint)
                    } else {
                        Text("\(registration.completedSessionCount)/\(challenge.sessionCount)")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                    }
                }
                .tint(tint)
                .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    Text(registration.completed ? L10n.Challenges.joinedTitleComplete : L10n.Challenges.joinedTitle)
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(brand.surfacePrimaryText)
                    if let line = subtitle(registration) {
                        Text(line)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                }
                Spacer(minLength: 0)
            }
            if registration.completed, let share {
                Button {
                    Task { await share.share(registration: registration.id) }
                } label: {
                    Label(L10n.Challenges.share, systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.sessions(.secondary, isLoading: share.isSharing))
                if let error = share.error {
                    Text(error)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsCriticalText)
                }
            }
        }
        .padding(SessionsSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
                .fill(LinearGradient(
                    colors: [tint.opacity(registration.completed ? 0.22 : 0.12), brand.surfacePrimaryBackground],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
        }
        .overlay {
            RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
                .strokeBorder(tint.opacity(0.4), lineWidth: 1)
        }
    }

    /// How far to go and the board rank, or — finished — where and when.
    private func subtitle(_ registration: ChallengeViewerRegistration) -> String? {
        let remaining = max(0, challenge.sessionCount - registration.completedSessionCount)
        if remaining == 0 || registration.completed {
            return L10n.Challenges.finished(rank: model.viewerRank, date: registration.completedAt)
        }
        return L10n.Challenges.toGo(vocabulary, remaining, rank: model.viewerRank)
    }
}

/// "Choose your leaderboard name" — for a member a pass purchase signed up
/// on an alias board, who has no name there yet. Opens the same alias field
/// the web's join sheet asks with.
private struct ChallengeNameCallout: View {
    let challenge: ChallengeDetail
    let model: ChallengeDetailModel

    @Environment(\.brandTheme) private var brand
    @State private var isPresented = false

    var body: some View {
        let accent = challenge.appearance.accent ?? brand.accentColor
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            HStack(alignment: .top, spacing: SessionsSpacing.md) {
                Image(systemName: "character.cursor.ibeam")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(accent)
                    .frame(width: 36, height: 36)
                    .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    Text(L10n.Challenges.nameHeading)
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(brand.surfacePrimaryText)
                        .accessibilityAddTraits(.isHeader)
                    Text(L10n.Challenges.nameDescription)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Button(L10n.Challenges.nameCalloutAction) {
                model.clearNameError()
                isPresented = true
            }
                .buttonStyle(.sessions(.secondary))
                .tint(accent)
        }
        .sessionsCardSurface()
        .sheet(isPresented: $isPresented) {
            ChallengeNameSheet(challenge: challenge, model: model)
        }
    }
}

/// The alias field on its own, saved through `registerForChallenge`.
private struct ChallengeNameSheet: View {
    let challenge: ChallengeDetail
    let model: ChallengeDetailModel

    @Environment(\.brandTheme) private var brand
    @Environment(\.dismiss) private var dismiss
    @State private var alias = ""
    /// The form's height with the navigation bar above it — the sheet's one
    /// detent, so a one-field form isn't stood on half a screen of blank
    /// surface. Measured, as `ConfirmationSheet` does, so Dynamic Type and a
    /// save error underneath the field grow the sheet rather than clip it.
    @State private var height: CGFloat = 320

    private var canSave: Bool {
        !alias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !model.isSavingName
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                Text(challenge.name)
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
                SessionsFieldGroup([
                    SessionsField(label: L10n.Challenges.nameLabel, kind: .name, text: $alias),
                ])
                Text(L10n.Challenges.nameHelp)
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
                if let error = model.nameError {
                    Text(error)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsCriticalText)
                }
                Button(L10n.Challenges.nameSave) {
                    Task {
                        if await model.saveLeaderboardName(alias) { dismiss() }
                    }
                }
                .buttonStyle(.sessions(.primary, isLoading: model.isSavingName))
                .disabled(!canSave)
                .tint(challenge.appearance.accent ?? brand.accentColor)
            }
            .padding()
            .fixedSize(horizontal: false, vertical: true)
            // Reaching up under the navigation bar, so the measured height
            // is the form plus the bar: the whole sheet the detent sizes.
            .background {
                Color.clear
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                    .ignoresSafeArea(edges: .top)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .brandedSheetSurface(brand)
            .navigationTitle(L10n.Challenges.nameHeading)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Challenges.nameCancel) { dismiss() }
                }
            }
            .onChange(of: model.nameError) { _, error in
                // Below the field, a failed save is easy to miss without sight.
                if let error { AccessibilityNotification.Announcement(error).post() }
            }
        }
        .presentationDetents([.height(height)])
    }
}

/// The description and the headline figures.
private struct ChallengeSummaryCard: View {
    let description: String?
    let sessionCount: String?
    let registrationCount: String?

    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            if let description {
                Text(description)
                    .font(.body)
                    .foregroundStyle(brand.surfacePrimaryText)
            }
            HStack(spacing: SessionsSpacing.md) {
                stat(sessionCount, caption: L10n.Challenges.statSessions(vocabulary))
                stat(registrationCount, caption: L10n.Challenges.statParticipants)
            }
        }
        .sessionsCardSurface()
    }

    @ViewBuilder
    private func stat(_ value: String?, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let value {
                Text(value)
                    .font(SessionsTypography.numberMedium)
                    .foregroundStyle(brand.surfacePrimaryText)
            } else {
                SkeletonView().frame(width: 36, height: 22)
            }
            Text(caption)
                .font(SessionsTypography.caption)
                .foregroundStyle(Color.sessionsSubduedText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The page before its query lands, built from the same pieces it resolves
/// into so nothing jumps.
private struct ChallengeDetailSkeleton: View {
    let name: String?

    @Environment(\.brandTheme) private var brand

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                // The hero's own spacing and line boxes, so the name and the
                // window land where the loaded hero draws them.
                VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                    SessionsResourceIconTile(systemImage: "trophy")
                        .frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                        if let name {
                            Text(name).font(SessionsTypography.pageTitle)
                        } else {
                            SkeletonText(characters: 16, font: SessionsTypography.pageTitle)
                        }
                        SkeletonText(characters: 24, font: SessionsTypography.rowSubtitle)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(SessionsSpacing.xl)
                .background {
                    BrandGradient()
                        .opacity(0.18)
                        .clipShape(RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous))
                }
                SkeletonView(cornerRadius: \.card).frame(height: 96)
                ChallengeSummaryCard(description: nil, sessionCount: nil, registrationCount: nil)
                ForEach(0..<3, id: \.self) { _ in SkeletonRow() }
            }
            .padding()
        }
        .accessibilityHidden(true)
    }
}

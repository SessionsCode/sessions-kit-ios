import SwiftUI
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels
#if canImport(UIKit)
import UIKit
#endif

/// One completion still owed its moment — the web's
/// `ChallengeCelebrationCandidate`.
struct ChallengeCelebrationCandidate: Identifiable, Sendable, Hashable {
    /// The `ChallengeRegistration` id.
    let id: ID
    let challengeName: String
    let goal: Int
    /// Board rank when the challenge keeps a public board.
    let rank: Int?
    /// Finished first — the server's `won`, not `rank == 1`, which a later
    /// attendance can take away.
    let won: Bool
    let completedAt: Date?
    let appearance: ChallengeAppearance
}

/// The finish-line moment, on the web's terms: a member whose registration
/// has `celebrationPending` sees it the first time they open the business's
/// pages after finishing — the newest finish first, one at a time — and it is
/// stamped seen (`acknowledgeChallengeCelebration`) the moment it opens, so no
/// reload or other device replays it.
@MainActor
@Observable
final class ChallengeCelebrationModel {
    var current: ChallengeCelebrationCandidate?

    private var pending: [ChallengeCelebrationCandidate] = []
    /// Registrations already handled this session — never re-open one.
    private var handled: Set<ID> = []
    private let client: GraphQLClient

    init(client: GraphQLClient) {
        self.client = client
    }

    /// Re-reads the viewer's registrations and opens the next owed moment.
    /// `businessHandle` scopes it to one business, as the web's frame is.
    func refresh(businessHandle: String?) async {
        guard let data = try? await client.run(ChallengeViewerRegistrationsQuery()) else { return }
        pending = (data.me?.challengeRegistrations.nodes ?? [])
            .filter { $0.celebrationPending }
            .filter { businessHandle == nil || $0.challenge.business.handle == businessHandle }
            .map {
                ChallengeCelebrationCandidate(
                    id: $0.id,
                    challengeName: $0.challenge.name,
                    goal: $0.challenge.sessionCount,
                    rank: $0.leaderboardEntry?.rank,
                    won: $0.leaderboardEntry?.won == true,
                    completedAt: $0.completedAt?.date,
                    appearance: ChallengeAppearance($0.challenge)
                )
            }
        openNext()
    }

    func dismiss() {
        current = nil
        openNext()
    }

    private func openNext() {
        guard current == nil else { return }
        let next = pending
            .filter { !handled.contains($0.id) }
            .max { ($0.completedAt ?? .distantPast) < ($1.completedAt ?? .distantPast) }
        guard let next else { return }
        handled.insert(next.id)
        current = next
        // Fire-and-forget: a failed acknowledgement only means the moment may
        // replay on another visit, which beats blocking it on the network.
        let client = client
        Task {
            _ = try? await client.run(
                AcknowledgeChallengeCelebrationMutation(variables: .init(registration: EntityRef(id: next.id)))
            )
        }
    }
}

public extension View {
    /// Mounts the one-time challenge completion celebration over this view —
    /// the web mounts it on every page of a business's public frame. Pass the
    /// business's handle to scope it to that business (Sessions Go), or nil
    /// for an app that only ever shows one.
    func challengeCelebrations(businessHandle: String?) -> some View {
        modifier(ChallengeCelebrationMount(businessHandle: businessHandle))
    }
}

private struct ChallengeCelebrationMount: ViewModifier {
    let businessHandle: String?

    @Environment(VerticalsHost.self) private var host
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.brandTheme) private var brand
    @State private var model: ChallengeCelebrationModel?

    func body(content: Content) -> some View {
        let current = Binding(
            get: { model?.current },
            set: { if $0 == nil { model?.dismiss() } }
        )
        let mounted = content
            .task(id: "\(host.isSignedIn)-\(businessHandle ?? "")") {
                guard host.isSignedIn else { return }
                let model = self.model ?? ChallengeCelebrationModel(client: host.client)
                self.model = model
                await model.refresh(businessHandle: businessHandle)
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active, host.isSignedIn, let model else { return }
                Task { await model.refresh(businessHandle: businessHandle) }
            }
        #if os(iOS)
        return mounted.fullScreenCover(item: current) { candidate in
            celebration(candidate)
        }
        #else
        return mounted.sheet(item: current) { candidate in
            celebration(candidate)
        }
        #endif
    }

    private func celebration(_ candidate: ChallengeCelebrationCandidate) -> some View {
        ChallengeCelebrationView(candidate: candidate) { model?.dismiss() }
            .environment(host)
            .brandTheme(brand)
            .tint(brand.accentTextColor)
            .presentationBackground(.ultraThinMaterial)
    }
}

/// The celebration card: confetti (skipped under Reduce Motion) behind a
/// medal minted in the finish's material, the heading, what they did and
/// where they placed, and the share action.
struct ChallengeCelebrationView: View {
    let candidate: ChallengeCelebrationCandidate
    let onDone: () -> Void

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var share: AchievementShareModel?

    var body: some View {
        let material = candidate.appearance.finish(won: candidate.won)
        ZStack {
            if !reduceMotion {
                ConfettiBurst(colors: [material.base, material.secondary, .white, material.base.opacity(0.7)])
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
            VStack(spacing: SessionsSpacing.lg) {
                ChallengeMedallion(material: material, rank: candidate.rank, size: 96)
                Text(L10n.Challenges.celebrationHeading(won: candidate.won))
                    .font(SessionsTypography.pageTitle)
                    .foregroundStyle(brand.surfacePrimaryText)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(L10n.Challenges.celebrationDetail(
                    vocabulary,
                    challengeName: candidate.challengeName,
                    goal: candidate.goal,
                    rank: candidate.rank
                ))
                .font(SessionsTypography.rowSubtitle)
                .foregroundStyle(Color.sessionsSubduedText)
                .multilineTextAlignment(.center)
                HStack(spacing: SessionsSpacing.md) {
                    Button(L10n.Challenges.celebrationDone, action: onDone)
                        .buttonStyle(.sessions(.secondary))
                    Button {
                        Task { await share?.share(registration: candidate.id) }
                    } label: {
                        Label(L10n.Challenges.share, systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.sessions(.primary, isLoading: share?.isSharing == true))
                }
                if let error = share?.error {
                    Text(error)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsCriticalText)
                }
            }
            .padding(SessionsSpacing.xl)
            .background {
                RoundedRectangle(cornerRadius: brand.radii.sheet, style: .continuous)
                    .fill(brand.surfacePrimaryBackground)
                    .overlay {
                        RoundedRectangle(cornerRadius: brand.radii.sheet, style: .continuous)
                            .strokeBorder(material.base.opacity(0.5), lineWidth: 1)
                    }
            }
            .padding(SessionsSpacing.xl)
        }
        .onAppear {
            if share == nil { share = AchievementShareModel(client: host.client) }
            Haptics.notify(.success)
        }
        .achievementShareSheet(share)
    }
}

extension View {
    /// Presents the system share sheet once `model` has minted its link.
    func achievementShareSheet(_ model: AchievementShareModel?) -> some View {
        sheet(item: Binding(
            get: { model?.sharing },
            set: { model?.sharing = $0 }
        )) { link in
            #if canImport(UIKit)
            ChallengeShareSheet(items: [link.url])
                .presentationDetents([.medium, .large])
                .ignoresSafeArea()
            #else
            ShareLink(item: link.url)
                .padding()
            #endif
        }
    }
}

#if canImport(UIKit)
/// `UIActivityViewController`, for a link minted after the tap — `ShareLink`
/// needs its item before it is pressed.
struct ChallengeShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#endif

/// A brief confetti burst from the bottom corners — the web's hand-rolled
/// canvas burst: ~140 pieces, gravity and drag, gone in under three seconds.
private struct ConfettiBurst: View {
    let colors: [Color]

    private struct Piece {
        let fromLeft: Bool
        let vx: Double
        let vy: Double
        let size: Double
        let colorIndex: Int
        let rotation: Double
        let spin: Double
    }

    private static let duration: Double = 2.8
    @State private var start = Date()
    @State private var pieces: [Piece] = (0..<140).map { index in
        Piece(
            fromLeft: index % 2 == 0,
            vx: 2 + Double.random(in: 0..<5),
            vy: -(9 + Double.random(in: 0..<7)),
            size: 4 + Double.random(in: 0..<5),
            colorIndex: index,
            rotation: Double.random(in: 0..<Double.pi),
            spin: Double.random(in: -0.15..<0.15)
        )
    }

    var body: some View {
        TimelineView(.animation(paused: Date().timeIntervalSince(start) > Self.duration)) { timeline in
            Canvas { context, size in
                let elapsed = timeline.date.timeIntervalSince(start)
                guard elapsed < Self.duration, !colors.isEmpty else { return }
                // The web steps its physics once per 60 Hz frame.
                let frames = elapsed * 60
                let drag = pow(0.99, frames)
                let fade = min(1, 2 * (1 - elapsed / Self.duration))
                for piece in pieces {
                    let direction: Double = piece.fromLeft ? 1 : -1
                    let x = (piece.fromLeft ? 0.12 : 0.88) * size.width
                        + direction * piece.vx * (1 - drag) / 0.01
                    let y = 0.85 * size.height + piece.vy * frames + 0.125 * frames * (frames + 1)
                    var pieceContext = context
                    pieceContext.opacity = fade
                    pieceContext.translateBy(x: x, y: y)
                    pieceContext.rotate(by: .radians(piece.rotation + piece.spin * frames))
                    let rect = CGRect(x: -piece.size / 2, y: -piece.size / 2, width: piece.size, height: piece.size * 0.6)
                    pieceContext.fill(Path(rect), with: .color(colors[piece.colorIndex % colors.count]))
                }
            }
        }
    }
}

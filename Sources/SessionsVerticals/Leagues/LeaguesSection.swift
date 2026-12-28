import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// A business's leagues, as the section the web's public page shows under
/// `#leagues`. Renders nothing for a business that runs none, so a host can
/// drop it on any business page.
public struct LeaguesSection: View {
    private let handle: String?
    private let provided: LeaguesSectionModel?

    @Environment(VerticalsHost.self) private var host
    @State private var owned: LeaguesSectionModel?
    /// The handle `owned` was made for.
    @State private var ownedHandle: String?

    /// Loads the business's leagues itself.
    public init(handle: String) {
        self.handle = handle
        self.provided = nil
    }

    /// Renders a model the host loads — for a page that also needs to know
    /// whether the business runs leagues (a league-only business has no class
    /// schedule, so its empty state must not show).
    public init(model: LeaguesSectionModel) {
        self.handle = nil
        self.provided = model
    }

    public var body: some View {
        // A VStack, not a Group: `.task` on a Group with no children never
        // runs, and this section starts out empty.
        VStack(alignment: .leading, spacing: 0) {
            if let model = provided ?? owned, !model.leagues.isEmpty {
                VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                    SectionHeader(L10n.string("leagues.title"), subtitle: L10n.string("leagues.subtitle"))
                    ForEach(model.leagues) { league in
                        VerticalsLink(.league(id: league.id, name: league.name)) {
                            LeagueCard(league: league)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        // Made on appear, not in the task, so a kept answer draws on the
        // first frame rather than after a blank one.
        .onAppear { makeOwned() }
        .task(id: handle) {
            guard provided == nil, let model = makeOwned() else { return }
            await model.load()
        }
    }

    /// The model this view loads itself, for the current handle.
    @discardableResult
    private func makeOwned() -> LeaguesSectionModel? {
        guard let handle, provided == nil else { return nil }
        if let owned, ownedHandle == handle { return owned }
        let model = LeaguesSectionModel(host: host, handle: handle)
        owned = model
        ownedHandle = handle
        return model
    }
}

struct LeagueCard: View {
    let league: LeagueSummary

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand

    var body: some View {
        HStack(alignment: .top, spacing: SessionsSpacing.md) {
            LeagueArtwork(url: league.imageURL, sport: league.sport, size: 64)
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                HStack(alignment: .firstTextBaseline) {
                    Text(league.name)
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(brand.surfacePrimaryText)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: SessionsSpacing.sm)
                    LeagueStateBadge(state: league.state, opensLater: league.opensLater)
                }
                if let line = [league.sport, league.season].compactMap({ $0 }).joined(separator: " · ").nilIfBlank {
                    Text(line)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                HStack(spacing: SessionsSpacing.sm) {
                    if let location = league.locationName {
                        Label(location, systemImage: "mappin")
                            .labelStyle(.titleAndIcon)
                    }
                    if let price = league.fromPrice, league.state == .open {
                        Text(String(format: L10n.string("leagues.fromPrice %@"), host.moneyOrFree(price)))
                    }
                }
                .font(SessionsTypography.caption)
                .foregroundStyle(Color.sessionsSubduedText)
            }
        }
        .sessionsCardSurface(padding: SessionsSpacing.md)
        .contentShape(Rectangle())
    }
}

/// Open / Full / Closed — or "Opens <date>" while a league that would take
/// entries opens later, as the web's sheet holds registration until then.
struct LeagueStateBadge: View {
    let state: LeagueRegistrationState
    var opensLater: Date? = nil

    var body: some View {
        switch state {
        case .open:
            if let opensLater {
                LeagueOpensBadge(opensAt: opensLater)
            } else {
                StatusBadge(L10n.string("league.state.open"), tone: .positive)
            }
        case .full: StatusBadge(L10n.string("league.state.full"), tone: .warning)
        case .closed: StatusBadge(L10n.string("league.state.closed"))
        }
    }
}

/// "Opens October 29" — a league or division whose sign-ups open later.
struct LeagueOpensBadge: View {
    let opensAt: Date

    var body: some View {
        StatusBadge(L10n.format("league.state.opens %@", opensAt.formatted(SessionsDateFormat.style().month(.wide).day())))
    }
}

struct LeagueArtwork: View {
    let url: URL?
    let sport: String?
    let size: CGFloat

    @Environment(\.brandTheme) private var brand

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous)
                .fill(brand.accentColor.opacity(0.14))
            if let url {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    icon
                }
            } else {
                icon
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous))
    }

    private var icon: some View {
        Image(systemName: "trophy.fill")
            .font(.system(size: size * 0.38))
            .foregroundStyle(brand.accentTextColor)
    }
}

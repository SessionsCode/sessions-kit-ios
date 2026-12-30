import SwiftUI
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

struct FavoritesQuery: CachedGraphQLOperation {
    static let operationName = "NativeFavorites"
    static let document = """
    query NativeFavorites {
      me {
        user {
          id
          favoriteBusinesses {
            id
          }
          favoriteInstructors {
            id
          }
        }
      }
    }
    """

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            struct User: Decodable, Sendable {
                struct Ref: Decodable, Sendable { let id: ID }
                let favoriteBusinesses: [Ref]
                let favoriteInstructors: [Ref]
            }
            let user: User
        }
        let me: Me?
    }

    let variables = EmptyVariables()
}

/// `addFavorite` / `removeFavorite` return the viewer's list afresh; only
/// the errors matter here.
struct FavoritePayload: Decodable, Sendable {
    let errors: [OperationErrorData]
}

struct AddFavoriteBusinessMutation: GraphQLOperation {
    static let operationName = "AddFavoriteBusiness"
    static let document = """
    mutation AddFavoriteBusiness($businessId: ID!) {
      addFavorite(favorite: {business: {id: $businessId}}) {
        user {
          id
          favoriteBusinesses {
            id
          }
        }
        errors {
          field
          message
        }
      }
    }
    """
    struct Variables: Encodable, Sendable { let businessId: ID }
    struct Data: Decodable, Sendable { let addFavorite: FavoritePayload }
    let variables: Variables
}

struct RemoveFavoriteBusinessMutation: GraphQLOperation {
    static let operationName = "RemoveFavoriteBusiness"
    static let document = """
    mutation RemoveFavoriteBusiness($businessId: ID!) {
      removeFavorite(favorite: {business: {id: $businessId}}) {
        user {
          id
          favoriteBusinesses {
            id
          }
        }
        errors {
          field
          message
        }
      }
    }
    """
    struct Variables: Encodable, Sendable { let businessId: ID }
    struct Data: Decodable, Sendable { let removeFavorite: FavoritePayload }
    let variables: Variables
}

struct AddFavoriteInstructorMutation: GraphQLOperation {
    static let operationName = "AddFavoriteInstructor"
    static let document = """
    mutation AddFavoriteInstructor($staffId: ID!) {
      addFavorite(favorite: {staff: {id: $staffId}}) {
        user {
          id
          favoriteInstructors {
            id
          }
        }
        errors {
          field
          message
        }
      }
    }
    """
    struct Variables: Encodable, Sendable { let staffId: ID }
    struct Data: Decodable, Sendable { let addFavorite: FavoritePayload }
    let variables: Variables
}

struct RemoveFavoriteInstructorMutation: GraphQLOperation {
    static let operationName = "RemoveFavoriteInstructor"
    static let document = """
    mutation RemoveFavoriteInstructor($staffId: ID!) {
      removeFavorite(favorite: {staff: {id: $staffId}}) {
        user {
          id
          favoriteInstructors {
            id
          }
        }
        errors {
          field
          message
        }
      }
    }
    """
    struct Variables: Encodable, Sendable { let staffId: ID }
    struct Data: Decodable, Sendable { let removeFavorite: FavoritePayload }
    let variables: Variables
}

/// The viewer's favourite businesses and instructors, read once per app and
/// kept in step as hearts are tapped, so every heart on screen agrees.
@MainActor
@Observable
public final class FavoritesModel {
    public private(set) var businesses: Set<ID> = []
    public private(set) var instructors: Set<ID> = []
    public private(set) var loaded = false

    private let host: VerticalsHost
    private var loading: Task<Void, Never>?

    private static var models: [ObjectIdentifier: FavoritesModel] = [:]

    /// The one model for this app's host.
    public static func shared(for host: VerticalsHost) -> FavoritesModel {
        if let model = models[ObjectIdentifier(host)] { return model }
        let model = FavoritesModel(host: host)
        models[ObjectIdentifier(host)] = model
        return model
    }

    private init(host: VerticalsHost) {
        self.host = host
        // The hearts as they were last time, filled from the first frame;
        // `loaded` stays false, so the first `load` still asks afresh.
        if host.isSignedIn, let user = host.client.cached(FavoritesQuery())?.me?.user {
            businesses = Set(user.favoriteBusinesses.map(\.id))
            instructors = Set(user.favoriteInstructors.map(\.id))
        }
    }

    public func load(force: Bool = false) async {
        guard host.isSignedIn else {
            businesses = []
            instructors = []
            loaded = false
            return
        }
        if loaded, !force { return }
        if let loading { return await loading.value }
        let task = Task {
            if let user = try? await host.client.run(FavoritesQuery()).me?.user {
                businesses = Set(user.favoriteBusinesses.map(\.id))
                instructors = Set(user.favoriteInstructors.map(\.id))
                loaded = true
            }
        }
        loading = task
        await task.value
        loading = nil
    }

    public func toggleBusiness(_ id: ID, name: String) async {
        let adding = !businesses.contains(id)
        if adding { businesses.insert(id) } else { businesses.remove(id) }
        let errors: [OperationErrorData]? = adding
            ? (try? await host.client.run(AddFavoriteBusinessMutation(variables: .init(businessId: id))))?.addFavorite.errors
            : (try? await host.client.run(RemoveFavoriteBusinessMutation(variables: .init(businessId: id))))?.removeFavorite.errors
        settle(errors, adding: adding, name: name) {
            if adding { self.businesses.remove(id) } else { self.businesses.insert(id) }
        }
    }

    public func toggleInstructor(_ id: ID, name: String) async {
        let adding = !instructors.contains(id)
        if adding { instructors.insert(id) } else { instructors.remove(id) }
        let errors: [OperationErrorData]? = adding
            ? (try? await host.client.run(AddFavoriteInstructorMutation(variables: .init(staffId: id))))?.addFavorite.errors
            : (try? await host.client.run(RemoveFavoriteInstructorMutation(variables: .init(staffId: id))))?.removeFavorite.errors
        settle(errors, adding: adding, name: name) {
            if adding { self.instructors.remove(id) } else { self.instructors.insert(id) }
        }
    }

    /// Reads the change back, or puts the heart back and says why.
    private func settle(_ errors: [OperationErrorData]?, adding: Bool, name: String, revert: () -> Void) {
        guard let errors, errors.isEmpty else {
            revert()
            BookingToast.failed(errors?.combinedMessage ?? L10n.string("checkout.error.generic"))
            return
        }
        BookingToast.done(String(format: L10n.string(adding ? "favorites.added %@" : "favorites.removed %@"), name))
    }
}

/// A heart that adds an instructor to the viewer's favourites, or takes them
/// off. Signed out, it signs the viewer in first.
public struct FavoriteInstructorButton: View {
    public enum Style: Equatable, Sendable {
        /// The bare heart, in the subdued colour until it's on.
        case plain
        /// Beside a profile header's big photo, as the business home keeps
        /// its heart beside its mark (``FavoriteBusinessButton/Style/profile``):
        /// a soft round in the accent's tint, the heart in its text colour.
        case profile
    }

    let staffId: ID
    let name: String
    let style: Style
    /// The profile round, growing with Dynamic Type.
    @ScaledMetric(relativeTo: .body) private var round: CGFloat = 30

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(staffId: ID, name: String, style: Style = .plain) {
        self.staffId = staffId
        self.name = name
        self.style = style
    }

    public var body: some View {
        let favorites = FavoritesModel.shared(for: host)
        let on = favorites.instructors.contains(staffId)
        Button {
            host.whenSignedIn {
                Task {
                    await favorites.load()
                    await favorites.toggleInstructor(staffId, name: name)
                }
            }
        } label: {
            switch style {
            case .plain:
                Image(systemName: on ? "heart.fill" : "heart")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(on ? brand.accentTextColor : Color.sessionsSubduedText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                    .symbolEffect(.bounce, value: on)
            case .profile:
                Image(systemName: on ? "heart.fill" : "heart")
                    .font(.system(size: round / 2, weight: .semibold))
                    .foregroundStyle(brand.accentTextColor)
                    .symbolEffect(.bounce, value: reduceMotion ? false : on)
                    .frame(width: round, height: round)
                    .background(brand.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.12), in: brand.radii.roundShape)
                    // A 44 pt target around the 30 pt round.
                    .padding(7)
                    .contentShape(Rectangle())
                    .padding(-7)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.string(on ? "favorites.remove" : "favorites.add"))
        .task(id: host.isSignedIn) { await favorites.load() }
    }
}

/// The same heart for a business — Go's, where a buyer follows many.
///
/// `.toolbar` is a bar button; `.hero(dark:)` is the web hero's heart: no
/// glass, just the glyph in the hero's own text colour with a soft shadow,
/// for the cover's top-trailing corner (`HomeBlocksView.heroCorner`).
public struct FavoriteBusinessButton: View {
    public enum Style: Equatable, Sendable {
        case toolbar
        /// On a business's cover; `dark` is whether the cover's text is dark.
        case hero(dark: Bool)
        /// On the page beside a profile header's mark, after its demo or
        /// test mode tag: a soft round in the tag's accent tint, the heart
        /// in the accent's text colour — outlined at rest, filled once
        /// favourited. The web's `.ProfileMarkActions .FavoriteHeart`.
        case profile
    }

    let businessId: ID
    let name: String
    let style: Style

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(businessId: ID, name: String, style: Style = .toolbar) {
        self.businessId = businessId
        self.name = name
        self.style = style
    }

    public var body: some View {
        let favorites = FavoritesModel.shared(for: host)
        let on = favorites.businesses.contains(businessId)
        let label = L10n.string(on ? "favorites.remove" : "favorites.add")
        let symbol = on ? "heart.fill" : "heart"
        Group {
            switch style {
            case .toolbar:
                Button {
                    toggle(favorites)
                } label: {
                    Label(label, systemImage: symbol)
                        .symbolEffect(.bounce, value: on)
                }
                .tint(on ? brand.accentColor : nil)
            case .hero(let dark):
                // The cover's text colour, never a literal: black under
                // dark text, white otherwise (as the hero's own headline).
                let foreground: Color = dark ? .black : .white
                Button {
                    toggle(favorites)
                } label: {
                    Image(systemName: symbol)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(foreground.opacity(on ? 1 : 0.82))
                        .shadow(color: .black.opacity(dark ? 0 : 0.3), radius: 2, y: 1)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                        .symbolEffect(.bounce, value: on)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
            case .profile:
                Button {
                    toggle(favorites)
                } label: {
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(brand.accentTextColor)
                        // The pop, not under Reduce Motion.
                        .symbolEffect(.bounce, value: reduceMotion ? false : on)
                        // The size of the tag beside it, in its tint (a
                        // touch more on a near-black page, as the tag).
                        .frame(width: 30, height: 30)
                        .background(brand.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.12), in: brand.radii.roundShape)
                        // A 44 pt target around the 30 pt button, without
                        // moving it off the mark's foot.
                        .padding(7)
                        .contentShape(Rectangle())
                        .padding(-7)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
            }
        }
        .task(id: host.isSignedIn) { await favorites.load() }
    }

    private func toggle(_ favorites: FavoritesModel) {
        host.whenSignedIn {
            Task {
                await favorites.load()
                await favorites.toggleBusiness(businessId, name: name)
            }
        }
    }
}

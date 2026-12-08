import SwiftUI
#if canImport(UIKit)
import SessionsBuyer
import SessionsDesignSystem
import SessionsModels
import SessionsVerticals
#endif

// Each element is one of the business's Sessions screens, with its behaviour:
// tapping a session opens the session sheet (booking, the spot picker,
// contracts, checkout) over your screen, sign-in comes up as a sheet when
// something needs it, and nothing is pushed onto your navigation. Pages
// (schedule, appointments, products, account) scroll and take your
// `NavigationStack`'s title; blocks (member card, reservations, passes) size
// to their content, for your own `ScrollView` or `List`.

/// The business's schedule: every upcoming class and event, by list, week
/// or month, with its filters and the viewer's own bookings behind
/// "My sessions". `<sessions-schedule>` on the web.
///
/// Put it in a `NavigationStack`, which gives it its title and filter bar.
public struct SessionsScheduleView: View {
    /// How the schedule lays out its sessions.
    public enum Layout: String, Sendable, Hashable, CaseIterable {
        /// The layout the viewer last picked, else the list.
        case automatic
        /// Day by day.
        case list
        /// A week at a time.
        case week
        /// A month calendar.
        case month
    }

    private let layout: Layout
    private let location: String?

    /// - Parameters:
    ///   - view: The layout to open on. A layout the viewer picks still wins
    ///     next time, as it does on the web.
    ///   - location: One location's schedule, by its page slug (`downtown`
    ///     in `/@handle/locations/downtown`). Nil shows every location, with
    ///     the business's location switcher.
    public init(view: Layout = .automatic, location: String? = nil) {
        self.layout = view
        self.location = location
    }

    public var body: some View {
        #if canImport(UIKit)
        BuyerScheduleView(
            ownsNavigationStack: false,
            modeStorageKey: layout == .automatic ? "SessionsKit.scheduleMode" : "SessionsKit.scheduleMode.\(layout.rawValue)",
            initialMode: layout.mode,
            locationSlug: location.flatMap { $0.isEmpty ? nil : $0.lowercased() }
        )
        .kitScope()
        #endif
    }
}

#if canImport(UIKit)
private extension SessionsScheduleView.Layout {
    var mode: ScheduleViewMode {
        switch self {
        case .automatic, .list: .list
        case .week: .week
        case .month: .month
        }
    }
}
#endif

/// The business's appointments: what can be booked by the slot, each
/// opening its availability and booking over your screen.
/// `<sessions-schedule structure="booking">` on the web.
public struct SessionsAppointmentsView: View {
    /// For the business of the enclosing `.sessions(…)` (or the Info.plist).
    public init() {}

    public var body: some View {
        #if canImport(UIKit)
        KitAppointmentsPage().kitScope()
        #endif
    }
}

/// The business's passes, memberships, gift cards and goods, each opening
/// its sheet — terms, then checkout. `<sessions-products>` on the web.
public struct SessionsProductsView: View {
    /// For the business of the enclosing `.sessions(…)` (or the Info.plist).
    public init() {}

    public var body: some View {
        #if canImport(UIKit)
        BuyerProductsView(embedded: true).kitScope()
        #endif
    }
}

/// The viewer's account with the business: "You at <business>", their
/// upcoming bookings, passes, challenges and settings; signed out, the
/// business's sign-in page. `<sessions-account>` on the web.
public struct SessionsAccountView: View {
    /// For the business of the enclosing `.sessions(…)` (or the Info.plist).
    public init() {}

    public var body: some View {
        #if canImport(UIKit)
        BuyerAccountView(showsUpcoming: true).kitScope()
        #endif
    }
}

/// "You at <business>": the signed-in viewer's next place, the pass they'd
/// use and their challenge. Draws nothing signed out.
/// `<sessions-account-card>` on the web.
public struct SessionsMemberCard: View {
    /// For the business of the enclosing `.sessions(…)` (or the Info.plist).
    public init() {}

    public var body: some View {
        #if canImport(UIKit)
        BuyerMemberCard().kitScope()
        #endif
    }
}

/// The viewer's upcoming bookings with the business, each opening its
/// session; signed out, a way to sign in. `<sessions-reservations>` on the web.
public struct SessionsReservationsView: View {
    /// For the business of the enclosing `.sessions(…)` (or the Info.plist).
    public init() {}

    public var body: some View {
        #if canImport(UIKit)
        BuyerReservationsView().kitScope()
        #endif
    }
}

/// The viewer's passes and memberships with the business, each opening its
/// details; signed out, a way to sign in. `<sessions-active-products>` on
/// the web.
public struct SessionsPassesView: View {
    /// For the business of the enclosing `.sessions(…)` (or the Info.plist).
    public init() {}

    public var body: some View {
        #if canImport(UIKit)
        BuyerPassesView().kitScope()
        #endif
    }
}

public extension View {
    /// Presents one of the business's sessions in the session sheet while
    /// `session` holds its ID — its details, booking, spot picker, contracts
    /// and checkout. Closing the sheet sets it back to nil.
    /// `<sessions-sheet session>` on the web.
    func sessionsSheet(session: Binding<String?>) -> some View {
        background {
            #if canImport(UIKit)
            KitSessionSheetPresenter(session: session).kitScope()
            #endif
        }
    }

    /// Presents booking for one of the business's appointments while
    /// `isPresented` is true: its availability, or — with `start` — that
    /// time already chosen (the slot's own length is what's booked).
    /// `<sessions-sheet activity start>` on the web.
    ///
    /// - Parameters:
    ///   - activity: The bookable activity's ID.
    ///   - start: A time to open on, chosen when it's still available.
    func sessionsSheet(activity: String, start: Date? = nil, isPresented: Binding<Bool>) -> some View {
        background {
            #if canImport(UIKit)
            KitAppointmentSheetPresenter(activity: activity, start: start, isPresented: isPresented).kitScope()
            #endif
        }
    }

    /// Presents one of the business's products — its terms, then checkout —
    /// while `product` holds its ID. Closing the sheet sets it back to nil.
    /// `<sessions-product-sheet product>` on the web.
    func sessionsProductSheet(product: Binding<String?>) -> some View {
        background {
            #if canImport(UIKit)
            KitProductSheetPresenter(product: product).kitScope()
            #endif
        }
    }
}

#if canImport(UIKit)
/// The appointments page: the bookable activities, scrolling, on the page
/// background.
private struct KitAppointmentsPage: View {
    @Environment(BuyerHost.self) private var session
    @Environment(\.brandTheme) private var brand

    var body: some View {
        ScrollView {
            BookingSection(handle: session.handle)
                .padding()
        }
        .background(brand.surfaceSecondaryBackground)
    }
}

/// `.sessionsSheet(session:)`'s presenter, behind the host's view.
private struct KitSessionSheetPresenter: View {
    @Binding var session: String?
    @Environment(BuyerHost.self) private var host

    var body: some View {
        Color.clear
            .sheet(item: presented) { presented in
                KitSessionSheet(
                    session: SessionRef(id: presented.id, handle: host.handle, title: "", startAt: .now, endAt: nil),
                    onClose: { session = nil }
                )
            }
    }

    private var presented: Binding<PresentedID?> {
        Binding(
            get: { session.flatMap { $0.isEmpty ? nil : PresentedID(id: KitLink.sessionID($0)) } },
            set: { if $0 == nil { session = nil } }
        )
    }
}

/// `.sessionsSheet(activity:start:isPresented:)`'s presenter: loads the
/// business's bookable activities, then books the one asked for.
private struct KitAppointmentSheetPresenter: View {
    let activity: String
    let start: Date?
    @Binding var isPresented: Bool
    @Environment(BuyerHost.self) private var session
    @Environment(VerticalsHost.self) private var verticals
    @Environment(\.brandTheme) private var brand
    @State private var model: BookingSectionModel?

    var body: some View {
        Color.clear
            .task(id: isPresented) {
                guard isPresented, model == nil else { return }
                let section = BookingSectionModel(host: verticals, handle: session.handle)
                model = section
                await section.load()
                if bookable == nil { isPresented = false }
            }
            .sheet(isPresented: Binding(get: { isPresented && bookable != nil }, set: { isPresented = $0 })) {
                if let bookable {
                    NavigationStack {
                        AppointmentBookingView(activity: bookable, initialStart: start)
                            .toolbar { SessionsCloseToolbarItem { isPresented = false } }
                    }
                    .presentationBackground(brand.surfaceSecondaryBackground)
                }
            }
    }

    private var bookable: BookableActivity? {
        let wanted = KitLink.globalID("Activity", activity)
        return model?.activities.first { $0.id == wanted || $0.id.rawValue == activity }
    }
}

/// `.sessionsProductSheet(product:)`'s presenter.
private struct KitProductSheetPresenter: View {
    @Binding var product: String?

    var body: some View {
        Color.clear.buyerProductSheet(productID: Binding(
            get: { product.flatMap { $0.isEmpty ? nil : ID($0) } },
            set: { product = $0?.rawValue }
        ))
    }
}

private struct PresentedID: Identifiable, Hashable {
    let id: ID
}
#endif

#if canImport(UIKit)
import SwiftUI
import UIKit
import MapKit
import CoreLocation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels
import SessionsVerticals

/// A session's page: its photo, when and where, who leads it, the viewer's
/// place, and Book. Pushed by the white label's schedule, paged in its
/// carousel, and presented as Sessions Kit's session sheet.
public struct SessionDetailView: View {
    let sessionId: ID
    let handle: String
    let title: String
    /// When false (e.g. inside the swipeable carousel), the view doesn't set
    /// its own navigation title so the carousel can own it.
    var showsNavigationTitle: Bool = true
    /// Bottom safe-area inset to clear under the sticky action bar. The carousel
    /// card bleeds past the home indicator, so it passes the real inset down;
    /// standalone (nav-pushed) usage leaves it 0 and relies on the safe area.
    var stickyBottomInset: CGFloat = 0
    /// Carousel-only pull-to-dismiss, bridged from the body's underlying
    /// `UIScrollView`: `onPull` reports the live downward translation while the
    /// body is pinned at its top (so the sheet follows the finger 1:1), and
    /// `onPullEnded` gives the final translation + velocity on release.
    var onPull: ((CGFloat) -> Void)? = nil
    var onPullEnded: ((CGFloat, CGFloat) -> Void)? = nil
    /// What the row that opened the page knew, drawn until the session loads.
    var preview: SessionDetailPreview? = nil

    public init(
        sessionId: ID,
        handle: String,
        title: String,
        showsNavigationTitle: Bool = true,
        stickyBottomInset: CGFloat = 0,
        onPull: ((CGFloat) -> Void)? = nil,
        onPullEnded: ((CGFloat, CGFloat) -> Void)? = nil,
        preview: SessionDetailPreview? = nil
    ) {
        self.sessionId = sessionId
        self.handle = handle
        self.title = title
        self.showsNavigationTitle = showsNavigationTitle
        self.stickyBottomInset = stickyBottomInset
        self.onPull = onPull
        self.onPullEnded = onPullEnded
        self.preview = preview
    }

    @Environment(BuyerHost.self) private var session
    @Environment(BusinessChromeModel.self) private var chrome
    @Environment(\.brandTheme) private var brand
    @State private var confirmingOfferAge = false
    @State private var model: SessionDetailModel?
    /// The session opened in the shared booking flow.
    @State private var bookingTarget: BookingTarget?
    @State private var selectedInstructor: BusinessCatalogModel.Instructor?
    @State private var confirmation: ConfirmationRequest?
    /// The booking's own actions: Update, Reschedule, Change spot, the door
    /// code and whether the viewer is coming.
    @State private var management: BookingManagementModel?
    /// The Share sheet is up: the session's card, then the ways to send it.
    @State private var sharing = false
    /// The body's title heading is on screen, so the bar leaves the title out.
    @State private var headingVisible = true
    @Environment(VerticalsHost.self) private var host
    @Environment(BuyerRouter.self) private var router
    @Environment(CarouselPresenter.self) private var carousel
    @Environment(\.openURL) private var openURL
    /// The host's own pages for the page's links, when it pushes them.
    @Environment(\.buyerSessionLinks) private var links
    /// A link the page pushed, through `links`.
    @State private var pushed: BuyerSessionLink?

    /// A notification's deep link knows only the session's id, so it pushes
    /// with no title and takes the loaded session's.
    private var navigationTitle: String {
        guard title.isEmpty, case .loaded(let payload) = model?.status else { return title }
        return payload.summary.title
    }

    public var body: some View {
        Group {
            if let model {
                content(model)
            } else if let preview {
                // Before `.task` has made the model: the row, not a skeleton.
                page(shown(preview: preview), model: nil)
            } else {
                skeleton
            }
        }
        .modifier(NavTitleIf(show: showsNavigationTitle, title: pageDrawsHeading && headingVisible ? "" : navigationTitle))
        .sessionsConfirmation($confirmation)
        // Siri can act on "this session" while it's on screen.
        .background { session.sessionIntents?.onscreen(intentEntity) }
        .onChange(of: intentEntity?.id, initial: true) { _, _ in
            intentEntityLoaded()
        }
        .onChange(of: bookingTarget?.id) { _, id in
            if id != nil, let intentEntity { session.sessionIntents?.startedBooking(intentEntity) }
        }
        .background(brand.surfaceSecondaryBackground)
        // Share: in the bar when pushed; in the carousel, whose card has no
        // bar, a round button floating at the card's top corner.
        .toolbar {
            if showsNavigationTitle, sharePayload != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { sharing = true } label: {
                        Label(LinkShareSheet.actionLabel, systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            if !showsNavigationTitle, sharePayload != nil {
                Button { sharing = true } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.body.weight(.semibold))
                        .frame(width: 36, height: 36)
                        .background(.regularMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(LinkShareSheet.actionLabel)
                .padding(SessionsSpacing.md)
            }
        }
        .sheet(isPresented: $sharing) {
            if let share = sharePayload {
                LinkShareSheet(url: share.url, preview: share.preview)
                    .brandTheme(brand)
                    .tint(brand.accentTextColor)
            }
        }
        .task {
            let m: SessionDetailModel
            if let existing = model {
                m = existing
            } else {
                m = SessionDetailModel(
                    client: session.client,
                    sessionId: sessionId,
                    handle: handle,
                    merchantName: chrome.chrome?.name ?? "Sessions",
                    preview: preview
                )
                model = m
            }
            // Loads on first appearance, and retries when a previous load was
            // cancelled by the carousel recycling this page (see `needsLoad`).
            if m.needsLoad {
                await m.load()
            }
        }
        // A business the host loads beside the page names the charge once it has.
        .onChange(of: chrome.chrome?.name) { _, name in
            if let name { model?.merchantName = name }
        }
        .modifier(LinkDestinations(links: links, pushed: $pushed))
        .sheet(item: $bookingTarget, onDismiss: {
            Task { await model?.load() }
        }) { target in
            NavigationStack {
                // Booked: re-read beneath the sheet, so the session is settled
                // by the time it leaves.
                SessionBookingView(sessionId: target.id, title: target.title, onBooked: {
                    Task {
                        await model?.load()
                        session.booked(bookedEvent(target))
                    }
                    session.bookingsChanged()
                }, onClose: { bookingTarget = nil })
            }
            .brandTheme(brand)
            .tint(brand.accentTextColor)
            .presentationBackground(brand.surfaceSecondaryBackground)
        }
        .sheet(item: $selectedInstructor) { instructor in
            StaffSheet(
                staff: StaffPreview(id: instructor.id, name: instructor.name, photoURL: instructor.avatarURL, photoThumbHash: instructor.thumbHash),
                sessionId: sessionId,
                onOpenSession: { tapped, upcoming in
                    // A host that pushes its own pages pushes the session.
                    if links != nil {
                        pushed = .session(id: tapped.id, handle: handle, title: tapped.title)
                        return
                    }
                    // The staff member's upcoming sessions in the swipeable
                    // carousel, centred on the tapped one.
                    carousel.present(
                        items: upcoming.map {
                            SessionRef(id: $0.id, handle: session.handle, title: $0.title, startAt: $0.startAt, endAt: $0.endAt)
                        },
                        selection: tapped.id
                    )
                },
                // The schedule, filtered to them — where the host has one to switch to.
                onSeeAll: router.offers(.schedule) ? { router.showSchedule(filteredByStaff: instructor.name) } : nil
            )
                .environment(host)
                .brandTheme(brand)
                .tint(brand.accentTextColor)
        }
        .task(id: activeBookingId) {
            guard let activeBookingId else {
                management = nil
                return
            }
            if management?.bookingId != activeBookingId {
                management = BookingManagementModel(host: host, bookingId: activeBookingId) {
                    Task { await model?.load() }
                }
            }
            // The Lock Screen's QR button: the code to show at the door,
            // once the booking is in hand.
            if let management, session.sessionIntents?.consumeCheckInRequest(sessionId) == true {
                if management.booking == nil { await management.load() }
                management.sheet = management.doorAction ?? .checkIn
            }
        }
        .bookingManagementSheets(management)
    }

    /// The loaded session as Siri, Spotlight and Shortcuts see it, for an
    /// app with intents.
    private var intentEntity: SessionPageIntentInfo? {
        guard session.sessionIntents != nil,
              case .loaded(let payload) = model?.status, let start = payload.summary.startAt?.date else { return nil }
        let summary = payload.summary
        return SessionPageIntentInfo(
            id: summary.id.rawValue,
            title: summary.title,
            activityName: summary.activityName,
            startDate: start,
            endDate: summary.endAt?.date,
            businessName: chrome.chrome?.name ?? handle,
            businessHandle: handle,
            locationName: summary.locationName,
            availability: summary.availability,
            cost: summary.cost,
            currencyCode: summary.currencyCode,
            waitlistEnabled: summary.waitlistEnabled,
            timeZone: chrome.chrome.flatMap { TimeZone(identifier: $0.timezone) },
            url: summary.webURL ?? session.origin.appending(path: "@\(handle)")
        )
    }

    /// Once the session has loaded: tells the system it was viewed, and
    /// opens its booking flow if a Siri "book" intent brought the viewer
    /// here — the same flow the Book button opens, which confirms and
    /// charges in the app, never from Siri.
    private func intentEntityLoaded() {
        guard let intents = session.sessionIntents, let intentEntity, let model,
              case .loaded(let payload) = model.status else { return }
        intents.viewed(intentEntity)
        guard intents.consumeBookingRequest(sessionId) else { return }
        let target = BookingTarget(id: payload.summary.id, title: payload.summary.title)
        switch model.primaryAction(isSignedIn: session.isSignedIn) {
        case .register:
            bookingTarget = target
        case .signIn:
            session.requestSignIn(.purpose(.book(payload.summary.title, on: payload.summary.startAt?.date, with: nil))) {
                Task {
                    await model.load()
                    guard case .register? = model.primaryAction(isSignedIn: true) else { return }
                    bookingTarget = target
                }
            }
        default:
            // Already holds a place, or books on the web: the page shows how.
            break
        }
    }

    /// What was booked, as the page reads it once it has re-read the session.
    private func bookedEvent(_ target: BookingTarget) -> BuyerBookingEvent {
        var booking: SessionDetailModel.MyBooking?
        var startAt: Date?
        if case .loaded(let payload) = model?.status {
            booking = payload.myBooking
            startAt = payload.summary.startAt?.date
        }
        return BuyerBookingEvent(
            bookingID: booking?.id,
            sessionID: target.id,
            title: target.title,
            startAt: startAt,
            waitlisted: booking.map { $0.status != .confirmed } ?? false
        )
    }

    /// The held or queued booking the card shows, once the session has loaded.
    private var activeBookingId: ID? {
        guard case .loaded(let payload) = model?.status,
              let booking = payload.myBooking, booking.status != .cancelled else { return nil }
        return booking.id
    }

    /// What the page draws: the loaded session, or — until it arrives — the
    /// row it was opened from. One shape for both, so the body (and its map)
    /// stays put as the session lands on it.
    private struct Shown {
        let content: SessionDetailContent
        let booking: SessionDetailBooking?
        /// Nil while the row's preview is drawn: every action waits for it.
        let payload: SessionDetailModel.Payload?
        let instructors: [BusinessCatalogModel.Instructor]
    }

    private func shown(_ payload: SessionDetailModel.Payload) -> Shown {
        Shown(
            content: detailContent(payload.summary),
            booking: detailBooking(payload),
            payload: payload,
            instructors: payload.summary.instructorDetails
        )
    }

    private func shown(preview: SessionDetailPreview) -> Shown {
        Shown(
            content: SessionDetailContent(preview: preview),
            booking: preview.booking.map(SessionDetailBooking.init(previewing:)),
            payload: nil,
            instructors: preview.instructors.map {
                BusinessCatalogModel.Instructor(id: $0.id, name: $0.name, avatarURL: $0.photoURL, thumbHash: $0.photoThumbHash)
            }
        )
    }

    /// A page opened on a row: the row's preview, then the session, drawn in
    /// one place so the session lands where the preview stood (the map's
    /// state and the scroll position with it) rather than through the
    /// skeleton's crossfade. Nil for a page opened without one, or while its
    /// failure shows.
    private func openedOnRow(_ model: SessionDetailModel) -> Shown? {
        guard model.preview != nil else { return nil }
        if case .loaded(let payload) = model.status { return shown(payload) }
        return model.shownPreview.map(shown(preview:))
    }

    /// The page itself is drawn — the loaded session or the row's preview —
    /// so its heading says the title. A skeleton, a failure or an empty page
    /// has none, and the bar keeps the title.
    private var pageDrawsHeading: Bool {
        guard let model else { return preview != nil }
        if case .loaded = model.status { return true }
        return openedOnRow(model) != nil
    }

    @ViewBuilder
    private func content(_ model: SessionDetailModel) -> some View {
        if let shown = openedOnRow(model) {
            page(shown, model: model)
        } else {
            LoadingView(model.status, retry: { Task { await model.load() } }) { payload in
                page(shown(payload), model: model)
            } empty: {
                SessionsEmptyState(
                    L10n.string("sessionDetail.notFound"),
                    systemImage: "calendar.badge.exclamationmark"
                )
            } skeleton: {
                skeleton
            }
        }
    }

    /// `model` is nil only for the frame before `.task` makes it, when the
    /// row's preview is drawn and nothing on it acts yet.
    private func page(_ shown: Shown, model: SessionDetailModel?) -> some View {
        let payload = shown.payload
        // A session with a photo opens on it, edge to edge: up under the bar
        // and the status bar when pushed, under the card's grabber in the carousel.
        let leadsWithCover = SessionDetailBody.leadsWithCover(shown.content)
        return GeometryReader { geometry in
          ScrollView {
          ZStack(alignment: .top) {
            // Carousel: bridge the body's UIScrollView for follow-the-finger
            // pull-to-dismiss. Placed as a real (zero-size) child of the
            // scroll content so it can reliably find the enclosing scroll
            // view by walking its superview chain.
            if !showsNavigationTitle {
                ScrollPullToDismiss(
                    onPull: { onPull?($0) },
                    onEnded: { onPullEnded?($0, $1) }
                )
                .frame(width: 0, height: 0)
            }

            // The shared body Sessions Go draws too. It leads with the title
            // and when (the carousel card's header is just its grabber);
            // pushed standalone, the nav bar takes the title once that
            // heading scrolls away.
            SessionDetailBody(
                content: shown.content,
                booking: shown.booking,
                showsHeading: true,
                onHeadingVisibilityChange: { headingVisible = $0 },
                coverTopInset: leadsWithCover && showsNavigationTitle ? geometry.safeAreaInsets.top : 0,
                isWorking: model?.isWorking ?? false,
                actionError: model?.actionError,
                management: management,
                onOpenInstructor: { tapped in
                    selectedInstructor = shown.instructors.first { $0.id == tapped.id }
                },
                onInviteGuest: {
                    if let payload { inviteGuest(payload.summary) }
                },
                onAcceptOffer: {
                    guard let payload, let model else { return }
                    if payload.summary.admissionAge.minimumAge != nil {
                        confirmingOfferAge = true
                    } else {
                        Task { await model.acceptOffer() }
                    }
                },
                onCancel: {
                    if let payload, let model, let booking = payload.myBooking {
                        confirmation = cancelRequest(summary: payload.summary, booking: booking, model: model)
                    }
                },
                // The class's own dates: the schedule, filtered to it —
                // where the host has one to switch to, or the host's page
                // for them.
                onOpenAllDates: payload?.summary.datesLink.flatMap { link in
                    if links != nil {
                        return { pushed = .classDates(handle: link.handle, activityID: link.activityId) }
                    }
                    guard router.offers(.schedule) else { return nil }
                    return {
                        carousel.dismiss()
                        router.showSchedule(filteredByActivity: link.activityId)
                    }
                },
                // "Book more at <business>": the app is the business, so its
                // schedule, from today.
                bookMore: chrome.chrome.flatMap { chrome in
                    // A host that pushes its own pages: the business's page.
                    if links != nil {
                        return SessionDetailBody.BookMore(businessName: chrome.name, saysTickets: payload?.summary.saysTickets ?? false) {
                            pushed = .business(handle: handle, name: chrome.name)
                        }
                    }
                    guard router.offers(.schedule) else { return nil }
                    return SessionDetailBody.BookMore(businessName: chrome.name, saysTickets: payload?.summary.saysTickets ?? false) {
                        carousel.dismiss()
                        router.showScheduleToday()
                    }
                },
                guests: payload.map { bookedGuests($0) } ?? [],
                // A guest's booking changed from its sheet: the page rereads.
                onGuestChanged: { Task { await model?.load() } }
            )
            .padding(.horizontal, SessionsSpacing.lg)
            .padding(.bottom, SessionsSpacing.lg)
            // A photo runs to the top edge; without one, carousel mode clears
            // the card's floating grabber and standalone clears the nav bar.
            .padding(.top, leadsWithCover ? 0 : showsNavigationTitle ? SessionsSpacing.md : SessionsSpacing.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
          }
          }
          .ignoresSafeArea(.container, edges: leadsWithCover && showsNavigationTitle ? .top : [])
        }
        // Standalone push keeps pull-to-refresh; the carousel drops it (it
        // read as a stray spinner and the body pull now dismisses instead).
        .modifier(RefreshIfStandalone(
            enabled: showsNavigationTitle,
            onRefresh: { await model?.load() }
        ))
        .admissionAgeOfferConfirmation(
            payload?.summary.admissionAge ?? AdmissionAge.none,
            party: (payload?.myBooking?.admissions ?? 1) >= 2,
            isPresented: $confirmingOfferAge
        ) {
            Task { await model?.acceptOffer(ageRuleAccepted: true) }
        }
        // Pin the primary CTA to the bottom; the body scrolls beneath it.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let payload, let model {
                bottomActionBar(payload: payload, model: model)
            } else if shown.booking == nil {
                // A row knows nothing of whether the viewer can book: the
                // button's place, held until the session says.
                actionBar {
                    Button {} label: { Text(L10n.string("sessionDetail.register")) }
                        .buttonStyle(.sessions(.primary))
                        .skeleton()
                }
            }
        }
    }

    /// The shared body's shape while the session loads, in the loaded paddings.
    private var skeleton: some View {
        SessionDetailBodySkeleton(showsHeading: true)
            .padding(.horizontal)
            .padding(.top, showsNavigationTitle ? SessionsSpacing.md : SessionsSpacing.xl)
    }

    private func detailContent(_ summary: SessionDetailModel.Summary) -> SessionDetailContent {
        SessionDetailContent(
            id: summary.id,
            title: summary.title,
            startAt: summary.startAt?.date,
            endAt: summary.endAt?.date,
            eventDateLine: summary.eventDateLine,
            price: summary.price,
            availability: summary.availability,
            waitlistEnabled: summary.waitlistEnabled,
            description: summary.description,
            locationName: summary.locationName,
            locationAddress: summary.locationAddress,
            latitude: summary.latitude,
            longitude: summary.longitude,
            instructors: summary.instructorDetails.map {
                .init(id: $0.id, name: $0.name, photoURL: $0.avatarURL, photoThumbHash: $0.thumbHash, pronouns: $0.pronouns, role: $0.role)
            },
            lineup: summary.lineup,
            trailer: summary.trailer,
            admissionAge: summary.admissionAge,
            datesLink: summary.datesLink,
            isLeagueFixture: summary.isLeagueFixture,
            saysTickets: summary.saysTickets,
            coverImageURL: summary.coverImageURL,
            coverThumbHash: summary.coverThumbHash
        )
        .withBusinessClock(summary.timeZoneIdentifier, metadata: summary.metadata)
    }

    private func detailBooking(_ payload: SessionDetailModel.Payload) -> SessionDetailBooking? {
        guard let booking = payload.myBooking, booking.status != .cancelled else { return nil }
        let summary = payload.summary
        let confirmed = booking.status == .confirmed
        let money = { (subunits: Int) in CostFormatter.format(subunits: subunits, currencyCode: summary.currencyCode ?? "CAD") }
        return SessionDetailBooking(
            status: cardStatus(for: booking),
            bookedOn: booking.createdAt,
            calendarURL: summary.calendarURL,
            googleCalendarURL: summary.googleCalendarURL,
            detailURL: booking.detailURL,
            confirmationCode: confirmed ? booking.confirmationCode : nil,
            // Reopened, the confirmation has long gone out: the rows are
            // what is still to come.
            timeline: confirmed ? BookingTimeline.rows(
                justBooked: false,
                ticketed: summary.saysTickets,
                freeCancellationUntil: summary.freeCancellationUntil,
                startAt: summary.startAt?.date,
                placeName: summary.locationName,
                timeZone: summary.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current
            ) : [],
            payment: booking.payment.flatMap { BookingPaymentLine($0, money: money) },
            cancelDetail: CancellationNotice.entryDetail(
                onWaitlist: !confirmed,
                preview: booking.cancellationPreview,
                paidSomething: booking.payment?.paidSomething ?? ((booking.purchaseTotal ?? 0) > 0),
                fundedByMembership: booking.fundedByMembership,
                fundedByPass: booking.payment?.credit?.kind == .pass,
                money: money
            ),
            sellsTickets: summary.sellsTickets && summary.saysTickets
        )
    }

    /// The places the viewer booked for others, for the booked card's steps.
    private func bookedGuests(_ payload: SessionDetailModel.Payload) -> [BookedGuest] {
        let money = { (subunits: Int) in CostFormatter.format(subunits: subunits, currencyCode: payload.summary.currencyCode ?? "CAD") }
        // An unnamed guest is "Guest 1", "Guest 2", counted among the unnamed.
        var unnamed = 0
        return payload.guests.map {
            if $0.name == nil { unnamed += 1 }
            return BookedGuest(
                id: $0.id.rawValue,
                name: $0.name ?? BookedGuest.unnamedName(unnamed),
                isNamed: $0.name != nil,
                avatarURL: $0.avatarURL,
                avatarThumbHash: $0.avatarThumbHash,
                spotId: $0.spotId,
                spotLabel: $0.spotLabel,
                payment: BookingPaymentLine($0.payment, money: money),
                confirmationCode: $0.confirmationCode
            )
        }
    }

    private func cancelRequest(
        summary: SessionDetailModel.Summary,
        booking: SessionDetailModel.MyBooking,
        model: SessionDetailModel
    ) -> ConfirmationRequest {
        let onWaitlist = booking.status != .confirmed
        return ConfirmationRequest(
            title: CancellationNotice.title(sessionName: summary.title, onWaitlist: onWaitlist),
            // What happens to the payment, from the booking's cancellation
            // preview — the web session sheet's confirmation copy.
            message: CancellationNotice.message(
                sessionName: summary.title,
                onWaitlist: onWaitlist,
                preview: booking.cancellationPreview,
                purchaseTotal: booking.purchaseTotal,
                fundedByMembership: booking.fundedByMembership,
                money: { CostFormatter.format(subunits: $0) }
            ),
            confirmLabel: CancellationNotice.action(onWaitlist: onWaitlist),
            illustration: CancellationNotice.illustration(onWaitlist: onWaitlist),
            successMessage: CancellationNotice.success(sessionName: summary.title, onWaitlist: onWaitlist),
            failureMessage: CancellationNotice.failure(sessionName: summary.title, onWaitlist: onWaitlist)
        ) {
            try await model.cancelBooking()
            if let entity = intentEntity {
                session.sessionIntents?.cancelled(entity, SessionPageCancelledBooking(
                    id: booking.id,
                    waitlisted: onWaitlist,
                    waitlistPosition: booking.waitlistPosition,
                    places: booking.admissions
                ))
            }
            session.bookingsChanged()
        }
    }

    private func cardStatus(for booking: SessionDetailModel.MyBooking) -> BookingStatusCard.Status {
        switch booking.status {
        case .confirmed: return .confirmed
        case .waitlisted: return .waitlisted(position: booking.waitlistPosition)
        case .offered: return .offered
        case .cancelled, .unknown: return .cancelled
        }
    }

    /// The shared booking flow books a guest once the viewer has a place.
    private func inviteGuest(_ summary: SessionDetailModel.Summary) {
        bookingTarget = BookingTarget(id: summary.id, title: summary.title)
    }

    /// Sticky bottom bar holding the primary CTA. Only rendered when there's an
    /// actionable button (register / pay online / sign in) — a registered viewer
    /// manages their booking from the status card, so the bar is empty then. The
    /// surface background bleeds to the bottom edge so scrolling content is
    /// hidden behind it, and `stickyBottomInset` clears the home indicator.
    @ViewBuilder
    private func bottomActionBar(payload: SessionDetailModel.Payload, model: SessionDetailModel) -> some View {
        switch model.primaryAction(isSignedIn: session.isSignedIn) {
        case .register, .openInSafari, .signIn:
            actionBar { primaryButton(payload: payload, model: model) }
        case .cancel, .none:
            EmptyView()
        }
    }

    /// The sticky bar's padding and surface around its one button.
    private func actionBar(@ViewBuilder _ button: () -> some View) -> some View {
        button()
            .padding(.horizontal)
            .padding(.top, SessionsSpacing.sm)
            .padding(.bottom, stickyBottomInset > 0 ? stickyBottomInset + SessionsSpacing.sm : SessionsSpacing.md)
            .frame(maxWidth: .infinity)
            .background(brand.surfaceSecondaryBackground.ignoresSafeArea(edges: .bottom))
    }

    /// "Get tickets" for a performance selling ticket types, as the web's
    /// session sheet and Android say; "Book" for everything else.
    private func primaryLabel(_ summary: SessionDetailModel.Summary) -> String {
        SessionPageAction.ticketsLabel(sellsTickets: summary.sellsTickets, saysTickets: summary.saysTickets)
            ?? L10n.string("sessionDetail.register")
    }

    @ViewBuilder
    private func primaryButton(payload: SessionDetailModel.Payload, model: SessionDetailModel) -> some View {
        let action = model.primaryAction(isSignedIn: session.isSignedIn)
        switch action {
        case .register:
            // Every session books through the shared flow: ticket types and
            // seats, who's attending, the waitlist, payment and the form.
            Button {
                bookingTarget = BookingTarget(id: payload.summary.id, title: payload.summary.title)
            } label: {
                Text(primaryLabel(payload.summary))
            }
            .buttonStyle(.sessions(.primary))
        case .openInSafari(let url):
            Button {
                UIApplication.shared.open(url)
            } label: {
                Label(L10n.string("sessionDetail.payOnline"), systemImage: "safari")
            }
            .buttonStyle(.sessions(.primary))
        case .cancel:
            // A registered viewer's actions (cancel / accept offer) live in the
            // booking-status card at the top of the body, so the bottom
            // primary slot is empty here.
            EmptyView()
        case .signIn:
            // Signed out, the same Register signs the viewer in first, reloads
            // the session as them (they may already hold a place) and then
            // opens the booking — no "Sign in to book" and no second tap.
            Button {
                session.requestSignIn(.purpose(.book(payload.summary.title, on: payload.summary.startAt?.date, with: nil))) {
                    Task {
                        await model.load()
                        guard case .register? = model.primaryAction(isSignedIn: true) else { return }
                        bookingTarget = BookingTarget(id: payload.summary.id, title: payload.summary.title)
                    }
                }
            } label: {
                Text(primaryLabel(payload.summary))
            }
            .buttonStyle(.sessions(.primary))
        case .none:
            EmptyView()
        }
    }
}

/// Pushes the host's page for a link, for a host with `BuyerSessionLinks`;
/// nothing for one without, whose page may sit outside a `NavigationStack`.
private struct LinkDestinations: ViewModifier {
    let links: BuyerSessionLinks?
    @Binding var pushed: BuyerSessionLink?

    func body(content: Content) -> some View {
        if let links {
            content.navigationDestination(item: $pushed) { links.destination($0) }
        } else {
            content
        }
    }
}

/// Applies an inline navigation title only when `show` is true.
private struct NavTitleIf: ViewModifier {
    let show: Bool
    let title: String
    func body(content: Content) -> some View {
        if show {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
        } else {
            content
        }
    }
}

/// Adds pull-to-refresh only for the standalone (nav-pushed) session view; the
/// carousel card drops it (the body pull dismisses the sheet instead).
private struct RefreshIfStandalone: ViewModifier {
    let enabled: Bool
    let onRefresh: () async -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.refreshable { await onRefresh() }
        } else {
            content
        }
    }
}

/// A session opened in the shared booking flow.
extension SessionDetailView {
    /// The loaded session's public page and its card, for Share.
    fileprivate var sharePayload: (url: URL, preview: LinkSharePreview)? {
        guard case .loaded(let payload) = model?.status, let url = payload.summary.webURL else { return nil }
        let photo = payload.summary.coverImageURL.flatMap {
            URL(string: $0.relativeString, relativeTo: session.origin)?.absoluteURL
        }
        return (url, LinkSharePreview(imageURL: payload.summary.linkPreviewImageURL, title: payload.summary.title, photoURL: photo))
    }
}

private struct BookingTarget: Identifiable {
    let id: ID
    let title: String
}
#endif

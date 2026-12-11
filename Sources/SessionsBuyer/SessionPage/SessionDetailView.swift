#if canImport(UIKit)
import SwiftUI
import UIKit
import MapKit
import CoreLocation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsHomeBlocks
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
    @Environment(\.businessVocabulary) private var inheritedVocabulary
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
    /// The page has started to leave (see `onPageLeaving`): Share fades.
    @State private var barLeaving = false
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
    /// The business the page belongs to, where the host names it in the
    /// bar: its brand pill, which takes the session's title once the
    /// page's own heading has scrolled under the bar.
    @Environment(\.businessNav) private var businessNav
    /// The carousel card the page sits in, which grows into a full page as
    /// the page scrolls; the page then floats a header of its own.
    @Environment(\.sheetCarouselCard) private var card
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A notification's deep link knows only the session's id, so it pushes
    /// with no title and takes the loaded session's.
    private var navigationTitle: String {
        guard title.isEmpty, case .loaded(let payload) = model?.status else { return title }
        return payload.summary.title
    }

    /// What the page opens on: the row's preview, else as much as the link
    /// carried (the title, when it had one). Either way the page's own shape
    /// draws from the first frame — the photo's band, the heading, the
    /// facts and the button at their real sizes — and the session lands on
    /// it, rather than a generic skeleton giving way to a different layout.
    private var openingPreview: SessionDetailPreview {
        preview ?? SessionDetailPreview(id: sessionId, title: title, startAt: nil, endAt: nil, knowsDetails: false)
    }

    /// "Thu, Dec 10 · 7:00 PM", on the business's clock: what the heading
    /// says, small, for the bar's pill and a card's header once it has gone.
    private var barWhen: String? {
        let start: Date?
        var zone: TimeZone? = nil
        if case .loaded(let payload) = model?.status {
            start = payload.summary.startAt?.date
            zone = payload.summary.timeZoneIdentifier.flatMap(TimeZone.init(identifier:))
        } else {
            start = openingPreview.startAt
        }
        guard let start else { return nil }
        let zoneNow = zone ?? chrome.chrome.flatMap { TimeZone(identifier: $0.timezone) } ?? .autoupdatingCurrent
        let day = start.formatted(Date.FormatStyle(timeZone: zoneNow).weekday(.abbreviated).month(.abbreviated).day())
        let time = start.formatted(Date.FormatStyle(timeZone: zoneNow).hour().minute())
        return "\(day) · \(time)"
    }

    /// The session's key image for its row in the business's menu, where
    /// the other rows have symbols: the poster for a show or film, else who
    /// leads it, else the activity's cover; none (a clock) until it loads.
    private var navArt: BusinessNavPage.Art? {
        guard case .loaded(let payload) = model?.status else { return nil }
        if case .poster(let url, _, _) = payload.summary.linkCard?.resolved(against: session.origin).art {
            return .poster(url)
        }
        if let lead = payload.summary.instructorDetails.first {
            return .person(name: lead.name, url: lead.avatarURL)
        }
        if let cover = payload.summary.coverImageURL {
            return .cover(URL(string: cover.relativeString, relativeTo: session.origin)?.absoluteURL ?? cover)
        }
        return nil
    }

    /// The bar names the page: with a business nav, the pill (whose second
    /// line is the session once its heading has gone); without, the
    /// session's title, once the heading has.
    private var barTitle: String {
        businessNav != nil || !(pageDrawsHeading && headingVisible) ? navigationTitle : ""
    }

    public var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                // Before `.task` has made the model: the row, not a skeleton.
                page(shown(preview: openingPreview), model: nil)
            }
        }
        .modifier(NavTitleIf(show: showsNavigationTitle, title: barTitle))
        // The business's pill at the bar's leading edge, as on every page
        // of the business; the session's title rises into it as the
        // heading under the photo goes under the bar. One bar action: Share.
        .modifier(SessionBusinessPill(
            enabled: showsNavigationTitle && businessNav != nil,
            title: navigationTitle,
            when: barWhen,
            art: navArt,
            headingGone: !(pageDrawsHeading && headingVisible)
        ))
        // Opened from a row whose list zooms: the row grows into the page.
        .sessionZoomDestination(showsNavigationTitle ? preview?.zoom : nil)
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
        // Pulled away, Share fades with the bar's pill rather than staying
        // behind in the bar while the page goes.
        .onPageLeaving { barLeaving = $0 }
        .toolbar {
            if showsNavigationTitle, sharePayload != nil, !barLeaving {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { sharing = true } label: {
                        Label(LinkShareSheet.actionLabel, systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
        // In a card, once its heading has gone: the card's own floating
        // header — close, the business's pill with the session as its
        // second line, Share — the pushed page's bar, in a card.
        .overlay(alignment: .top) {
            if let card, !showsNavigationTitle, !(pageDrawsHeading && headingVisible) {
                CardFloatingHeader(
                    topInset: card.topSafeArea * card.expansion,
                    businessName: chrome.chrome?.name,
                    iconURL: chrome.chrome?.iconURL,
                    title: navigationTitle,
                    when: barWhen,
                    onShare: sharePayload == nil ? nil : { sharing = true },
                    onClose: card.dismiss
                )
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .sessionsAnimation(.smooth(duration: 0.3), value: card != nil && !(pageDrawsHeading && headingVisible))
        .overlay(alignment: .topTrailing) {
            // In a card, whose card has no bar: Share at the card's top
            // corner, the same glass circle in the same place as the
            // header's Share that takes over once the heading has gone.
            if !showsNavigationTitle, sharePayload != nil, card == nil || (pageDrawsHeading && headingVisible) {
                CardHeaderButton(LinkShareSheet.actionLabel, systemImage: "square.and.arrow.up") { sharing = true }
                    .padding(.trailing, SessionsSpacing.lg)
                    // Clear of the status bar once the card has grown over it.
                    .padding(.top, (card.map { $0.topSafeArea * $0.expansion } ?? 0) + SessionsSpacing.md)
            }
        }
        // The Share sheet mounts when it opens; its card's pictures are
        // fetched and decoded now, so it opens whole.
        .onChange(of: sharePayload?.preview.card, initial: true) { _, card in
            if let card { SessionsLinkCard.prefetch(card) }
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
                    preview: openingPreview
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
            // The business's own words in the checkout ("$19.80/class"), as
            // on the web and Android, wherever the page was opened from —
            // a host that never set them (the home's carousel, a link)
            // would otherwise leave the general "session".
            .environment(\.businessVocabulary, chrome.chrome?.vocabulary ?? inheritedVocabulary)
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
        var content = detailContent(payload.summary)
        // The row's smaller copy of the photo stays under the page's own
        // until that has loaded.
        content.coverPlaceholderURL = preview?.cover?.url
        return Shown(
            content: content,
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
        guard let model else { return true }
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

    /// How far past the photo a page scrolls at least: the heading's height
    /// and the fade's span, so it has gone under the bar.
    private static let headingRunway: CGFloat = 32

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
                coverStretches: showsNavigationTitle,
                // In a card, the heading hands over to the card's floating
                // header where that header's foot is.
                headingBarBottom: showsNavigationTitle ? nil : card.map { $0.topSafeArea * $0.expansion + CardFloatingHeader.height },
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
                // "More from <business>": the app is the business, so its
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
                onGuestChanged: { Task { await model?.load() } },
                // Its mark leads the heading and the business's More rows.
                business: chrome.chrome.map {
                    BookingRowCard.Business(name: $0.name, iconURL: $0.iconURL)
                }
            )
            .padding(.horizontal, SessionsSpacing.lg)
            .padding(.bottom, SessionsSpacing.lg)
            // A photo runs to the top edge; without one, carousel mode clears
            // the card's floating grabber and standalone clears the nav bar.
            .padding(.top, leadsWithCover ? 0 : showsNavigationTitle ? SessionsSpacing.md : SessionsSpacing.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
          }
          // Room for the heading to reach the bar on a short page, so the
          // bar (or a card's floating header) always takes the title over
          // and a card can always grow into a page: the screen (with what
          // runs under the bar), plus the photo and the heading's own height.
          .frame(
              minHeight: geometry.size.height + geometry.safeAreaInsets.top + (leadsWithCover ? geometry.size.width * 3 / 4 : 0) + Self.headingRunway,
              alignment: .top
          )
          }
          .ignoresSafeArea(.container, edges: leadsWithCover && showsNavigationTitle ? .top : [])
          // In a card: how far the page has scrolled, which grows the card
          // into a full page.
          .onScrollGeometryChange(for: CGFloat.self) { geometry in
              geometry.contentOffset.y + geometry.contentInsets.top
          } action: { _, offset in
              if !showsNavigationTitle { card?.reportScroll(offset) }
          }
        }
        // Over the photo, the bar is the photo's, with a soft wash behind
        // the clock; the brand's backdrop (and the scroll edge's blur) comes
        // in with the bar's title — the business home's bar.
        .modifier(SessionBar(enabled: showsNavigationTitle, overPhoto: leadsWithCover, headingShown: pageDrawsHeading && headingVisible))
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

    /// The page while the session loads: the page itself, drawn from what
    /// opened it (see `openingPreview`).
    private var skeleton: some View {
        page(shown(preview: openingPreview), model: nil)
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

/// The business's brand pill in a pushed page's bar (``businessNavTitle``),
/// as a session under its Schedule: the session's title becomes its second
/// line once the page's heading has gone under the bar.
private struct SessionBusinessPill: ViewModifier {
    let enabled: Bool
    let title: String
    /// The session's day and time, under its title once the heading has gone.
    let when: String?
    /// Its key image, in its menu row.
    let art: BusinessNavPage.Art?
    let headingGone: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.businessNavTitle(
                // The menu marks it under Schedule, by its own title.
                BusinessNavPage(id: "session", title: title, systemImage: "clock", parentID: BusinessNavPage.schedule.id, art: art),
                pageTitle: title.isEmpty ? nil : title,
                // Out of the bar while the page's own heading says it all:
                // it comes in, over the bar's backdrop, as the title leaves.
                shown: headingGone,
                barActions: 1,
                headingGone: headingGone,
                pageSubtitle: when
            )
        } else {
            content
        }
    }
}

/// A session page's header in a carousel card, once its heading has scrolled
/// away: what the pushed page's bar holds — the business's pill naming the
/// session, and Share — with the card's close button leading, since a card
/// scrolled down can no longer be pulled away. Over a wash of the page's
/// surface, as the business home's bar.
private struct CardFloatingHeader: View {
    /// The header's height under the status bar: a bar's.
    static let height: CGFloat = 60
    /// The pill's height (``BusinessBrandTitle``'s minimum), centred on the
    /// buttons' row so the buttons sit where the card's own Share sat.
    static let pillHeight: CGFloat = 44

    /// The status bar's height once the card has grown over it.
    let topInset: CGFloat
    let businessName: String?
    let iconURL: URL?
    let title: String
    let when: String?
    let onShare: (() -> Void)?
    let onClose: () -> Void

    @Environment(\.brandTheme) private var brand
    @State private var width: CGFloat = 0

    /// Room for the pill: the row less the two buttons, their gaps and margins.
    private var pillCap: CGFloat {
        max(120, width - 2 * (CardHeaderButton.size + SessionsSpacing.sm) - 2 * SessionsSpacing.lg)
    }

    var body: some View {
        HStack(spacing: SessionsSpacing.sm) {
            CardHeaderButton(SessionsCloseButton.label, systemImage: "xmark", action: onClose)
            if let businessName, !title.isEmpty {
                // The session in small, in the business's mark: its title,
                // and its day and time under it.
                BusinessBrandTitle(name: title, iconURL: iconURL, maxWidth: pillCap, subtitle: when)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel([businessName, title, when].compactMap { $0 }.joined(separator: ", "))
            } else {
                Text(title)
                    .font(SessionsTypography.rowTitleStrong)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            if let onShare {
                CardHeaderButton(LinkShareSheet.actionLabel, systemImage: "square.and.arrow.up", action: onShare)
            }
        }
        .padding(.horizontal, SessionsSpacing.lg)
        .padding(.top, topInset + SessionsSpacing.md - (Self.pillHeight - CardHeaderButton.size) / 2)
        // Under the status bar once the card has grown over it.
        .frame(height: topInset + Self.height, alignment: .top)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background {
            // The page's surface behind the clock and the buttons, easing
            // out just below them, so nothing scrolls legibly under the header.
            brand.surfaceSecondaryBackground
                .overlay(alignment: .bottom) {
                    LinearGradient(
                        colors: [brand.surfaceSecondaryBackground, brand.surfaceSecondaryBackground.opacity(0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 24)
                    .offset(y: 24)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// A round glass button at a card's top: Share at rest, then close and
/// Share in its floating header — one size and one place, so nothing jumps
/// or grows as the header takes over. Drawn at a compact 36 pt, touched at
/// a full 44 pt.
private struct CardHeaderButton: View {
    static let size: CGFloat = 36

    let label: String
    let systemImage: String
    let action: () -> Void

    @Environment(\.brandTheme) private var brand

    init(_ label: String, systemImage: String, action: @escaping () -> Void) {
        self.label = label
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(brand.surfacePrimaryText)
                .frame(width: Self.size, height: Self.size)
                .glassEffect(.regular.tint(brand.surfacePrimaryBackground.opacity(0.55)).interactive(), in: Circle())
                .contentShape(Circle().inset(by: -4))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The pushed page's bar. While the heading is on screen the bar is
/// nothing but its buttons — over the photo, a soft wash behind the clock
/// so it reads on any picture. Once the heading has gone and the bar takes
/// the title, the page's own surface comes in behind it, opaque to the
/// bar's foot and easing out just below, so the pill never sits on the
/// photo or on text scrolling under it.
private struct SessionBar: ViewModifier {
    @Environment(\.brandTheme) private var brand
    let enabled: Bool
    let overPhoto: Bool
    let headingShown: Bool

    func body(content: Content) -> some View {
        if enabled {
            content
                .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
                .scrollEdgeEffectHidden(true, for: .top)
                .overlay(alignment: .top) {
                    GeometryReader { proxy in
                        let barFoot = proxy.safeAreaInsets.top
                        ZStack(alignment: .top) {
                            if !headingShown {
                                VStack(spacing: 0) {
                                    brand.surfaceSecondaryBackground
                                        .frame(height: barFoot)
                                    LinearGradient(
                                        colors: [brand.surfaceSecondaryBackground, brand.surfaceSecondaryBackground.opacity(0)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                    .frame(height: SessionsSpacing.md)
                                }
                                .transition(.opacity)
                            } else if overPhoto {
                                LinearGradient(
                                    colors: [brand.surfaceSecondaryBackground.opacity(0.7), brand.surfaceSecondaryBackground.opacity(0)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                                .frame(height: barFoot * 0.55)
                                .transition(.opacity)
                            }
                        }
                        .ignoresSafeArea(edges: .top)
                    }
                    .sessionsAnimation(.smooth(duration: 0.25), value: headingShown)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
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
        return (url, LinkSharePreview(
            title: payload.summary.title,
            card: payload.summary.linkCard?.resolved(against: session.origin),
            photoURL: payload.summary.coverImageURL.flatMap {
                URL(string: $0.relativeString, relativeTo: session.origin)?.absoluteURL
            }))
    }
}

private struct BookingTarget: Identifiable {
    let id: ID
    let title: String
}
#endif

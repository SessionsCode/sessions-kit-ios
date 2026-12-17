import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins
import SessionsDesignSystem
import SessionsModels
import SessionsGraphQL
#if canImport(QuickLook)
import QuickLook
#endif
#if canImport(PassKit) && os(iOS)
import PassKit
#endif
#if canImport(UIKit)
import UIKit
#endif

// MARK: - QR

/// A check-in URL drawn as a QR on the brand's surface, with the business's
/// brand icon at its centre (its initials when it has none) — the web's
/// `CheckInQRCode`. The highest error correction leaves room for the
/// centrepiece.
struct CheckInQRCode: View {
    let url: URL
    let businessName: String?
    let iconURL: URL?
    let iconThumbHash: String?
    let size: CGFloat

    init(url: URL, booking: ManagedBooking?, size: CGFloat = 260) {
        self.url = url
        self.businessName = booking?.businessName
        self.iconURL = booking?.businessIconURL
        self.iconThumbHash = booking?.businessIconThumbHash
        self.size = size
    }

    /// A code for something other than a booking (a gift card's link), with
    /// the business it's at in the middle.
    init(url: URL, businessName: String?, iconURL: URL?, iconThumbHash: String? = nil, size: CGFloat = 260) {
        self.url = url
        self.businessName = businessName
        self.iconURL = iconURL
        self.iconThumbHash = iconThumbHash
        self.size = size
    }

    @Environment(\.brandTheme) private var brand

    var body: some View {
        Group {
            if let image = Self.image(for: url.absoluteString) {
                image
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .overlay {
                        Avatar(name: businessName, url: iconURL, thumbHash: iconThumbHash, size: size * 0.2, rounded: true, brandFill: true)
                            .padding(max(2, size * 0.015))
                            .background(RoundedRectangle(cornerRadius: size * 0.04).fill(Color.white))
                    }
            } else {
                SkeletonView()
            }
        }
        // The quiet zone in proportion to the code, as the web draws it (4px
        // round a 64px preview): a small code's margin was a third of it.
        .padding(max(4, size * 0.05))
        .frame(width: size, height: size)
        .background(RoundedRectangle(cornerRadius: max(8, size * 0.08)).fill(Color.white))
        .accessibilityElement()
        .accessibilityAddTraits(.isImage)
    }

    static func image(for string: String) -> Image? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "H"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return Image(decorative: cgImage, scale: 1)
    }
}

/// Turns the screen all the way up while a code is showing, so a door scanner
/// reads it first time, and puts it back after.
private struct FullBrightness: ViewModifier {
    #if os(iOS)
    @State private var previous: CGFloat?

    private var screen: UIScreen? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.screen
    }
    #endif

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .onAppear {
                guard let screen else { return }
                previous = screen.brightness
                screen.brightness = 1
            }
            .onDisappear {
                if let previous, let screen { screen.brightness = previous }
            }
        #else
        content
        #endif
    }
}

extension View {
    func fullBrightness() -> some View { modifier(FullBrightness()) }
}

// MARK: - Wallet

/// "Add to Apple Wallet" for passes the server signs: fetched once the sheet
/// opens, then handed to the system's own add-pass sheet — one pass, or a
/// party's in one tap. Each is fetched through the app's client, so a preview
/// build's `?debug=` routing reaches the build that minted the link (the link
/// itself is the credential, and is on the API's own origin). Nothing shows
/// until a pass has arrived, or where the device can't add passes; while one
/// is likely to arrive, its room is already kept.
struct AppleWalletButton: View {
    let urls: [URL]

    init(urls: [URL]) { self.urls = urls }
    init(url: URL?) { self.urls = url.map { [$0] } ?? [] }

    @Environment(VerticalsHost.self) private var host
    #if canImport(PassKit) && os(iOS)
    @State private var passes: [PKPass] = []
    #endif

    var body: some View {
        #if canImport(PassKit) && os(iOS)
        VStack {
            if !passes.isEmpty, PKAddPassesViewController.canAddPasses() {
                AddPassToWalletButton(passes) { _ in }
                    .addPassToWalletButtonStyle(.black)
                    .frame(height: 48)
                    .frame(maxWidth: 320)
                    .transition(.opacity)
            }
        }
        // The button's room is kept from the start whenever a pass is likely
        // to load (there is one to fetch and the device takes passes), so the
        // code and the actions under it don't jump when it lands.
        .frame(minHeight: !urls.isEmpty && PKAddPassesViewController.canAddPasses() ? 48 : nil)
        .sessionsAnimation(value: passes.count)
        .task(id: urls) {
            guard !urls.isEmpty else {
                passes = []
                return
            }
            let client = host.client
            var loaded: [PKPass] = []
            for url in urls {
                guard let (data, _) = try? await client.download(url),
                      let pass = try? PKPass(data: data)
                else { continue }
                loaded.append(pass)
            }
            if !Task.isCancelled { passes = loaded }
        }
        #else
        EmptyView()
        #endif
    }
}

// MARK: - PDF

/// The booking's tickets as a PDF on the phone. The link needs the viewer's
/// session, so the app fetches the file with its own client (a browser has
/// none), writes it to `Tickets/` under the temporary directory, and Quick
/// Look shows it — Share, Save to Files and Print from there.
enum TicketPdfFile {
    static var directory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Tickets", isDirectory: true)
    }

    /// `Tickets/<server's filename>`, or `Tickets/tickets.pdf` when it names
    /// none or names something that isn't a PDF.
    static func file(named filename: String?) -> URL {
        let name = filename.flatMap { $0.lowercased().hasSuffix(".pdf") ? $0 : nil } ?? "tickets.pdf"
        return directory.appendingPathComponent(name, isDirectory: false)
    }

    static func download(_ url: URL, client: GraphQLClient) async throws -> URL {
        let (data, filename) = try await client.download(url)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = file(named: filename)
        try data.write(to: file, options: .atomic)
        return file
    }
}

// MARK: - Check-in code

/// "Check-in code": the booking's one code, its spot, and the wallet. The
/// web's `CheckInQRSheet`. With the viewer's guests booked too, "Check-in
/// codes" pages sideways through every code the way the tickets sheet pages
/// its passes — the viewer's own first, then each guest's — each page naming
/// whose code it is over the code, its spot under it, and "2 of 3". Booked
/// only for guests, the first guest's booking leads in the viewer's place.
/// The wallet's button, the viewer's own code's alone, keeps its room on
/// every page so a swipe never moves the sheet. The sheet is as tall as what
/// it holds, so the code sits in the middle of it rather than over an empty
/// foot.
struct CheckInCodeSheet: View {
    let model: BookingManagementModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    /// The page showing: 0 is the viewer's own code, then each guest's.
    @State private var index = 0
    /// The tallest page yet, so the pages are exactly as tall as one.
    @State private var measuredPageHeight: CGFloat?
    /// Everything under the bar at its tallest yet, so the sheet stands as
    /// tall as its content; a usual height until one has been measured.
    @State private var contentHeight: CGFloat?

    /// The inline navigation bar above the content.
    private static let barHeight: CGFloat = 64
    /// Room under a page for the page dots.
    private static let pageDotsHeight: CGFloat = 36

    /// One page of the sheet: whose code, its link and its spot.
    private struct Page: Identifiable {
        let id: String
        let title: String?
        let url: URL?
        let spotLabel: String?
    }

    private var pages: [Page] {
        let own = Page(
            id: "own",
            // Named only once there's more than one code, or for the guest
            // whose own booking this is.
            title: model.guestName ?? (model.hasGuestCodes ? L10n.string("checkIn.you") : nil),
            url: model.checkInURL(),
            spotLabel: model.booking?.spotLabel
        )
        return [own] + model.guestCodes.map { code in
            Page(id: code.bookingId.rawValue, title: code.name, url: model.checkInURL(guest: code), spotLabel: code.spotLabel)
        }
    }

    var body: some View {
        let pages = pages
        ScrollView {
            VStack(spacing: SessionsSpacing.md) {
                TabView(selection: $index) {
                    ForEach(Array(pages.enumerated()), id: \.element.id) { offset, page in
                        self.page(page, position: offset + 1, of: pages.count)
                            .fixedSize(horizontal: false, vertical: true)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                                measuredPageHeight = max(measuredPageHeight ?? 0, height)
                            }
                            .frame(maxHeight: .infinity, alignment: .top)
                            .tag(offset)
                            .padding(.horizontal, SessionsSpacing.lg)
                    }
                }
                #if os(iOS)
                .tabViewStyle(.page(indexDisplayMode: pages.count > 1 ? .always : .never))
                .indexViewStyle(.page(backgroundDisplayMode: .always))
                #endif
                .frame(height: (measuredPageHeight ?? 400) + (pages.count > 1 ? Self.pageDotsHeight : 0))
                // The wallet pass is the viewer's own booking's: on a guest's
                // page its room stays, empty, so the sheet holds still.
                if model.guestName == nil {
                    AppleWalletButton(url: model.booking?.appleWalletURL)
                        .opacity(index == 0 ? 1 : 0)
                        .allowsHitTesting(index == 0)
                        .accessibilityHidden(index != 0)
                        .padding(.horizontal, SessionsSpacing.lg)
                }
            }
            .padding(.top, SessionsSpacing.sm)
            .padding(.bottom, SessionsSpacing.lg)
            .sessionsAnimation(value: index)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                contentHeight = max(contentHeight ?? 0, height)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .brandedSheetSurface(brand)
        .navigationTitle(L10n.string(model.hasGuestCodes ? "checkIn.headingPlural" : "checkIn.heading"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            SessionsCloseToolbarItem()
        }
        .fullBrightness()
        // As tall as the codes and the wallet — up to full height to scroll —
        // as the tickets sheet stands.
        .presentationDetents([.height((contentHeight ?? 600) + Self.barHeight), .large])
        .presentationDragIndicator(.visible)
    }

    /// A code as the tickets sheet draws a pass: whose it is over it, the
    /// code, and the spot under it the way a pass prints its seat.
    private func page(_ page: Page, position: Int, of total: Int) -> some View {
        VStack(spacing: SessionsSpacing.md) {
            if page.title != nil || total > 1 {
                HStack(alignment: .firstTextBaseline) {
                    if let title = page.title {
                        Text(title).font(SessionsTypography.sectionTitle)
                    }
                    Spacer()
                    if total > 1 {
                        Text(String(format: L10n.string("tickets.position %lld %lld"), position, total))
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                }
            }
            if let url = page.url {
                CheckInQRCode(url: url, booking: model.booking, size: 240)
                    .accessibilityLabel(L10n.string("checkIn.qrAriaLabel"))
            }
            if let label = page.spotLabel {
                HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
                    Text(L10n.string(model.spotIsSeat ? "tickets.seat" : "manage.spot"))
                        .textCase(.uppercase)
                        .font(SessionsTypography.caption.weight(.semibold))
                        .tracking(0.8)
                        .foregroundStyle(Color.sessionsSubduedText)
                    Text(label)
                        .font(SessionsTypography.heroTitle)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(SessionsSpacing.lg)
        .sessionsCardSurface(padding: 0)
    }
}

// MARK: - Tickets

/// The order's tickets, one pass and one code each, paged sideways — every
/// ticket scans on its own. The booker can hand a ticket on: share its link,
/// email it, or stop sharing it. The web's `TicketPassesSheet` and `TicketShare`.
struct TicketPassesSheet: View {
    let model: BookingManagementModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @Environment(VerticalsHost.self) private var host
    @State private var index = 0
    @State private var emailing: ManagedTicket?
    @State private var stopping: ConfirmationRequest?
    @State private var sharing: SharedLink?
    @State private var working = false
    /// The tallest pass yet, so the pages are exactly as tall as one; a
    /// pass's usual height until one has been measured.
    @State private var measuredPassHeight: CGFloat?
    /// Everything under the bar, so the sheet stands as tall as its content.
    @State private var contentHeight: CGFloat = 600
    @State private var pdfFile: URL?
    @State private var downloadingPdf = false

    /// Room under a pass for the page dots.
    private static let pageDotsHeight: CGFloat = 36
    /// The inline navigation bar above the content.
    private static let barHeight: CGFloat = 64

    private struct SharedLink: Identifiable {
        let id = UUID()
        let url: URL
        let text: String
    }

    var body: some View {
        // In the order the stubs list them: row by row, seat by seat.
        let tickets = TicketStubList.inSeatOrder(model.booking?.tickets ?? [])
        ScrollView {
            VStack(spacing: SessionsSpacing.md) {
                TabView(selection: $index) {
                    ForEach(Array(tickets.enumerated()), id: \.element.id) { offset, ticket in
                        pass(ticket, position: offset + 1, of: tickets.count)
                            .fixedSize(horizontal: false, vertical: true)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                                measuredPassHeight = max(measuredPassHeight ?? 0, height)
                            }
                            .frame(maxHeight: .infinity, alignment: .top)
                            .tag(offset)
                            .padding(.horizontal, SessionsSpacing.lg)
                    }
                }
                #if os(iOS)
                .tabViewStyle(.page(indexDisplayMode: tickets.count > 1 ? .always : .never))
                .indexViewStyle(.page(backgroundDisplayMode: .always))
                #endif
                .frame(height: (measuredPassHeight ?? 440) + (tickets.count > 1 ? Self.pageDotsHeight : 0))
                keep(tickets)
            }
            .padding(.top, SessionsSpacing.sm)
            .padding(.bottom, SessionsSpacing.lg)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        // Opened from a ticket's stub: on that ticket.
        .onAppear {
            if let id = model.openingTicketId, let offset = tickets.firstIndex(where: { $0.id == id }) {
                index = offset
            }
            model.openingTicketId = nil
        }
        .brandedSheetSurface(brand)
        .navigationTitle(L10n.string("tickets.carousel"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            SessionsCloseToolbarItem()
        }
        .fullBrightness()
        // As tall as the passes and their actions — a single ticket doesn't
        // float in a full-height sheet — and up to full height to scroll.
        .presentationDetents([.height(contentHeight + Self.barHeight), .large])
        .presentationDragIndicator(.visible)
        .quickLookPreview($pdfFile)
        .sheet(item: $emailing) { ticket in
            NavigationStack {
                SendTicketForm(model: model, ticket: ticket)
            }
            .environment(host)
            .brandedSheet(brand)
            .presentationDetents([.medium])
        }
        .sheet(item: $sharing) { link in
            ShareLinkSheet(url: link.url, text: link.text)
        }
        .sessionsConfirmation($stopping)
    }

    /// The whole order kept off the screen, in the web's order: the wallet's
    /// own badge, then Download PDF.
    @ViewBuilder
    private func keep(_ tickets: [ManagedTicket]) -> some View {
        let showing = tickets.indices.contains(index) ? tickets[index] : nil
        VStack(spacing: SessionsSpacing.sm) {
            AppleWalletButton(urls: model.booking?.appleWalletPassURLs(showing: showing) ?? [])
            if let url = model.booking?.ticketsPdfURL {
                Button {
                    Task { await downloadPdf(url, count: tickets.count) }
                } label: {
                    Label(L10n.string("tickets.pdf.download"), systemImage: "arrow.down.doc")
                }
                .buttonStyle(.sessions(.secondary, isLoading: downloadingPdf))
                .disabled(downloadingPdf)
                .frame(maxWidth: 320)
            }
        }
        .padding(.horizontal, SessionsSpacing.lg)
    }

    private func downloadPdf(_ url: URL, count: Int) async {
        downloadingPdf = true
        defer { downloadingPdf = false }
        do {
            pdfFile = try await TicketPdfFile.download(url, client: host.client)
        } catch {
            if error.isCancellation { return }
            BookingToast.failed(L10n.string(count == 1 ? "tickets.pdf.failedOne" : "tickets.pdf.failedOther"))
        }
    }

    private func pass(_ ticket: ManagedTicket, position: Int, of total: Int) -> some View {
        VStack(spacing: SessionsSpacing.md) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ticket.title).font(SessionsTypography.sectionTitle)
                    if let type = ticket.typeName {
                        Text(type).font(SessionsTypography.rowSubtitle).foregroundStyle(Color.sessionsSubduedText)
                    }
                }
                Spacer()
                if ticket.shareURL != nil {
                    StatusBadge(L10n.string("tickets.share.shared"), tone: .accent)
                }
                if !(model.booking?.isSharedWithViewer ?? true) {
                    shareMenu(ticket)
                }
            }
            if let url = model.checkInURL(ticket: ticket) {
                CheckInQRCode(url: url, booking: model.booking, size: 240)
                    .opacity(ticket.checkedIn ? 0.4 : 1)
                    .accessibilityLabel(String(format: L10n.string("tickets.qrAriaLabel %lld %lld"), position, total))
            }
            HStack {
                Text(ticket.checkedIn ? L10n.string("tickets.checkedIn") : L10n.string("tickets.scanHint"))
                    .font(SessionsTypography.rowSubtitle.weight(.medium))
                    .foregroundStyle(ticket.checkedIn ? brand.positiveColor : Color.sessionsSubduedText)
                Spacer()
                if total > 1 {
                    Text(String(format: L10n.string("tickets.position %lld %lld"), position, total))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
        }
        .padding(SessionsSpacing.lg)
        .sessionsCardSurface(padding: 0)
        .disabled(working)
    }

    private func shareMenu(_ ticket: ManagedTicket) -> some View {
        Menu {
            Button {
                Task { await share(ticket) }
            } label: {
                Label(L10n.string("tickets.share.shareLink"), systemImage: "square.and.arrow.up")
            }
            Button {
                emailing = ticket
            } label: {
                Label(L10n.string("tickets.share.email"), systemImage: "envelope")
            }
            // The way out, last, after the ways to send it.
            if ticket.shareURL != nil {
                Divider()
                Button(role: .destructive) {
                    stopping = stopSharingRequest(ticket)
                } label: {
                    Label(L10n.string("tickets.share.stop"), systemImage: "link.badge.minus")
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.title3)
                .foregroundStyle(Color.sessionsSubduedText)
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel(L10n.string("tickets.share.menu"))
    }

    private func share(_ ticket: ManagedTicket) async {
        working = true
        defer { working = false }
        do {
            let result = try await host.client.run(ShareTicketMutation(variables: .init(ticket: ticket.id))).shareTicket
            guard let link = result.share, let url = URL(string: link.url) else {
                BookingToast.failed(L10n.string("tickets.share.loadError"), detail: result.errors.combinedMessage)
                return
            }
            sharing = SharedLink(url: url, text: String(format: L10n.string("tickets.share.shareText %@"), model.booking?.sessionName ?? ""))
            await model.load()
        } catch {
            BookingToast.failed(L10n.string("tickets.share.loadError"))
        }
    }

    /// Stop sharing, behind the shared confirmation: it reports the outcome.
    private func stopSharingRequest(_ ticket: ManagedTicket) -> ConfirmationRequest {
        ConfirmationRequest(
            title: String(format: L10n.string("tickets.share.stopHeading %@"), ticket.title),
            message: L10n.string("tickets.share.stopBody"),
            confirmLabel: L10n.string("tickets.share.stopConfirm"),
            illustration: .lock,
            successMessage: String(format: L10n.string("tickets.share.stoppedToast %@"), ticket.title),
            failureMessage: String(format: L10n.string("tickets.share.stopFailed %@"), ticket.title)
        ) { [model, host] in
            let result = try await host.client.run(StopSharingTicketMutation(variables: .init(ticket: ticket.id))).stopSharingTicket
            if let message = result.errors.combinedMessage { throw UserFacingError(message) }
            await model.changed(nil)
        }
    }
}

/// "Email ticket": the address to send one ticket to.
private struct SendTicketForm: View {
    let model: BookingManagementModel
    let ticket: ManagedTicket

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @Environment(VerticalsHost.self) private var host
    @State private var email = ""
    @State private var sending = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            TextField(L10n.string("tickets.share.emailLabel"), text: $email)
                .textContentType(.emailAddress)
                #if os(iOS)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
                .padding(SessionsSpacing.md)
                .sessionsCardSurface(padding: 0)
            Text(L10n.string("tickets.share.emailNote"))
                .font(SessionsTypography.caption)
                .foregroundStyle(Color.sessionsSubduedText)
            if let error {
                SessionsInlineError(error)
            }
            Spacer()
            Button {
                Task { await send() }
            } label: {
                Text(L10n.string("tickets.share.sendButton"))
            }
            .buttonStyle(.sessions(.primary, isLoading: sending))
            .disabled(email.nilIfBlank == nil || sending)
        }
        .padding(SessionsSpacing.lg)
        .brandedSheetSurface(brand)
        // Headed by the menu item that opened it; which ticket, beneath.
        .navigationTitle(L10n.string("tickets.share.email"))
        #if os(iOS)
        .navigationSubtitle(ticket.title)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            SessionsCloseToolbarItem()
        }
    }

    private func send() async {
        guard let address = email.nilIfBlank else { return }
        sending = true
        error = nil
        defer { sending = false }
        do {
            let result = try await host.client.run(SendTicketMutation(variables: .init(ticket: ticket.id, email: address))).sendTicket
            if let message = result.errors.combinedMessage {
                error = message
                return
            }
            await model.changed(String(format: L10n.string("tickets.share.sentToast %@"), ticket.title))
            dismiss()
        } catch {
            self.error = error.userFacingMessage
        }
    }
}

/// The system share sheet for a ticket's link.
private struct ShareLinkSheet: View {
    let url: URL
    let text: String

    var body: some View {
        #if os(iOS)
        ActivityView(items: [text, url])
            .presentationDetents([.medium, .large])
        #else
        ShareLink(item: url, message: Text(text))
        #endif
    }
}

#if os(iOS)
private struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#endif

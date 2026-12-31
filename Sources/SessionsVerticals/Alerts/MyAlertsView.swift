import SwiftUI
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

/// One of the viewer's alerts as the list shows it: the alert, and its status
/// as the viewer last set it (a pause lands before the server answers).
struct MyAlert: Identifiable, Sendable, Hashable {
    let alert: AvailabilityAlertData
    let status: String

    var id: ID { alert.id }
    var isPaused: Bool { status == "paused" }
    var isSent: Bool { status == "sent" }

    /// The alert's activity — or, for one that follows a staff member across
    /// activities, "Sessions with Ana Ruiz" ("Classes with…" in a business's
    /// own app, from its vocabulary).
    func title(_ vocabulary: BusinessVocabulary?) -> String {
        if let activity = alert.activity { return activity.name }
        if let staff = alert.staffMember {
            guard let vocabulary else {
                return L10n.format("alerts.list.staffWideTitle %@", table: .bookings, staff.name.full)
            }
            return L10n.format("alerts.list.staffWideTitleTerm %@ %@", table: .bookings, vocabulary.sessionsName, staff.name.full)
        }
        return L10n.string("alerts.list.removedActivity", table: .bookings)
    }

    /// "Paused" / "Sent"; nothing while it is active.
    var statusLabel: String? {
        switch status {
        case "paused": L10n.string("alerts.list.statusPaused", table: .bookings)
        case "sent": L10n.string("alerts.list.statusSent", table: .bookings)
        default: nil
        }
    }

    /// What it waits for: "New sessions on Tuesday · Evenings · with Ana
    /// Ruiz" — the web's `describeAlert`.
    var waitsFor: String {
        guard alert.kind == AlertKind.sessionsOpen.rawValue else {
            return L10n.string("alerts.describe.signUps", table: .bookings)
        }
        let order = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
        let days = order.filter(alert.daysOfWeek.contains)
        var parts = [
            days.isEmpty || days.count == order.count
                ? L10n.string("alerts.describe.sessions", table: .bookings)
                : L10n.format("alerts.describe.sessionsOn %@", table: .bookings, AvailabilityAlertModel.dayList(days)),
        ]
        if let time = Self.describe(alert.timeOfDay) { parts.append(time) }
        if let staff = alert.staffMember, alert.activity != nil {
            parts.append(L10n.format("alerts.describe.withStaff %@", table: .bookings, staff.name.full))
        }
        return parts.joined(separator: " · ")
    }

    /// How it reaches the viewer: "Email, App and Text".
    var channels: String {
        L10n.names(alert.channels.compactMap { channel -> String? in
            switch channel {
            case "email": L10n.string("alerts.list.channelEmail", table: .bookings)
            case "push": L10n.string("alerts.list.channelPush", table: .bookings)
            case "sms": L10n.string("alerts.list.channelText", table: .bookings)
            default: nil
            }
        })
    }

    /// "Evenings" for a preset window, as the sheet named it; otherwise
    /// "5:00 PM – 9:00 PM", "After 5:00 PM", "Before 12:00 PM". Nil for any time.
    static func describe(_ window: AvailabilityAlertData.Window?) -> String? {
        switch AlertTimePreset.of(window) {
        case .any: return nil
        case .morning: return L10n.string("alerts.timeMorning")
        case .afternoon: return L10n.string("alerts.timeAfternoon")
        case .evening: return L10n.string("alerts.timeEvening")
        case .custom:
            let format = { (minutes: Int) in
                SessionsDateFormat.time(AvailabilityAlertModel.date(minutes: minutes))
            }
            switch (window?.from, window?.until) {
            case let (from?, until?):
                return L10n.format("alerts.describe.timeBetween %@ %@", table: .bookings, format(from), format(until))
            case let (from?, nil):
                return L10n.format("alerts.describe.timeAfter %@", table: .bookings, format(from))
            case let (nil, until?):
                return L10n.format("alerts.describe.timeBefore %@", table: .bookings, format(until))
            default:
                return nil
            }
        }
    }
}

/// The account's "Alerts": every availability alert the viewer set, to see
/// what each waits for, pause or resume it, change how it reaches them, or
/// delete it. A sign-ups alert that already went out stays listed as Sent
/// until it is deleted. The web's `AccountAlertsModel`.
@MainActor
@Observable
final class MyAlertsModel {
    private(set) var status: LoadStatus<[AvailabilityAlertData]> = .idle
    /// The alert being updated, in the alert sheet.
    var editor: AlertEditor?

    struct AlertEditor: Identifiable {
        let id = UUID()
        let model: AvailabilityAlertModel
    }

    private var removed: Set<ID> = []
    private var pausedOverrides: [ID: Bool] = [:]
    private let host: VerticalsHost
    private let businessHandle: String?

    init(host: VerticalsHost, businessHandle: String?) {
        self.host = host
        self.businessHandle = businessHandle
        // Opens on the alerts as they were last time; `load` refreshes them.
        if let cached = host.client.cached(MyAvailabilityAlertsQuery()) {
            status = .loaded(Self.alerts(from: cached, businessHandle: businessHandle))
        }
    }

    private static func alerts(from data: MyAvailabilityAlertsQuery.Data, businessHandle: String?) -> [AvailabilityAlertData] {
        let all = data.me?.availabilityAlerts ?? []
        // The field takes no business: a white-label app keeps its own.
        return businessHandle.map { handle in
            all.filter { $0.business.handle?.caseInsensitiveCompare(handle) == .orderedSame }
        } ?? all
    }

    var alerts: [MyAlert] {
        guard case .loaded(let alerts) = status else { return [] }
        return alerts.filter { !removed.contains($0.id) }.map { alert in
            let paused = pausedOverrides[alert.id]
            return MyAlert(alert: alert, status: paused.map { $0 ? "paused" : "active" } ?? alert.status)
        }
    }

    func load() async {
        if case .loaded = status {} else { status = .loading }
        do {
            let data = try await host.client.run(MyAvailabilityAlertsQuery())
            let mine = Self.alerts(from: data, businessHandle: businessHandle)
            removed = []
            pausedOverrides = [:]
            status = .loaded(mine)
        } catch {
            if error.isCancellation {
                if case .loading = status { status = .idle }
                return
            }
            if case .loaded = status { return }
            status = .failed(error.userFacingMessage)
        }
    }

    func openUpdate(_ item: MyAlert) {
        guard item.alert.activity != nil || item.alert.staffMember != nil else { return }
        let model = AvailabilityAlertModel(host: host, editing: item.alert)
        model.onChange = { [weak self] in
            Task { await self?.load() }
        }
        editor = AlertEditor(model: model)
        Task { await model.load() }
    }

    /// Pause or resume, shown at once and put back if the server refuses it.
    func setPaused(_ item: MyAlert, _ paused: Bool) async {
        pausedOverrides[item.id] = paused
        do {
            let result = try await host.client.run(UpdateAvailabilityAlertMutation(variables: .init(id: item.id, paused: paused)))
                .updateAvailabilityAlert
            if let message = result.errors.combinedMessage { throw UserFacingError(message) }
            BookingToast.done(L10n.string(forKey: paused ? "alerts.list.pausedToast" : "alerts.list.resumedToast", table: .bookings))
        } catch {
            pausedOverrides[item.id] = nil
            if !error.isCancellation { BookingToast.failed(error.userFacingMessage) }
        }
    }

    /// Delete, behind the shared confirmation; the row collapses once it's gone.
    func deleteConfirmation(_ item: MyAlert, title: String) -> ConfirmationRequest {
        ConfirmationRequest(
            title: L10n.string("alerts.deleteHeading"),
            // Which alert, as the web's sheet names it under its heading.
            message: "\(title)\n\n\(L10n.string("alerts.deleteBody"))",
            confirmLabel: L10n.string("alerts.delete"),
            illustration: .delete,
            successMessage: L10n.string("alerts.deletedToast"),
            failureMessage: L10n.string("alerts.deleteFailed")
        ) { [weak self, host] in
            let result = try await host.client.run(DeleteAvailabilityAlertMutation(variables: .init(id: item.id)))
                .deleteAvailabilityAlert
            if let message = result.errors.combinedMessage { throw UserFacingError(message) }
            self?.removed.insert(item.id)
        }
    }
}

/// The Notifications page: whether this device gets push notifications, then
/// the buyer's availability alerts — the web's `AccountAlertsPage`. Push it
/// from the account area's one Notifications row; it loads itself.
public struct MyAlertsView: View {
    /// Limit to this business's alerts (white label); nil for every business (Go).
    private let businessHandle: String?

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @State private var model: MyAlertsModel?
    /// What `model` was made for; a change makes a new one.
    @State private var modelKey: Bool?

    public init(businessHandle: String? = nil) {
        self.businessHandle = businessHandle
    }

    /// "Notifications" — the account-area row that opens this page, and its title.
    public static var rowTitle: String { L10n.string("notifications.heading", table: .account) }

    public var body: some View {
        Group {
            if let model {
                MyAlertsContent(model: model, showsBusiness: businessHandle == nil)
            } else {
                MyAlertsSkeleton()
            }
        }
        .background(brand.surfaceSecondaryBackground)
        .navigationTitle(Self.rowTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        // Made on appear, not in the task, so a kept answer draws on the
        // first frame rather than after a skeleton.
        .onAppear { makeModel() }
        .task(id: host.isSignedIn) {
            await makeModel().load()
        }
    }

    @discardableResult
    private func makeModel() -> MyAlertsModel {
        if let model, modelKey == host.isSignedIn { return model }
        let model = MyAlertsModel(host: host, businessHandle: businessHandle)
        self.model = model
        modelKey = host.isSignedIn
        return model
    }
}

private struct MyAlertsContent: View {
    @Bindable var model: MyAlertsModel
    /// Go lists every business's alerts, so each row names its business.
    let showsBusiness: Bool

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary
    @State private var confirmation: ConfirmationRequest?
    @State private var league: VerticalsRoute?

    /// One business's app words its sessions as the business does; Go lists
    /// every business, so it keeps the generic word.
    private var rowVocabulary: BusinessVocabulary? { showsBusiness ? nil : vocabulary }

    var body: some View {
        content
            .sheet(item: $model.editor) { editor in
                NavigationStack {
                    AvailabilityAlertSheet(model: editor.model)
                }
                .environment(host)
                .brandedSheet(brand)
            }
            .navigationDestination(item: $league) { route in
                if case .league(let id, let name) = route {
                    LeagueView(leagueId: id, name: name)
                }
            }
            .sessionsConfirmation($confirmation)
    }

    @ViewBuilder
    private var content: some View {
        switch model.status {
        case .idle, .loading:
            // Push doesn't wait on the alerts: it shows (and works) while they
            // load and when they fail.
            VStack(spacing: 0) {
                PushNotificationsSection().padding([.horizontal, .top])
                #if os(iOS)
                LiveActivitiesSection().padding([.horizontal, .top])
                #endif
                MyAlertsSkeleton()
            }
        case .failed:
            VStack(spacing: 0) {
                PushNotificationsSection().padding([.horizontal, .top])
                #if os(iOS)
                LiveActivitiesSection().padding([.horizontal, .top])
                #endif
                SessionsErrorState { Task { await model.load() } }
            }
        case .loaded:
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                    PushNotificationsSection()
                    #if os(iOS)
                    LiveActivitiesSection()
                    #endif
                    AccountSection(
                        L10n.string("alerts.list.heading", table: .bookings),
                        description: L10n.string("alerts.list.descriptionNative", table: .bookings)
                    ) {
                        alerts
                    }
                }
                .padding()
                .sessionsAnimation(SessionsMotion.leave, value: model.alerts.map(\.id))
                .sessionsAnimation(value: model.alerts.map(\.status))
            }
            .refreshable { await model.load() }
        }
    }

    @ViewBuilder
    private var alerts: some View {
        if model.alerts.isEmpty {
            SessionsEmptyState(
                L10n.string("alerts.list.emptyHeading", table: .bookings),
                message: L10n.string("alerts.list.emptyBody", table: .bookings),
                systemImage: "bell",
                compact: true
            ) { EmptyView() }
            .transition(.opacity)
        } else {
            LazyVStack(spacing: SessionsSpacing.md) {
                ForEach(model.alerts) { item in
                    let title = item.title(rowVocabulary)
                    MyAlertRow(
                        item: item,
                        title: title,
                        showsBusiness: showsBusiness,
                        onView: leagueRoute(item).map { route in { league = route } },
                        onUpdate: { model.openUpdate(item) },
                        onPause: { Task { await model.setPaused(item, !item.isPaused) } },
                        onDelete: { confirmation = model.deleteConfirmation(item, title: title) }
                    )
                    .transition(.sessionsCollapse)
                }
            }
        }
    }

    /// A league is the one activity the apps have a page for.
    private func leagueRoute(_ item: MyAlert) -> VerticalsRoute? {
        guard let activity = item.alert.activity, activity.structure == "league" else { return nil }
        return .league(id: activity.id, name: activity.name)
    }
}

private struct MyAlertRow: View {
    let item: MyAlert
    let title: String
    let showsBusiness: Bool
    let onView: (() -> Void)?
    let onUpdate: () -> Void
    let onPause: () -> Void
    let onDelete: () -> Void

    @Environment(\.brandTheme) private var brand

    var body: some View {
        HStack(alignment: .top, spacing: SessionsSpacing.md) {
            // A league's row opens the league, as the web's row links its activity.
            Button { onView?() } label: { summary }
                .buttonStyle(.plain)
                .disabled(onView == nil)
            Menu { menuItems } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.sessionsSubduedText)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text(L10n.string("alerts.list.menuLabel", table: .bookings)))
        }
        .sessionsCardSurface(padding: SessionsSpacing.md)
        // The lifted card in the card's own corners.
        #if !os(macOS)
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous))
        #endif
        .contextMenu { menuItems }
    }

    private var summary: some View {
        HStack(alignment: .top, spacing: SessionsSpacing.md) {
            media
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                HStack(spacing: SessionsSpacing.sm) {
                    Text(title)
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(brand.surfacePrimaryText)
                    if let status = item.statusLabel {
                        StatusBadge(status, tone: .neutral)
                    }
                }
                ForEach(lines, id: \.self) { line in
                    Text(line)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var lines: [String] {
        (showsBusiness ? [item.alert.business.name] : []) + [item.waitsFor, item.channels]
    }

    /// Who it follows, when it follows someone; otherwise the bell — struck
    /// through while paused.
    @ViewBuilder
    private var media: some View {
        if let staff = item.alert.staffMember {
            Avatar(
                name: staff.name.full,
                url: staff.profileImage?.url.flatMap(URL.init(string:)),
                thumbHash: staff.profileImage?.thumbhash,
                size: 44
            )
        } else {
            Image(systemName: item.isPaused ? "bell.slash.fill" : "bell.fill")
                .font(.body)
                .foregroundStyle(brand.accentTextColor)
                .frame(width: 44, height: 44)
                .background(
                    brand.accentColor.opacity(0.14),
                    in: RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous)
                )
                .accessibilityHidden(true)
        }
    }

    /// The web's order: View activity, Update, Pause or Resume, then Delete.
    @ViewBuilder
    private var menuItems: some View {
        if let onView {
            Button(action: onView) {
                Label(L10n.string("alerts.list.viewActivity", table: .bookings), systemImage: "arrow.up.right")
            }
        }
        if !item.isSent, item.alert.activity != nil || item.alert.staffMember != nil {
            Button(action: onUpdate) {
                Label(L10n.string("alerts.list.update", table: .bookings), systemImage: "pencil")
            }
        }
        if !item.isSent {
            Button(action: onPause) {
                Label(
                    L10n.string(forKey: item.isPaused ? "alerts.list.resume" : "alerts.list.pause", table: .bookings),
                    systemImage: item.isPaused ? "bell" : "bell.slash"
                )
            }
        }
        Divider()
        Button(role: .destructive, action: onDelete) {
            Label(L10n.string("alerts.list.delete", table: .bookings), systemImage: "trash")
        }
    }
}

/// Mirrors `MyAlertRow`'s box: the intro line, then the tile, a title and
/// the row's lines in their own fonts.
private struct MyAlertsSkeleton: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                SkeletonText(characters: 44, font: SessionsTypography.rowSubtitle)
                ForEach(0..<3, id: \.self) { _ in
                    HStack(alignment: .top, spacing: SessionsSpacing.md) {
                        SkeletonView(cornerRadius: \.nested.sm)
                            .frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                            SkeletonText(characters: 18, font: SessionsTypography.rowTitleStrong)
                            SkeletonText(characters: 28, font: SessionsTypography.caption)
                            SkeletonText(characters: 12, font: SessionsTypography.caption)
                        }
                        Spacer(minLength: 0)
                    }
                    .sessionsCardSurface(padding: SessionsSpacing.md)
                }
            }
            .padding()
        }
        .scrollDisabled(true)
        .accessibilityHidden(true)
    }
}

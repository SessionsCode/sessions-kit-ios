import SwiftUI
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

/// The day names `DayOfWeek` takes, Monday first.
private let alertDays = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]

/// Morning ends and the evening starts where the schedule filter splits them.
private let afternoonStart = 12 * 60
private let eveningStart = 18 * 60

enum AlertTimePreset: String, CaseIterable, Sendable {
    case any, morning, afternoon, evening, custom

    var window: TimeOfDayRangeInput? {
        switch self {
        case .any, .custom: nil
        case .morning: TimeOfDayRangeInput(from: nil, until: afternoonStart)
        case .afternoon: TimeOfDayRangeInput(from: afternoonStart, until: eveningStart)
        case .evening: TimeOfDayRangeInput(from: eveningStart, until: nil)
        }
    }

    static func of(_ window: AvailabilityAlertData.Window?) -> AlertTimePreset {
        guard let window, window.from != nil || window.until != nil else { return .any }
        return allCases.first { $0.window == TimeOfDayRangeInput(from: window.from, until: window.until) } ?? .custom
    }
}

/// What an alert waits for: new sessions to book, or a league's sign-ups.
enum AlertKind: String, Sendable {
    case sessionsOpen
    case signUpsOpen
}

/// One availability alert, for the surface that offers it: "Notify me about
/// new sessions" on a session that can't be booked (the alert's who, when and
/// how), "Notify me when sign-ups open" on a league whose sign-ups aren't open
/// (only how), or one of the viewer's alerts opened from the account's list —
/// set up, changed or deleted from one sheet. The web's
/// `AvailabilityAlertModel` and `AvailabilityAlertSheet`.
@MainActor
@Observable
final class AvailabilityAlertModel {
    struct StaffOption: Identifiable, Hashable {
        let id: ID
        let name: String
        let imageURL: URL?
        let thumbHash: String?
    }

    let kind: AlertKind
    private(set) var eligible = false
    private(set) var activityId: ID?
    /// "Sign-ups open Mon, Mar 3", for the sign-ups trigger to carry.
    private(set) var opensLabel: String?
    private(set) var activityName = ""
    private(set) var businessName = ""
    private(set) var staffOptions: [StaffOption] = []
    private(set) var existing: AvailabilityAlertData?
    private(set) var availableChannels: [String] = []
    private(set) var email: String?
    private(set) var loadingViewer = false
    /// The viewer's alert and channels couldn't be loaded; the sheet offers Retry.
    private(set) var viewerFailed = false
    private(set) var saving = false
    /// Set once the alert being edited has been deleted, so its sheet closes.
    var deleted = false
    var error: String?
    var phoneError: String?

    // The draft.
    var staffId: ID?
    var anywhere = false
    var days: Set<String> = Set(alertDays)
    var timePreset: AlertTimePreset = .any
    var customFrom = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: .now) ?? .now
    var customUntil = Calendar.current.date(bySettingHour: 17, minute: 0, second: 0, of: .now) ?? .now
    var channels: Set<String> = ["email"]
    var smsPhone = ""

    /// After a save or a delete lands, so a list can refresh.
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    private let host: VerticalsHost
    private let sessionId: ID?
    private var businessId: ID?
    /// The alert picked from the account's list, which this sheet edits.
    private let editingId: ID?
    private var seedStaff: ID?
    /// One viewer load at a time: a sign-in can start two at once.
    @ObservationIgnored private var viewerTask: Task<Void, Never>?
    /// Once loaded, a later reload leaves the draft as the viewer has it.
    @ObservationIgnored private var viewerLoaded = false

    /// A session's "Notify me about new sessions"; `load()` says whether the
    /// session offers it.
    init(host: VerticalsHost, sessionId: ID) {
        self.host = host
        self.sessionId = sessionId
        kind = .sessionsOpen
        editingId = nil
    }

    /// A league's "Notify me when sign-ups open", which its page offers while
    /// sign-ups are closed.
    init(host: VerticalsHost, signUpsFor activityId: ID, activityName: String, businessName: String, opensLabel: String?) {
        self.host = host
        sessionId = nil
        editingId = nil
        kind = .signUpsOpen
        eligible = true
        self.activityId = activityId
        self.activityName = activityName
        self.businessName = businessName
        self.opensLabel = opensLabel
        reset(to: nil)
    }

    /// One of the viewer's alerts, from the account's list.
    init(host: VerticalsHost, editing alert: AvailabilityAlertData) {
        self.host = host
        sessionId = nil
        editingId = alert.id
        kind = AlertKind(rawValue: alert.kind) ?? .sessionsOpen
        eligible = true
        activityId = alert.activity?.id
        activityName = alert.activity?.name ?? ""
        businessId = alert.business.id
        businessName = alert.business.name
        reset(to: alert)
    }

    /// Headed by what opened it: `Update alert` from an alert's Update,
    /// otherwise the Notify me trigger's own words.
    var heading: String {
        if existing != nil { return L10n.string(forKey: "alerts.updateHeading", table: .bookings) }
        return L10n.string(forKey: kind == .signUpsOpen ? "alerts.signUpsHeading" : "alerts.sessionsHeading", table: kind == .signUpsOpen ? .bookings : .localizable)
    }

    /// Whether to offer an alert: a session the viewer holds no place on that
    /// can't be booked, on an activity booked session by session. A sign-ups
    /// alert and one from the list are offered already; they load the viewer.
    func load() async {
        guard let sessionId else {
            if host.isSignedIn { await loadViewer() } else { signedOut() }
            return
        }
        guard let session = try? await host.client.run(SessionAvailabilityAlertQuery(variables: .init(session: sessionId))).session,
              let activity = session.activity else { return }
        let past = (session.startAt?.date ?? .distantFuture).isAtOrBefore(.now)
        let unbookable = session.availability == "soldOut" || past || session.registration.status != "open"
        eligible = session.myBooking == nil && session.myWaitlistBooking == nil && unbookable
            && activity.registration.scope == "session"
        activityId = activity.id
        activityName = activity.name
        businessName = activity.business?.name ?? ""
        var options: [StaffOption] = []
        for staff in (session.staff + activity.staff).map(\.staffMember) where !options.contains(where: { $0.id == staff.id }) {
            options.append(StaffOption(
                id: staff.id,
                name: staff.name.full,
                imageURL: staff.profileImage?.url.flatMap(URL.init(string:)),
                thumbHash: staff.profileImage?.thumbhash
            ))
        }
        staffOptions = options
        seedStaff = session.staff.first?.staffMember.id
        if host.isSignedIn { await loadViewer() } else { signedOut() }
    }

    /// Signed out: nothing of the last account's alert stays on the trigger.
    private func signedOut() {
        viewerLoaded = false
        availableChannels = []
        email = nil
        reset(to: nil)
    }

    func loadViewer() async {
        if let viewerTask { return await viewerTask.value }
        let task = Task { await fetchViewer() }
        viewerTask = task
        await task.value
        viewerTask = nil
    }

    private func fetchViewer() async {
        guard activityId != nil || businessId != nil else { return }
        loadingViewer = true
        viewerFailed = false
        defer { loadingViewer = false }
        guard let data = try? await host.client.run(AvailabilityAlertSheetQuery(variables: .init(
            activity: activityId,
            // A staff-wide alert has no activity: reach the viewer as its business does.
            business: activityId == nil ? businessId : nil,
            // From the list, the "With" picker offers whoever leads the activity.
            withStaff: editingId != nil && kind == .sessionsOpen
        ))), let me = data.me else {
            viewerFailed = true
            return
        }
        email = me.user.email
        availableChannels = me.availabilityAlertChannels.filter { ["email", "push", "sms"].contains($0) }
        if availableChannels.isEmpty { availableChannels = ["email"] }
        if smsPhone.isEmpty { smsPhone = me.user.phone ?? "" }
        for staff in (data.activity?.staff ?? []).map(\.staffMember) where !staffOptions.contains(where: { $0.id == staff.id }) {
            staffOptions.append(StaffOption(
                id: staff.id,
                name: staff.name.full,
                imageURL: staff.profileImage?.url.flatMap(URL.init(string:)),
                thumbHash: staff.profileImage?.thumbhash
            ))
        }
        // A second load (a retry, a sign-in racing the sheet) keeps the
        // draft the viewer may already be changing.
        guard !viewerLoaded else { return }
        viewerLoaded = true
        if let editingId {
            reset(to: me.availabilityAlerts.first { $0.id == editingId } ?? existing)
        } else {
            reset(to: me.availabilityAlerts.first { $0.kind == kind.rawValue && $0.status != "sent" })
        }
    }

    /// Fill the draft from the alert being edited, or from the session in hand.
    private func reset(to alert: AvailabilityAlertData?) {
        existing = alert
        guard let alert else {
            staffId = seedStaff
            anywhere = false
            days = Set(alertDays)
            timePreset = .any
            channels = ["email"]
            return
        }
        staffId = alert.staffMember?.id
        if let staff = alert.staffMember, !staffOptions.contains(where: { $0.id == staff.id }) {
            staffOptions.append(StaffOption(id: staff.id, name: staff.name.full, imageURL: staff.profileImage?.url.flatMap(URL.init(string:)), thumbHash: staff.profileImage?.thumbhash))
        }
        anywhere = alert.activity == nil
        days = alert.daysOfWeek.isEmpty ? Set(alertDays) : Set(alert.daysOfWeek)
        timePreset = AlertTimePreset.of(alert.timeOfDay)
        if timePreset == .custom, let window = alert.timeOfDay {
            if let from = window.from { customFrom = Self.date(minutes: from) }
            if let until = window.until { customUntil = Self.date(minutes: until) }
        }
        channels = Set(alert.channels)
        if let phone = alert.smsPhone { smsPhone = phone }
    }

    var triggerLabel: String {
        guard let existing, existing.status != "paused" else {
            guard kind == .signUpsOpen else { return L10n.string("alerts.sessionsTrigger") }
            if let opensLabel {
                return L10n.format("alerts.signUpsTriggerWithDate %@", table: .bookings, opensLabel)
            }
            return L10n.string("alerts.signUpsTrigger", table: .bookings)
        }
        if kind == .signUpsOpen {
            return L10n.format("alerts.signUpsTriggerSet %@", table: .bookings, Self.channelList(existing.channels))
        }
        return String(format: L10n.string("alerts.sessionsTriggerSet %@"), Self.channelList(existing.channels))
    }

    var customTimeInvalid: Bool {
        timePreset == .custom && Self.minutes(customFrom) >= Self.minutes(customUntil)
    }

    var canSave: Bool {
        !saving && !days.isEmpty && !customTimeInvalid && !channels.intersection(availableChannels).isEmpty
    }

    private var window: TimeOfDayRangeInput? {
        timePreset == .custom
            ? TimeOfDayRangeInput(from: Self.minutes(customFrom), until: Self.minutes(customUntil))
            : timePreset.window
    }

    /// The SMS agreement the server records, named for the business.
    var smsDisclosure: String {
        String(format: L10n.string("alerts.smsDisclosure %@"), businessName)
    }

    func save() async -> Bool {
        guard canSave, existing != nil || activityId != nil else { return false }
        let sendChannels = ["email", "push", "sms"].filter { channels.contains($0) && availableChannels.contains($0) }
        // Every day picked reads as no day filter: it already matches any day.
        let dayFilter = days.count == alertDays.count ? [] : alertDays.filter(days.contains)
        let phone = sendChannels.contains("sms") ? smsPhone.trimmingCharacters(in: .whitespaces) : nil
        if phone == "" {
            phoneError = L10n.string("alerts.textNeedsNumber")
            return false
        }
        let staff = staffId.map { EntityRef(id: $0) }
        saving = true
        error = nil
        phoneError = nil
        defer { saving = false }
        do {
            let alert: AvailabilityAlertData?
            let errors: [OperationErrorData]
            // A sign-ups alert takes no who or when: the server refuses them.
            let sessions = kind == .sessionsOpen
            if let existing {
                let result = try await host.client.run(UpdateAvailabilityAlertMutation(variables: .init(
                    id: existing.id, channels: sendChannels, paused: false,
                    filters: sessions ? .init(staffMember: staff, daysOfWeek: dayFilter, timeOfDay: window) : nil,
                    smsPhone: phone
                ))).updateAvailabilityAlert
                (alert, errors) = (result.availabilityAlert, result.errors)
            } else if let activityId {
                let result = try await host.client.run(CreateAvailabilityAlertMutation(variables: .init(
                    activity: sessions && anywhere && staff != nil ? nil : EntityRef(id: activityId),
                    kind: kind.rawValue, staffMember: sessions ? staff : nil, daysOfWeek: sessions ? dayFilter : nil,
                    timeOfDay: sessions ? window : nil, channels: sendChannels, smsPhone: phone
                ))).createAvailabilityAlert
                (alert, errors) = (result.availabilityAlert, result.errors)
            } else {
                return false
            }
            if let problem = errors.first(where: { $0.field?.last == "smsPhone" }) {
                phoneError = problem.message
                return false
            }
            guard let alert else {
                error = errors.combinedMessage ?? L10n.string("checkout.error.generic")
                return false
            }
            existing = alert
            BookingToast.done(summary(of: alert))
            onChange?()
            return true
        } catch {
            self.error = error.userFacingMessage
            return false
        }
    }

    /// Deletes the alert. Runs behind the shared confirmation, which reports
    /// the outcome, so a refusal is thrown rather than kept.
    func remove() async throws {
        guard let existing else { return }
        let result = try await host.client.run(DeleteAvailabilityAlertMutation(variables: .init(id: existing.id))).deleteAvailabilityAlert
        if let message = result.errors.combinedMessage { throw UserFacingError(message) }
        reset(to: nil)
        deleted = true
        onChange?()
    }

    /// What was set up, read back after saving: "We'll notify you by email
    /// about new Spin sessions on Tuesdays in the evening."
    private func summary(of alert: AvailabilityAlertData) -> String {
        let channels = Self.channelList(alert.channels)
        if kind == .signUpsOpen {
            return L10n.format("alerts.signUpsSummary %@ %@", table: .bookings, channels, activityName)
        }
        var when: [String] = []
        if !alert.daysOfWeek.isEmpty {
            when.append(String(format: L10n.string("alerts.summaryDays %@"), Self.dayList(alert.daysOfWeek)))
        }
        switch AlertTimePreset.of(alert.timeOfDay) {
        case .any: break
        case .morning: when.append(L10n.string("alerts.summaryMorning"))
        case .afternoon: when.append(L10n.string("alerts.summaryAfternoon"))
        case .evening: when.append(L10n.string("alerts.summaryEvening"))
        case .custom:
            let from = alert.timeOfDay?.from.map { Self.date(minutes: $0).formatted(date: .omitted, time: .shortened) } ?? ""
            let until = alert.timeOfDay?.until.map { Self.date(minutes: $0).formatted(date: .omitted, time: .shortened) } ?? ""
            when.append(String(format: L10n.string("alerts.summaryBetween %@ %@"), from, until))
        }
        let whenText = when.isEmpty ? L10n.string("alerts.summaryAnyTime") : when.joined(separator: " ")
        if let staff = alert.staffMember {
            if alert.activity == nil {
                return String(format: L10n.string("alerts.sessionsSummaryAnywhere %@ %@ %@"), channels, staff.name.full, whenText)
            }
            return String(format: L10n.string("alerts.sessionsSummaryWithStaff %@ %@ %@ %@"), channels, activityName, staff.name.full, whenText)
        }
        return String(format: L10n.string("alerts.sessionsSummary %@ %@ %@"), channels, activityName, whenText)
    }

    static func channelList(_ channels: [String]) -> String {
        let words = channels.compactMap { channel -> String? in
            switch channel {
            case "email": L10n.string("alerts.byEmail")
            case "push": L10n.string("alerts.byPush")
            case "sms": L10n.string("alerts.byText")
            default: nil
            }
        }
        return words.formatted(.list(type: .and))
    }

    nonisolated static func dayList(_ days: [String]) -> String {
        days.compactMap { dayName($0, plural: true) }.formatted(.list(type: .and))
    }

    nonisolated static func dayName(_ day: String, plural: Bool = false) -> String? {
        guard let index = alertDays.firstIndex(of: day) else { return nil }
        // `Calendar.weekdaySymbols` starts on Sunday.
        let symbols = plural ? Calendar.current.standaloneWeekdaySymbols : Calendar.current.shortStandaloneWeekdaySymbols
        return symbols[(index + 1) % 7]
    }

    nonisolated static func minutes(_ date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    nonisolated static func date(minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
    }
}

/// A session page's "Notify me about new sessions", offered from its ⋯
/// menu (`SessionMoreMenu`): one model per page, loaded once, whichever of
/// the page's headers (at rest, floating, the pushed page's bar) draws the
/// menu. Set by `.sessionAvailabilityAlert(sessionId:)` on the page.
@MainActor
@Observable
public final class SessionAlertOffer {
    fileprivate var model: AvailabilityAlertModel?
    fileprivate var sessionId: ID?
    fileprivate var editing = false

    public init() {}

    /// The menu offers it: a session the viewer holds no place on that can't
    /// be booked, as the body's button did.
    public var isOffered: Bool { model?.eligible == true }
    var label: String { model?.triggerLabel ?? "" }
    var isSet: Bool { model?.existing != nil }

    /// Signed out, sign in first so the alert knows where to reach them.
    func open(host: VerticalsHost) {
        guard let model else { return }
        host.whenSignedIn(for: .availabilityAlert) {
            Task {
                if model.availableChannels.isEmpty { await model.loadViewer() }
                self.editing = true
            }
        }
    }
}

extension EnvironmentValues {
    @Entry var sessionAlertOffer: SessionAlertOffer? = nil
}

private struct SessionAvailabilityAlertModifier: ViewModifier {
    let sessionId: ID?
    let offer: SessionAlertOffer

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand

    func body(content: Content) -> some View {
        @Bindable var offer = offer
        content
            .environment(\.sessionAlertOffer, offer)
            .sheet(isPresented: $offer.editing) {
                if let model = offer.model {
                    NavigationStack {
                        AvailabilityAlertSheet(model: model)
                    }
                    .environment(host)
                    .brandedSheet(brand)
                }
            }
            .task(id: "\(sessionId?.rawValue ?? "")-\(host.isSignedIn)") {
                guard let sessionId else {
                    offer.model = nil
                    offer.sessionId = nil
                    return
                }
                let model = offer.sessionId == sessionId ? offer.model ?? AvailabilityAlertModel(host: host, sessionId: sessionId)
                    : AvailabilityAlertModel(host: host, sessionId: sessionId)
                offer.model = model
                offer.sessionId = sessionId
                await model.load()
            }
    }
}

extension View {
    /// Offers "Notify me about new sessions" in the page's ⋯ menu for this
    /// session; nil (a place held, still loading) offers nothing. The page
    /// owns `offer`: a toolbar item doesn't see what this sets in the
    /// environment, so the page hands it to its bar's menu itself.
    public func sessionAvailabilityAlert(sessionId: ID?, offer: SessionAlertOffer) -> some View {
        modifier(SessionAvailabilityAlertModifier(sessionId: sessionId, offer: offer))
    }

    /// The page's alert offer, for a ⋯ menu drawn where the environment
    /// doesn't reach (a toolbar item).
    public func sessionAlertOffer(_ offer: SessionAlertOffer) -> some View {
        environment(\.sessionAlertOffer, offer)
    }
}

struct AvailabilityAlertSheet: View {
    @Bindable var model: AvailabilityAlertModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @State private var confirmation: ConfirmationRequest?

    var body: some View {
        Form {
            if let error = model.error {
                Section { Text(error).foregroundStyle(brand.criticalColor) }
            }
            if model.kind == .sessionsOpen, !model.staffOptions.isEmpty {
                Section(L10n.string("alerts.withLabel")) {
                    Picker(L10n.string("alerts.withLabel"), selection: $model.staffId) {
                        Label(L10n.string("alerts.anyone"), systemImage: "person.2").tag(ID?.none)
                        ForEach(model.staffOptions) { option in
                            Text(option.name).tag(Optional(option.id))
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    if let staff = model.staffOptions.first(where: { $0.id == model.staffId }), model.existing == nil {
                        Picker(L10n.string("alerts.whatLabel"), selection: $model.anywhere) {
                            Text(model.activityName).tag(false)
                            Text(String(format: L10n.string("alerts.anythingTheyLead %@"), staff.name)).tag(true)
                        }
                    }
                }
            }
            if model.kind == .sessionsOpen {
                whenSections
            }
            reachSection
        }
        .scrollContentBackground(.hidden)
        .background(brand.surfaceSecondaryBackground)
        .navigationTitle(model.heading)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            SessionsCloseToolbarItem()
            moreMenu
            SessionsConfirmToolbarItem(
                .custom(model.existing == nil ? L10n.string("alerts.save") : L10n.string("alerts.update")),
                isEnabled: model.canSave
            ) {
                Task { if await model.save() { dismiss() } }
            }
        }
        .sessionsConfirmation($confirmation)
        // Once the deleted alert's confirmation has reported and gone, so
        // does the sheet that edited it.
        .onChange(of: confirmation == nil) { _, closed in
            if closed, model.deleted {
                model.deleted = false
                dismiss()
            }
        }
    }

    /// Which days, and what time of day — a sessions alert's when.
    @ViewBuilder
    private var whenSections: some View {
        Section {
            HStack(spacing: SessionsSpacing.xs) {
                ForEach(alertDays, id: \.self) { day in
                    let on = model.days.contains(day)
                    Button {
                        if on { model.days.remove(day) } else { model.days.insert(day) }
                    } label: {
                        Text(AvailabilityAlertModel.dayName(day) ?? day)
                            .font(SessionsTypography.caption.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .foregroundStyle(on ? brand.accentOnColor : brand.surfacePrimaryText)
                            .background(brand.radii.roundShape.fill(on ? brand.accentColor : brand.surfaceTertiaryBackground))
                            // The tertiary fill is close to a light sheet's own background,
                            // so an off day also takes the attendance pills' hairline.
                            .overlay(brand.radii.roundShape.strokeBorder(on ? Color.clear : brand.surfacePrimaryBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AvailabilityAlertModel.dayName(day, plural: true) ?? day)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        } header: {
            Text(L10n.string("alerts.daysLabel"))
        } footer: {
            if model.days.isEmpty { Text(L10n.string("alerts.noDaysHelp")) }
        }
        Section {
            Picker(L10n.string("alerts.timeLabel"), selection: $model.timePreset) {
                Text(L10n.string("alerts.timeAny")).tag(AlertTimePreset.any)
                Text(L10n.string("alerts.timeMorning")).tag(AlertTimePreset.morning)
                Text(L10n.string("alerts.timeAfternoon")).tag(AlertTimePreset.afternoon)
                Text(L10n.string("alerts.timeEvening")).tag(AlertTimePreset.evening)
                Text(L10n.string("alerts.timeCustom")).tag(AlertTimePreset.custom)
            }
            if model.timePreset == .custom {
                DatePicker(L10n.string("alerts.timeFrom"), selection: $model.customFrom, displayedComponents: .hourAndMinute)
                DatePicker(L10n.string("alerts.timeUntil"), selection: $model.customUntil, displayedComponents: .hourAndMinute)
            }
        } footer: {
            if model.customTimeInvalid { Text(L10n.string("alerts.timeInvalid")).foregroundStyle(brand.criticalColor) }
        }
    }

    private var reachSection: some View {
        Section(L10n.string("alerts.reachLabel")) {
            if model.loadingViewer {
                SkeletonRow()
                SkeletonRow()
            } else if model.viewerFailed {
                HStack {
                    Text(L10n.string("alerts.viewerFailed", table: .bookings))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(brand.criticalColor)
                    Spacer()
                    Button(L10n.string("alerts.retry", table: .bookings)) {
                        Task { await model.loadViewer() }
                    }
                    .font(SessionsTypography.caption.weight(.semibold))
                }
            } else {
                if model.availableChannels.contains("email") {
                    channelToggle("email", label: L10n.string("alerts.emailChannel"), detail: model.email, icon: "envelope")
                }
                if model.availableChannels.contains("push") {
                    channelToggle("push", label: L10n.string("alerts.pushChannel"), detail: L10n.string("alerts.pushChannelHelp"), icon: "iphone")
                }
                if model.availableChannels.contains("sms"), !model.businessName.isEmpty {
                    channelToggle("sms", label: L10n.string("alerts.textChannel"), detail: model.smsDisclosure, icon: "message")
                    if model.channels.contains("sms") {
                        TextField(L10n.string("alerts.phoneLabel"), text: $model.smsPhone)
                            .textContentType(.telephoneNumber)
                            #if os(iOS)
                            .keyboardType(.phonePad)
                            #endif
                        if let phoneError = model.phoneError {
                            Text(phoneError).font(SessionsTypography.caption).foregroundStyle(brand.criticalColor)
                        }
                    }
                }
            }
        }
    }

    /// The alert's ⋯ menu beside the checkmark, once it exists: End holds
    /// Delete, last and red, behind the shared confirmation (AGENTS.md,
    /// "Action menus").
    @ToolbarContentBuilder
    private var moreMenu: some ToolbarContent {
        if model.existing != nil {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button(role: .destructive) {
                        confirmation = ConfirmationRequest(
                            title: L10n.string("alerts.deleteHeading"),
                            message: L10n.string("alerts.deleteBody"),
                            confirmLabel: L10n.string("alerts.delete"),
                            illustration: .delete,
                            successMessage: L10n.string("alerts.deletedToast"),
                            failureMessage: L10n.string("alerts.deleteFailed")
                        ) { [model] in
                            try await model.remove()
                        }
                    } label: {
                        Label(L10n.string("alerts.delete"), systemImage: "trash")
                    }
                    // Red icon and words alike: the sheet's brand tint would
                    // otherwise paint the trash in the accent.
                    .tint(.red)
                } label: {
                    Label(L10n.string("alerts.moreActions"), systemImage: "ellipsis")
                }
            }
        }
    }

    private func channelToggle(_ channel: String, label: String, detail: String?, icon: String) -> some View {
        Toggle(isOn: Binding(
            get: { model.channels.contains(channel) },
            set: { on in if on { model.channels.insert(channel) } else { model.channels.remove(channel) } }
        )) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                    if let detail {
                        Text(detail).font(SessionsTypography.caption).foregroundStyle(Color.sessionsSubduedText)
                    }
                }
            } icon: {
                Image(systemName: icon)
            }
        }
        .tint(brand.accentTextColor)
    }
}

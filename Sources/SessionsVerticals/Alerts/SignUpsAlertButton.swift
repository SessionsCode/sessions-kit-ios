import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// `RegistrationTiming { fixed beforeStart { minutes hours days } }`: when
/// sign-ups open or close, as a date or as an offset before the season starts.
struct RegistrationTimingData: Decodable, Sendable, Hashable {
    struct Offset: Decodable, Sendable, Hashable {
        let minutes: Int?
        let hours: Int?
        let days: Int?
    }

    let fixed: DateTime?
    let beforeStart: Offset?

    /// The instant it names: the fixed date, or the offset taken from the
    /// start ("2026-11-01" or a full timestamp). Nil when an offset has no
    /// start to anchor to — the web's `resolveRegistrationInstant`.
    func resolve(start: String?) -> Date? {
        if let fixed { return fixed.date }
        guard let offset = beforeStart, let start = Self.parse(start) else { return nil }
        let minutes = (offset.days ?? 0) * 1440 + (offset.hours ?? 0) * 60 + (offset.minutes ?? 0)
        return start.addingTimeInterval(-Double(minutes) * 60)
    }

    private static func parse(_ value: String?) -> Date? {
        guard let value else { return nil }
        if let date = try? Date(value, strategy: .iso8601) { return date }
        // A bare day is that day where the viewer is, so the date they read
        // back is the one the season starts on.
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}

extension SignInPurpose {
    /// Setting an alert: the account is where it is sent.
    static var availabilityAlert: SignInPurpose {
        SignInPurpose(
            heading: L10n.string("alerts.signInHeading", table: .bookings),
            reason: L10n.string("alerts.signInContext", table: .bookings)
        )
    }
}

/// When "Notify me when sign-ups open" is offered — the server's
/// `activitySignUpsOpenNow` rule, which refuses the alert otherwise: only an
/// activity booked as a whole, and only while its sign-ups aren't open now
/// (closed, or marked open with the opening still ahead).
public enum SignUpsAlertRule {
    public static func offered(bookedAsWhole: Bool, closed: Bool, opensAt: Date?, now: Date = .now) -> Bool {
        guard bookedAsWhole else { return false }
        return closed || (opensAt.map { $0 > now } ?? false)
    }
}

/// "Notify me when sign-ups open" — a league's call to action while its
/// sign-ups are closed, in place of Sign up. It says when they open when that
/// is known, and once an alert is set it says how the viewer will hear;
/// pressing it opens the same sheet to change or delete it. Signed out, it
/// signs the viewer in first so the alert knows where to reach them. The
/// web's league-sheet `DetailsPrimaryAction`.
public struct SignUpsAlertButton: View {
    let activityId: ID
    let activityName: String
    let businessName: String
    let opensAt: Date?

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @State private var model: AvailabilityAlertModel?
    @State private var editing = false

    public init(activityId: ID, activityName: String, businessName: String?, opensAt: Date?) {
        self.activityId = activityId
        self.activityName = activityName
        self.businessName = businessName ?? ""
        self.opensAt = opensAt
    }

    public var body: some View {
        // A stack, not a Group: the task must run before there is a button.
        VStack(spacing: 0) {
            if let model {
                Button {
                    host.whenSignedIn(for: .availabilityAlert) {
                        // The sheet shows its own skeleton while the viewer loads.
                        editing = true
                        Task { if model.availableChannels.isEmpty { await model.loadViewer() } }
                    }
                } label: {
                    Label(model.triggerLabel, systemImage: model.existing == nil ? "bell" : "bell.fill")
                }
                .buttonStyle(.sessions(model.existing == nil ? .primary : .secondary))
                // Signed in, the label waits for the viewer's alert rather
                // than flipping under the thumb once it lands.
                .disabled(host.isSignedIn && model.availableChannels.isEmpty && !model.viewerFailed)
                .sheet(isPresented: $editing) {
                    NavigationStack {
                        AvailabilityAlertSheet(model: model)
                    }
                    .environment(host)
                    .brandedSheet(brand)
                }
            }
        }
        .task(id: "\(activityId.rawValue)-\(host.isSignedIn)") {
            // Kept across a sign-in, so the sheet that opens after it is this one.
            let model = self.model ?? AvailabilityAlertModel(
                host: host,
                signUpsFor: activityId,
                activityName: activityName,
                businessName: businessName,
                // "October 31", as the web's league sheet writes it.
                opensLabel: opensAt.map { L10n.format("alerts.signUpsOpen %@", table: .bookings, $0.formatted(SessionsDateFormat.style().month(.wide).day())) }
            )
            self.model = model
            await model.load()
        }
    }
}

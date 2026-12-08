import Foundation
import Observation
import SwiftUI
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

/// A pass or membership the viewer bought for somebody else
/// (`PurchaseItem.gift`): who it is for, when the email went, and whether it
/// has been claimed. Held on the buyer as `awaitingClaim` until it is.
public struct PurchaseGift: Decodable, Sendable, Hashable {
    public let id: ID
    public let recipientName: String
    public let recipientEmail: String
    public let message: String?
    public let scheduledSendAt: DateTime?
    public let sentAt: DateTime?
    public let claimedAt: DateTime?
    public let keptByBuyer: Bool
    public let awaitingClaim: Bool

    public init(
        id: ID,
        recipientName: String,
        recipientEmail: String,
        message: String? = nil,
        scheduledSendAt: DateTime? = nil,
        sentAt: DateTime? = nil,
        claimedAt: DateTime? = nil,
        keptByBuyer: Bool = false,
        awaitingClaim: Bool
    ) {
        self.id = id
        self.recipientName = recipientName
        self.recipientEmail = recipientEmail
        self.message = message
        self.scheduledSendAt = scheduledSendAt
        self.sentAt = sentAt
        self.claimedAt = claimedAt
        self.keptByBuyer = keptByBuyer
        self.awaitingClaim = awaitingClaim
    }

    /// Where the gift stands, for the row's status line — the same decision
    /// the web's purchase page and the Android apps make.
    public enum State: Equatable, Sendable {
        /// Emailed, and the recipient has not claimed it yet.
        case sent(Date)
        /// Future-dated: the email goes on this day.
        case sends(Date)
        /// Waiting, but the email has not gone (a failed send, retrying).
        case notSent
        /// The buyer kept it themselves.
        case kept(Date)
        /// The recipient claimed it.
        case claimed(Date)
        /// Neither waiting nor claimed — its payment was reversed.
        case none
    }

    public func state(now: Date = .now) -> State {
        if awaitingClaim {
            if let sentAt { return .sent(sentAt.date) }
            if let scheduled = scheduledSendAt?.date, scheduled > now { return .sends(scheduled) }
            return .notSent
        }
        if let claimedAt {
            return keptByBuyer ? .kept(claimedAt.date) : .claimed(claimedAt.date)
        }
        return .none
    }

    /// A future-dated gift whose email has not gone yet: a resend only
    /// changes where it will go.
    public func isWaitingForItsDay(now: Date = .now) -> Bool {
        if case .sends = state(now: now) { return true }
        return false
    }
}

// MARK: - Operations

/// `resendGiftEmail` / `keepGift` as the buyer apps select them.
struct GiftActionPayload: Decodable, Sendable {
    struct Entitlement: Decodable, Sendable {
        let id: ID
        let status: String
    }
    let gift: PurchaseGift?
    let entitlement: Entitlement?
    let errors: [OperationErrorData]
}

/// Mails the recipient the same claim link again, optionally to a corrected
/// address. Only the order's buyer may.
struct ResendGiftEmailMutation: GraphQLOperation {
    static let operationName = "NativeResendGiftEmail"
    static let document = """
    mutation NativeResendGiftEmail($gift: ID!, $recipientEmail: String) {
      resendGiftEmail(gift: $gift, recipientEmail: $recipientEmail) {
        gift { id recipientName recipientEmail message scheduledSendAt sentAt claimedAt keptByBuyer awaitingClaim }
        entitlement { id status }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let gift: ID
        /// Nil sends to the address already on the gift.
        let recipientEmail: String?
    }

    struct Data: Decodable, Sendable {
        let resendGiftEmail: GiftActionPayload
    }

    let variables: Variables
}

/// Makes a gift nobody has claimed the buyer's own, from today.
struct KeepGiftMutation: GraphQLOperation {
    static let operationName = "NativeKeepGift"
    static let document = """
    mutation NativeKeepGift($gift: ID!) {
      keepGift(gift: $gift) {
        gift { id recipientName recipientEmail message scheduledSendAt sentAt claimedAt keptByBuyer awaitingClaim }
        entitlement { id status }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let gift: ID
    }

    struct Data: Decodable, Sendable {
        let keepGift: GiftActionPayload
    }

    let variables: Variables
}

// MARK: - Model

/// How a gift action failed: the server refused it with its own message
/// (`errors[0].message`, shown as it is), or it never got an answer — a
/// transport, GraphQL or decoding error, which only ever shows the action's
/// own failure line and never the raw text.
enum GiftActionError: Error, Equatable {
    case refused(String)
    case failed
}

/// Resends or keeps one gift for its buyer, holding the gift as the last
/// answer left it so the row updates before the screen reloads.
@MainActor
@Observable
public final class PurchaseGiftModel {
    public private(set) var gift: PurchaseGift
    private let host: VerticalsHost

    public init(host: VerticalsHost, gift: PurchaseGift) {
        self.host = host
        self.gift = gift
    }

    /// Replaces the gift with a fresher copy from a reload.
    func update(_ gift: PurchaseGift) { self.gift = gift }

    /// Whether the email has not gone yet and waits for its day: a resend
    /// then only changes where it will go.
    var changesAddressOnly: Bool { gift.isWaitingForItsDay() }

    /// Returns the toast to show. Throws `GiftActionError`.
    func resend(to email: String) async throws(GiftActionError) -> String {
        let addressOnly = changesAddressOnly
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        // Only send an address when it changed: the server keeps the one on
        // the gift otherwise.
        let changed = trimmed.caseInsensitiveCompare(gift.recipientEmail) == .orderedSame ? nil : trimmed
        let payload: GiftActionPayload
        do {
            payload = try await host.client.run(ResendGiftEmailMutation(variables: .init(
                gift: gift.id,
                recipientEmail: changed
            ))).resendGiftEmail
        } catch {
            throw .failed
        }
        if let message = payload.errors.first?.message { throw .refused(message) }
        if let updated = payload.gift { gift = updated }
        return addressOnly
            ? L10n.string("purchases.gift.resendUpdated")
            : L10n.string("purchases.gift.resendSent")
    }

    func keep() async throws(GiftActionError) {
        let payload: GiftActionPayload
        do {
            payload = try await host.client.run(KeepGiftMutation(variables: .init(gift: gift.id))).keepGift
        } catch {
            throw .failed
        }
        if let message = payload.errors.first?.message { throw .refused(message) }
        if let updated = payload.gift { gift = updated }
    }
}

// MARK: - Views

/// The "Gift" row on a purchase's detail: who it is for, where the email
/// went, where it stands, and — while it waits — resend or keep it.
struct PurchaseGiftCard: View {
    let model: PurchaseGiftModel
    let productName: String
    /// Reloads the screen once an action has landed.
    let onChange: () async -> Void

    @Environment(\.brandTheme) private var brand
    @Environment(\.toastCenter) private var toasts
    @State private var resending = false
    @State private var confirmation: ConfirmationRequest?

    var body: some View {
        let gift = model.gift
        SessionsCard {
            HStack(alignment: .top, spacing: SessionsSpacing.md) {
                Image(systemName: "gift")
                    .font(SessionsTypography.rowTitle)
                    .foregroundStyle(brand.accentTextColor)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string("purchases.gift.label"))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                    Text(String(format: L10n.string("purchases.gift.forRecipient"), gift.recipientName))
                        .font(SessionsTypography.rowTitleStrong)
                    Text(gift.recipientEmail)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .textSelection(.enabled)
                    if let line = Self.statusLine(gift) {
                        Text(line)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                            .transition(.sessionsCollapse)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                if gift.awaitingClaim {
                    Menu {
                        Button {
                            resending = true
                        } label: {
                            Label(
                                L10n.string(model.changesAddressOnly ? "purchases.gift.changeAction" : "purchases.gift.resendAction"),
                                systemImage: "paperplane"
                            )
                        }
                        Button {
                            confirmation = keepRequest(gift)
                        } label: {
                            Label(L10n.string("purchases.gift.keepAction"), systemImage: "gift")
                        }
                    } label: {
                        AccountRowMenuLabel()
                    }
                    .accessibilityLabel(String(format: L10n.string("purchases.gift.actions"), gift.recipientName))
                    .transition(.opacity)
                }
            }
        }
        .sessionsAnimation(value: gift)
        .sheet(isPresented: $resending) {
            GiftResendSheet(
                recipientName: gift.recipientName,
                initialEmail: gift.recipientEmail,
                copy: .buyer(gift: gift, changesAddressOnly: model.changesAddressOnly)
            ) { email throws(GiftActionError) in
                let message = try await model.resend(to: email)
                toasts.show(message)
                await onChange()
            }
        }
        .sessionsConfirmation($confirmation)
    }

    /// A gift whose email hasn't gone out has no link to stop: the email
    /// simply won't be sent.
    private func keepMessage(_ gift: PurchaseGift) -> String {
        if model.changesAddressOnly, let day = gift.scheduledSendAt?.date {
            return String(
                format: L10n.string("purchases.gift.keepBodyScheduled"),
                productName, gift.recipientName, PurchaseGiftCard.day(day)
            )
        }
        return String(format: L10n.string("purchases.gift.keepBody"), productName, gift.recipientName)
    }

    private func keepRequest(_ gift: PurchaseGift) -> ConfirmationRequest {
        var request = ConfirmationRequest(
            title: L10n.string("purchases.gift.keepHeading"),
            message: keepMessage(gift),
            confirmLabel: L10n.string("purchases.gift.keepPrimary"),
            illustration: .approve,
            tone: .neutral,
            successMessage: L10n.string("purchases.gift.keepDone"),
            failureMessage: L10n.string("purchases.gift.keepError")
        ) {
            do throws(GiftActionError) {
                try await model.keep()
            } catch {
                // A refusal says the server's sentence; no answer says the
                // action's own failure line.
                if case .refused(let message) = error { throw UserFacingError(message) }
                throw GiftActionError.failed
            }
            await onChange()
        }
        // A refusal says the server's own sentence, alone.
        request.refusalReplacesFailure = true
        return request
    }

    /// "Sent Oct 3 · not claimed yet", "Sends Dec 24", "Yours since Oct 9"…
    static func statusLine(_ gift: PurchaseGift, now: Date = .now) -> String? {
        switch gift.state(now: now) {
        case .sent(let date): return String(format: L10n.string("purchases.gift.sentNotClaimed"), day(date))
        case .sends(let date): return String(format: L10n.string("purchases.gift.sendsOn"), day(date))
        case .notSent: return L10n.string("purchases.gift.notSent")
        case .kept(let date): return String(format: L10n.string("purchases.gift.keptByYou"), day(date))
        case .claimed(let date): return String(format: L10n.string("purchases.gift.claimed"), day(date))
        case .none: return nil
        }
    }

    /// "Oct 20, 2026" — the medium date the web prints.
    static func day(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }
}

/// The words on the resend sheet, which change when the email has not gone
/// yet and the sheet only changes where it will go.
struct GiftResendCopy {
    let heading: String
    let help: String
    let primary: String
    /// The line for an action that never got an answer.
    let failure: String

    static func buyer(gift: PurchaseGift, changesAddressOnly: Bool) -> GiftResendCopy {
        if changesAddressOnly, let day = gift.scheduledSendAt?.date {
            return GiftResendCopy(
                heading: L10n.string("purchases.gift.changeHeading"),
                help: String(format: L10n.string("purchases.gift.changeHelp"), PurchaseGiftCard.day(day)),
                primary: L10n.string("purchases.gift.changePrimary"),
                failure: L10n.string("purchases.gift.resendError")
            )
        }
        return GiftResendCopy(
            heading: L10n.string("purchases.gift.resendHeading"),
            help: String(format: L10n.string("purchases.gift.resendHelp"), gift.recipientName),
            primary: L10n.string("purchases.gift.resendPrimary"),
            failure: L10n.string("purchases.gift.resendError")
        )
    }
}

/// "Resend gift" (or "Change recipient email" before the email has gone):
/// the address, prefilled and correctable, and Send.
struct GiftResendSheet: View {
    let recipientName: String
    let copy: GiftResendCopy
    let submit: (String) async throws(GiftActionError) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @State private var email: String
    @State private var error: String?
    @State private var sending = false

    init(
        recipientName: String,
        initialEmail: String,
        copy: GiftResendCopy,
        submit: @escaping (String) async throws(GiftActionError) -> Void
    ) {
        self.recipientName = recipientName
        self.copy = copy
        self.submit = submit
        _email = State(initialValue: initialEmail)
    }

    /// Non-empty and has an "@" — the server checks the rest.
    private var isSendable: Bool {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.contains("@")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                    VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                        SessionsFieldGroup([
                            SessionsField(
                                label: L10n.string("purchases.gift.resendEmailLabel"),
                                kind: .email,
                                text: $email,
                                isInvalid: error != nil,
                                submit: (.send, { if isSendable && !sending { Task { await send() } } })
                            ),
                        ])
                        if let error {
                            SessionsInlineError(error)
                        }
                        Text(copy.help)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button(copy.primary) {
                        Task { await send() }
                    }
                    .buttonStyle(.sessions(.primary, isLoading: sending))
                    .disabled(!isSendable || sending)
                }
                .padding()
                .sessionsAnimation(value: error)
            }
            .brandedSheetSurface(brand)
            .navigationTitle(copy.heading)
            .accountInlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", table: .account)) { dismiss() }
                        .disabled(sending)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(sending)
        // A refusal is about what was typed: editing the address clears it.
        .onChange(of: email) { if error != nil { error = nil } }
    }

    private func send() async {
        sending = true
        error = nil
        defer { sending = false }
        do throws(GiftActionError) {
            try await submit(email)
            dismiss()
        } catch {
            let message = switch error {
            case .refused(let message): message
            case .failed: copy.failure
            }
            self.error = message
            AccessibilityNotification.Announcement(message).post()
        }
    }
}

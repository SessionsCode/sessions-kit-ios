import SwiftUI
@_exported import SessionsConfirmIllustration

/// A destructive (or consequential) action waiting for the person to confirm
/// it — the native form of the web's confirm → report → animate beats.
///
/// Set one on a `@State` binding from the trigger instead of running the
/// mutation; ``SwiftUI/View/sessionsConfirmation(_:)`` presents the sheet,
/// runs `perform` behind a busy primary button, closes, and reports the
/// outcome through the ``ToastCenter`` — `successMessage` on success, or
/// `failureMessage` with the server's message as its detail on failure.
/// `perform` animates the row out itself (see ``SessionsMotion``).
///
/// Copy rules: the title names the act and the thing ("Cancel Reformer
/// Pilates", "Delete alert"), never "this" and never a question mark;
/// `message` says what actually happens; `confirmLabel` repeats the verb with
/// the kind of thing ("Cancel membership"); the secondary is always "Go
/// back"; the toasts name the object. `illustration` picks the spot drawing
/// from the shared set by the act (delete, remove, cancel…); every request
/// names one, since the labels are localized and can't be read for a verb.
public struct ConfirmationRequest: Identifiable {
    public enum Tone: Sendable {
        /// Takes something away for good — red primary button.
        case destructive
        /// A reversible but consequential switch — accent primary button.
        case neutral
    }

    public let id = UUID()
    public var title: String
    public var message: String
    public var confirmLabel: String
    public var illustration: ConfirmIllustrationKind
    public var tone: Tone
    public var successMessage: String
    public var failureMessage: String
    /// When `perform` throws a refusal that carries its own sentence (a
    /// `UserFacingMessage`), show that sentence alone in place of
    /// `failureMessage` + detail. Anything else still shows `failureMessage`.
    public var refusalReplacesFailure = false
    public var perform: @MainActor () async throws -> Void

    public init(
        title: String,
        message: String,
        confirmLabel: String,
        illustration: ConfirmIllustrationKind,
        tone: Tone = .destructive,
        successMessage: String,
        failureMessage: String,
        perform: @escaping @MainActor () async throws -> Void
    ) {
        self.title = title
        self.message = message
        self.confirmLabel = confirmLabel
        self.illustration = illustration
        self.tone = tone
        self.successMessage = successMessage
        self.failureMessage = failureMessage
        self.perform = perform
    }
}

/// An error that carries a message meant for people — a GraphQL
/// `errors[0].message`, a `userErrors` entry. The failure toast shows it as
/// its second line; any other error gets no detail, so nothing technical
/// (`String(describing: error)`) ever reaches the screen.
public protocol UserFacingMessage: Error {
    var userFacingMessage: String? { get }
}

/// A plain user-facing failure, for `perform` closures that read a mutation's
/// own error payload.
public struct UserFacingError: UserFacingMessage, LocalizedError, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var userFacingMessage: String? { message }
    public var errorDescription: String? { message }
}

public extension Error {
    /// The message to show people for this error, or nil when it is
    /// technical. Offline and timeout errors get the system's own sentence.
    var sessionsUserMessage: String? {
        if let error = self as? any UserFacingMessage { return error.userFacingMessage }
        if let error = self as? URLError {
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost, .timedOut:
                return error.localizedDescription
            default:
                return nil
            }
        }
        return nil
    }

    /// What to put on screen for this error: its user-facing message, or the
    /// standard "Something went wrong" line. Never `String(describing:)`.
    var sessionsFriendlyMessage: String {
        sessionsUserMessage ?? String(localized: "error.generic", bundle: .module)
    }
}

public extension View {
    /// Presents `request` as a confirmation sheet while it is non-nil.
    func sessionsConfirmation(_ request: Binding<ConfirmationRequest?>) -> some View {
        sheet(item: request) { request in
            ConfirmationSheet(request: request)
        }
    }
}

struct ConfirmationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.toastCenter) private var toasts
    @Environment(\.brandTheme) private var brand
    @State private var busy = false
    @State private var height: CGFloat = 320

    let request: ConfirmationRequest

    var body: some View {
        VStack(spacing: SessionsSpacing.lg) {
            // The spot illustration in place of a tinted icon tile: the
            // brand's accent over the sheet's own surface, at the grid's
            // native 112 × 84 (web's 7rem, Android's 112dp).
            ConfirmIllustration(
                kind: request.illustration,
                accent: brand.accentColor,
                surface: brand.surfacePrimaryBackground
            )
            .frame(
                width: ConfirmIllustrationKind.gridSize.width,
                height: ConfirmIllustrationKind.gridSize.height
            )
                .padding(.top, SessionsSpacing.xl)

            VStack(spacing: SessionsSpacing.sm) {
                Text(request.title)
                    .font(SessionsTypography.sectionTitle)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(request.message)
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: SessionsSpacing.sm) {
                Button(request.confirmLabel) {
                    Task { await confirm() }
                }
                .buttonStyle(.sessions(request.tone == .destructive ? .destructive : .primary, isLoading: busy))
                .disabled(busy)

                Button {
                    dismiss()
                } label: {
                    Text("confirmation.keep", bundle: .module)
                }
                .buttonStyle(.sessions(.secondary))
                .disabled(busy)
            }
            .padding(.top, SessionsSpacing.sm)
        }
        .padding(.horizontal, SessionsSpacing.xl)
        .padding(.bottom, SessionsSpacing.lg)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        // An opaque sheet in the brand's surface, the same colour the art's
        // underlays paint, so they never show as patches on glass.
        .presentationBackground(brand.surfacePrimaryBackground)
        .interactiveDismissDisabled(busy)
    }

    private func confirm() async {
        busy = true
        do {
            try await request.perform()
            dismiss()
            toasts.show(request.successMessage, tone: .positive)
        } catch {
            dismiss()
            if request.refusalReplacesFailure,
               let refusal = (error as? any UserFacingMessage)?.userFacingMessage {
                toasts.show(refusal, tone: .critical)
            } else {
                toasts.show(
                    request.failureMessage,
                    detail: error.sessionsUserMessage,
                    tone: .critical
                )
            }
        }
        busy = false
    }
}

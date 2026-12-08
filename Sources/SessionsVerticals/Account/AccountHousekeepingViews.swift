import SwiftUI
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

// MARK: - Connected apps

/// Apps the viewer allowed into their account, each with a way to cut it off.
/// Renders nothing when there are none, the way the web section hides.
struct ConnectedAppsSection: View {
    let onNotice: (Toast) -> Void

    @Environment(AccountHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @State private var grants: [OAuthGrantData] = []
    @State private var confirmation: ConfirmationRequest?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !grants.isEmpty {
                AccountSection(L10n.string("apps.heading", table: .account), description: L10n.string("apps.description", table: .account)) {
                    VStack(spacing: 0) {
                        ForEach(grants) { grant in
                            row(grant)
                                .transition(.opacity.combined(with: .move(edge: .leading)))
                            if grant.id != grants.last?.id { Divider().padding(.leading, 60) }
                        }
                    }
                    .sessionsCardSurface(padding: 0)
                }
                .transition(.opacity)
            }
        }
        .animation(.snappy, value: grants)
        .sessionsConfirmation($confirmation)
        .task { await load() }
    }

    private func row(_ grant: OAuthGrantData) -> some View {
        HStack(spacing: SessionsSpacing.md) {
            Avatar(name: grant.app.name, url: grant.app.logoUrl.flatMap(URL.init(string:)), size: 36, rounded: true)
            VStack(alignment: .leading, spacing: 2) {
                Text(grant.app.name)
                    .font(SessionsTypography.rowTitle)
                    .foregroundStyle(brand.surfacePrimaryText)
                Text(grant.app.description?.accountNilIfBlank ?? connectedOn(grant))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .lineLimit(2)
                if grant.app.description?.accountNilIfBlank != nil {
                    Text(connectedOn(grant))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
            Spacer(minLength: SessionsSpacing.sm)
            Menu {
                Button(role: .destructive) {
                    confirmation = ConfirmationRequest(
                        title: L10n.format("apps.disconnectHeading", table: .account, grant.app.name),
                        message: L10n.string("apps.disconnectBody", table: .account),
                        confirmLabel: L10n.string("apps.disconnectConfirm", table: .account),
                        illustration: .signOut,
                        successMessage: L10n.format("apps.disconnected", table: .account, grant.app.name),
                        failureMessage: L10n.format("apps.disconnectFailed", table: .account, grant.app.name),
                        perform: { try await revoke(grant) }
                    )
                } label: {
                    Label(L10n.string("apps.disconnect", table: .account), systemImage: "link.badge.plus")
                }
            } label: {
                AccountRowMenuLabel()
            }
            .accessibilityLabel(L10n.format("common.actionsFor", table: .account, grant.app.name))
        }
        .padding(SessionsSpacing.md)
    }

    private func connectedOn(_ grant: OAuthGrantData) -> String {
        L10n.format("apps.connectedOn", table: .account, grant.createdAt.date.formatted(date: .abbreviated, time: .omitted))
    }

    private func load() async {
        if let result = try? await host.client.run(AccountConnectedAppsQuery()) {
            grants = result.me?.oauthGrants ?? []
        }
    }

    /// Behind the shared confirmation; throws the server's message on failure.
    private func revoke(_ grant: OAuthGrantData) async throws {
        let result = try await host.client.run(RevokeAccountOAuthGrantMutation(variables: .init(id: grant.id)))
        if let message = result.revokeOAuthGrant.errors.combinedMessage { throw accountFailure(message) }
        grants.removeAll { $0.id == grant.id }
    }
}

// MARK: - Where you're signed in

@MainActor
@Observable
final class SignInsModel {
    private(set) var status: LoadStatus<[UserSessionData]> = .idle
    private(set) var busyId: ID?
    private(set) var signingOutOthers = false
    var notice: Toast?

    private let host: AccountHost

    init(host: AccountHost) { self.host = host }

    func load() async {
        if case .loaded = status {} else { status = .loading }
        do {
            let result = try await host.client.run(AccountSignInsQuery())
            status = .loaded(result.me?.sessions ?? [])
        } catch {
            if case .loaded = status {} else { status = error.isCancellation ? .idle : .failed(String(describing: error)) }
        }
    }

    /// Behind the shared confirmation; throws the server's message on failure.
    func revoke(_ session: UserSessionData) async throws {
        busyId = session.id
        defer { busyId = nil }
        let result = try await host.client.run(RevokeSessionMutation(variables: .init(session: session.id)))
        if let message = result.revokeSession.errors.combinedMessage { throw accountFailure(message) }
        if case .loaded(let sessions) = status {
            status = .loaded(sessions.filter { $0.id != session.id })
        }
        await load()
    }

    func signOutOthers() async throws {
        signingOutOthers = true
        defer { signingOutOthers = false }
        let result = try await host.client.run(RevokeOtherSessionsMutation())
        if let message = result.revokeOtherSessions.errors.combinedMessage { throw accountFailure(message) }
        if case .loaded(let sessions) = status {
            status = .loaded(sessions.filter(\.current))
        }
        await load()
    }
}

/// The viewer's active sign-ins, with a sign-out on each one but this device
/// and on all the others at once.
public struct SignInsView: View {
    @Environment(AccountHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @State private var model: SignInsModel?
    @State private var confirmation: ConfirmationRequest?

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                Text(L10n.string("signIns.description", table: .account))
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
                if let model {
                    switch model.status {
                    case .idle, .loading:
                        AccountSkeletonList(rows: 3)
                    case .failed:
                        AccountErrorState { Task { await model.load() } }
                    case .loaded(let sessions):
                        list(sessions, model: model)
                    }
                } else {
                    AccountSkeletonList(rows: 3)
                }
            }
            .padding()
        }
        .background(brand.surfaceSecondaryBackground)
        .navigationTitle(L10n.string("signIns.heading", table: .account))
        .accountInlineTitle()
        .toolbar {
            if let model, case .loaded(let sessions) = model.status, sessions.contains(where: { !$0.current }) {
                ToolbarItem(placement: .primaryAction) {
                    Button(L10n.string("signIns.signOutOthers", table: .account)) { confirmSignOutOthers(model) }
                        .disabled(model.signingOutOthers)
                }
            }
        }
        .toast(Binding(get: { model?.notice }, set: { model?.notice = $0 }))
        .sessionsConfirmation($confirmation)
        .refreshable { await model?.load() }
        .task {
            if model == nil {
                let model = SignInsModel(host: host)
                self.model = model
            }
            // A load cancelled because the screen was left goes back to `.idle`;
            // run it again on return rather than leaving the skeleton up.
            if let model, model.status.needsLoad { await model.load() }
        }
    }

    @ViewBuilder
    private func list(_ sessions: [UserSessionData], model: SignInsModel) -> some View {
        if sessions.isEmpty {
            AccountEmptyState(
                systemImage: "desktopcomputer",
                heading: L10n.string("signIns.empty", table: .account),
                subheading: L10n.string("signIns.emptySubheading", table: .account)
            )
        } else {
            VStack(spacing: 0) {
                ForEach(sessions) { session in
                    row(session, model: model)
                        .transition(.opacity.combined(with: .move(edge: .leading)))
                    if session.id != sessions.last?.id { Divider().padding(.leading, SessionsSpacing.md) }
                }
            }
            .sessionsCardSurface(padding: 0)
            .animation(.snappy, value: sessions)
            if sessions.contains(where: { !$0.current }) {
                Button(L10n.string("signIns.signOutOthers", table: .account)) { confirmSignOutOthers(model) }
                    .buttonStyle(.sessions(.secondary, isLoading: model.signingOutOthers))
            }
        }
    }

    private func row(_ session: UserSessionData, model: SignInsModel) -> some View {
        let device = session.deviceLabel ?? L10n.string("signIns.unknownDevice", table: .account)
        return HStack(spacing: SessionsSpacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: SessionsSpacing.sm) {
                    Text(device)
                        .font(SessionsTypography.rowTitle)
                        .foregroundStyle(brand.surfacePrimaryText)
                    if session.current {
                        Pill(L10n.string("signIns.thisDevice", table: .account))
                    }
                }
                if let business = session.business {
                    HStack(spacing: SessionsSpacing.xs) {
                        Avatar(
                            name: business.name,
                            url: business.brand?.icon.flatMap { URL(string: $0.url) },
                            thumbHash: business.brand?.icon?.thumbhash,
                            size: 16,
                            rounded: true
                        )
                        // The line beside it names the business.
                        .accessibilityHidden(true)
                        Text(L10n.format("signIns.onBusinessSite", table: .account, business.name))
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                }
                Text(L10n.format("signIns.lastActive", table: .account, AccountDates.relativeDateTime(session.lastUsedAt.date)))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
                if let ip = session.ipAddress {
                    Text(ip)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
            Spacer(minLength: SessionsSpacing.sm)
            if !session.current {
                if model.busyId == session.id {
                    ProgressView().controlSize(.small)
                } else {
                    Button {
                        confirmation = ConfirmationRequest(
                            title: L10n.format("signIns.revokeHeading", table: .account, device),
                            message: L10n.string("signIns.revokeBody", table: .account),
                            confirmLabel: L10n.string("signIns.revokeConfirm", table: .account),
                            illustration: .signOut,
                            successMessage: L10n.string("signIns.revoked", table: .account),
                            failureMessage: L10n.string("signIns.revokeFailed", table: .account),
                            perform: { try await model.revoke(session) }
                        )
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.string("signIns.revoke", table: .account))
                }
            }
        }
        .padding(SessionsSpacing.md)
    }

    private func confirmSignOutOthers(_ model: SignInsModel) {
        confirmation = ConfirmationRequest(
            title: L10n.string("signIns.signOutOthersHeading", table: .account),
            message: L10n.string("signIns.signOutOthersBody", table: .account),
            confirmLabel: L10n.string("signIns.signOutOthersConfirm", table: .account),
            illustration: .signOut,
            successMessage: L10n.string("signIns.signOutOthersDone", table: .account),
            failureMessage: L10n.string("signIns.signOutOthersFailed", table: .account),
            perform: { try await model.signOutOthers() }
        )
    }
}

// MARK: - Export

/// Generates the account CSV and offers it to share or save.
struct AccountExportSheet: View {
    @Environment(AccountHost.self) private var host
    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @State private var working = false
    @State private var error: String?
    @State private var export: (url: URL, rows: Int)?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                Text(L10n.string("export.sheetBody", table: .account))
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
                Text(L10n.string("export.allRows", table: .account))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
                if let export {
                    HStack(spacing: SessionsSpacing.md) {
                        Image(systemName: "doc.text")
                            .font(.title2)
                            .foregroundStyle(brand.accentTextColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: "account.csv")
                                .font(SessionsTypography.rowTitleStrong)
                            Text(export.rows == 1 ? L10n.string("export.rowsOne", table: .account) : L10n.format("export.rowsOther", table: .account, "\(export.rows)"))
                                .font(SessionsTypography.caption)
                                .foregroundStyle(Color.sessionsSubduedText)
                        }
                        Spacer()
                        ShareLink(item: export.url) {
                            Label(L10n.string("export.share", table: .account), systemImage: "square.and.arrow.up")
                        }
                        .tint(brand.accentTextColor)
                    }
                    .padding(SessionsSpacing.md)
                    .sessionsCardSurface(padding: 0)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                }
                if let error {
                    Text(error)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsCriticalText)
                }
                Button(L10n.string("export.generate", table: .account)) { Task { await generate() } }
                    .buttonStyle(.sessions(export == nil ? .primary : .secondary, isLoading: working))
                    .disabled(working)
                Spacer()
            }
            .padding()
            .animation(.snappy, value: export?.url)
            .brandedSheetSurface(brand)
            .navigationTitle(L10n.string("export.sheetHeading", table: .account))
            .accountInlineTitle()
            .toolbar {
                SessionsCloseToolbarItem()
            }
        }
        .presentationDetents([.medium])
    }

    private func generate() async {
        working = true
        error = nil
        defer { working = false }
        do {
            let result = try await host.client.run(GenerateAccountExportMutation())
            if let message = result.generateAccountExport.errors.combinedMessage {
                error = message
                return
            }
            guard let generated = result.generateAccountExport.export,
                  let url = URL(string: generated.url, relativeTo: host.origin)?.absoluteURL else {
                error = L10n.string("export.error", table: .account)
                return
            }
            export = (url, generated.rowCount)
        } catch {
            self.error = L10n.string("export.error", table: .account)
        }
    }
}

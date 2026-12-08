import SwiftUI
import SessionsDesignSystem
import UserNotifications
#if canImport(UIKit)
import UIKit
#endif

/// The top of the Notifications page: whether this device gets push
/// notifications — "On", or "Off" with the one way to turn them on. Hidden
/// in an app that sends none (no ``AccountHost``, or one without
/// `enablePush`).
struct PushNotificationsSection: View {
    @Environment(AccountHost.self) private var host: AccountHost?
    @Environment(\.brandTheme) private var brand
    @Environment(\.scenePhase) private var scenePhase
    @State private var status: UNAuthorizationStatusBox?

    var body: some View {
        if let enable = host?.enablePush {
            AccountSection(L10n.string("notifications.push", table: .account), description: L10n.string("notifications.description", table: .account)) {
                HStack(spacing: SessionsSpacing.md) {
                    Image(systemName: isOn ? "bell.badge" : "bell.slash")
                        .foregroundStyle(brand.accentTextColor)
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    if let status {
                        Text(L10n.string(isOn ? "notifications.on" : "notifications.off", table: .account))
                            .font(SessionsTypography.rowTitle)
                            .foregroundStyle(brand.surfacePrimaryText)
                        Spacer()
                        switch status.value {
                        case .denied:
                            #if canImport(UIKit)
                            Button(L10n.string("notifications.openSettings", table: .account)) {
                                if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }
                            .tint(brand.accentTextColor)
                            #endif
                        case .notDetermined:
                            Button(L10n.string("notifications.turnOn", table: .account)) {
                                Task {
                                    await enable()
                                    await refresh()
                                }
                            }
                            .tint(brand.accentTextColor)
                        default:
                            EmptyView()
                        }
                    } else {
                        SkeletonView().frame(width: 48, height: 14)
                        Spacer()
                    }
                }
                .frame(minHeight: 28)
                .padding(SessionsSpacing.md)
                .sessionsCardSurface(padding: 0)
                .sessionsAnimation(value: status)
            }
            .task(id: scenePhase) { await refresh() }
        }
    }

    private var isOn: Bool {
        switch status?.value {
        case .authorized, .provisional, .ephemeral: true
        default: false
        }
    }

    private func refresh() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        status = UNAuthorizationStatusBox(value: settings.authorizationStatus)
    }
}

private struct UNAuthorizationStatusBox: Equatable {
    let value: UNAuthorizationStatus
}

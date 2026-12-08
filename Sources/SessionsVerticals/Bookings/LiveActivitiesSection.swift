#if os(iOS)
import SwiftUI
import UIKit
import SessionsDesignSystem
import SessionsLiveSurfaces

/// Notifications → Live Activities: whether a booked class shows on the
/// Lock Screen and in the Dynamic Island on its way to the start, under the
/// push switch it sits beside. Off ends any that are showing; on puts the
/// next one back. The widgets aren't affected: they're added by hand and
/// removed the same way.
///
/// Shown where push is (Sessions Go and Blueprint, whose widget extensions
/// draw the activity), and only on an iPhone: an iPad has none.
struct LiveActivitiesSection: View {
    @Environment(AccountHost.self) private var host: AccountHost?
    @Environment(\.brandTheme) private var brand
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(BookingLiveActivity.enabledKey) private var enabled = true
    /// iOS's own switch for this app, reread on every return to the app.
    @State private var systemAllows: Bool
    private let readsSystem: Bool

    /// - Parameter systemAllows: iOS's switch as given, for a render with no
    ///   app to ask; nil reads it.
    init(systemAllows: Bool? = nil) {
        _systemAllows = State(initialValue: systemAllows ?? true)
        readsSystem = systemAllows == nil
    }

    var body: some View {
        if host?.enablePush != nil, UIDevice.current.userInterfaceIdiom == .phone {
            AccountSection(
                L10n.string("liveActivities.toggle", table: .bookings),
                description: L10n.string(systemAllows ? "liveActivities.footer" : "liveActivities.footerSystemOff", table: .bookings)
            ) {
                HStack(spacing: SessionsSpacing.md) {
                    Image(systemName: "platter.filled.bottom.iphone")
                        .foregroundStyle(brand.accentTextColor)
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    if systemAllows {
                        Toggle(isOn: Binding(get: { enabled }, set: { BookingLiveActivity.setEnabled($0) })) {
                            Text(L10n.string("liveActivities.onLockScreen", table: .bookings))
                                .font(SessionsTypography.rowTitle)
                                .foregroundStyle(brand.surfacePrimaryText)
                        }
                        .tint(brand.accentColor)
                    } else {
                        // Off in iOS: this switch can't turn them on, so
                        // point at the one that can.
                        Text(L10n.string("liveActivities.off", table: .bookings))
                            .font(SessionsTypography.rowTitle)
                            .foregroundStyle(brand.surfacePrimaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button(L10n.string("liveActivities.openSettings", table: .bookings)) {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                        .tint(brand.accentTextColor)
                    }
                }
                .frame(minHeight: 28)
                .padding(SessionsSpacing.md)
                .sessionsCardSurface(padding: 0)
            }
            .task(id: scenePhase) { if readsSystem { systemAllows = BookingLiveActivity.systemAllows } }
        }
    }
}
#endif

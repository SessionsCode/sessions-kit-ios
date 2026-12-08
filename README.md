# Sessions Kit for iOS

Sessions Kit puts your Sessions schedule, booking, products, checkout and account inside **your own iPhone app**. It is the native twin of the [Sessions embeds](https://go.sessions.website/build/embeds): one SwiftUI element per embed, drawn with the system's navigation, sheets, controls and type, and themed to match your app.

> This repository is generated from the Sessions monorepo on every release. Issues are welcome; pull requests can't be merged here.

Full guide: [go.sessions.website/build/embeds/ios](https://go.sessions.website/build/embeds/ios)

## Install

Requires iOS 26 and Swift 6. In Xcode, choose **File › Add Package Dependencies…**, enter `https://github.com/SessionsCode/sessions-kit-ios`, and add the **SessionsKit** product. Or, in `Package.swift`:

```swift
.package(url: "https://github.com/SessionsCode/sessions-kit-ios", from: "0.1.0")
```

## Name your business once

Set `SessionsBusiness` to your handle in your app's `Info.plist`, and you need no code at all. Or say it in code, on your scene or any view; an inner `.sessions(…)` overrides an outer one:

```swift
import SessionsKit

@main struct StudioApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                Tab("Schedule", systemImage: "calendar") { NavigationStack { SessionsScheduleView() } }
                Tab("Shop", systemImage: "bag") { NavigationStack { SessionsProductsView() } }
                Tab("Account", systemImage: "person.crop.circle") { NavigationStack { SessionsAccountView() } }
            }
        }
        .sessions(business: "your-handle", theme: .app, applePayMerchantID: "merchant.com.example.studio")
    }
}
```

## Elements

| Web embed                    | SwiftUI                                                                                 |
| ---------------------------- | --------------------------------------------------------------------------------------- |
| `<sessions-context>`         | `.sessions(business:theme:applePayMerchantID:)`                                         |
| `<sessions-schedule>`        | `SessionsScheduleView(view:location:)`                                                  |
| `<sessions-appointments>`    | `SessionsAppointmentsView()`                                                            |
| `<sessions-sheet>`           | `.sessionsSheet(session:)`, `.sessionsSheet(activity:start:isPresented:)`               |
| `<sessions-products>`        | `SessionsProductsView()`                                                                |
| `<sessions-product-sheet>`   | `.sessionsProductSheet(product:)`                                                       |
| `<sessions-account>`         | `SessionsAccountView()`                                                                 |
| `<sessions-account-menu>`    | `SessionsAccountButton()` — for a toolbar                                               |
| `<sessions-account-card>`    | `SessionsMemberCard()`                                                                  |
| `<sessions-reservations>`    | `SessionsReservationsView()`                                                            |
| `<sessions-active-products>` | `SessionsPassesView()`                                                                  |
| UIKit                        | `Sessions.configure(business:…)`, then `SessionsViewController(.schedule(view: .week))` |

Elements bring their behaviour: tapping a session opens its sheet (booking, spot picking, contracts, checkout) over your screen without touching your navigation, and sign-in opens on its own when an action needs an account.

## Theming

- `.business` (default): your Sessions brand.
- `.app`: follow your app — its `AccentColor`, system backgrounds, font design, Dynamic Type and light/dark.
- `.custom(accent:background:surface:text:corners:font:)`: your own values.

Set it for the whole app on `.sessions(theme:)`, or on any element with `.sessionsTheme(_:)`.

## Accounts and events

People sign in with a code sent to their email and stay signed in to your business on that device. If your app has its own login, hand the Kit a Sessions token with `setAuthToken(_:)`.

```swift
RootView()
    .onSessionsSignIn { user in … }
    .onSessionsBooked { booking in … }
    .onSessionsPurchased { purchase in … }

@Environment(\.sessionsKit) private var sessions // user, signIn(), signOut(), setAuthToken(_:), handle(url:)
```

## License

Apache License 2.0: see [LICENSE](LICENSE) and [NOTICE](NOTICE). The licence covers this code, not the Sessions name or marks, and using the Kit is subject to the [Sessions terms](https://go.sessions.website/terms).

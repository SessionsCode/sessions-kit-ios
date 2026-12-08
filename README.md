# Sessions Kit for iOS

Sessions Kit puts the embeds inside your business's own iPhone app as SwiftUI views: the same schedule, booking, products, checkout and account, drawn with iOS's own navigation, sheets, controls and type, and themed to match your app.

> This repository is generated from the Sessions monorepo on every release, so pull requests can't be merged here; issues are welcome. The full guide is at [go.sessions.website/build/embeds/ios](https://go.sessions.website/build/embeds/ios). This is version 0.1.0; what changed is in the [changelog](CHANGELOG.md).

## Install

Add the Swift package with Xcode or in Package.swift, then depend on the SessionsKit product. It needs iOS 26 or later.

```swift
// Xcode › File › Add Package Dependencies…
// https://github.com/SessionsCode/sessions-kit-ios — or in Package.swift:
.package(url: "https://github.com/SessionsCode/sessions-kit-ios", from: "0.1.0")
// then depend on the "SessionsKit" product
```

## Name your business once

Your app names its business in one place, and every element inside reads it, the way the embeds read `<sessions-context>`.

Set SessionsBusiness in your Info.plist and no code is needed. Or call .sessions(business:) on your app's scene or root view. Pass applePayMerchantID to offer Apple Pay at checkout.

```swift
// Info.plist: SessionsBusiness = your-handle — or in code:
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
        .sessions(business: "your-handle", applePayMerchantID: "merchant.com.example.studio")
    }
}
```

A value set in code wins over the plist, and an inner .sessions(…) wins over an outer one, so one app can show different locations on different screens.

[Every option, and the sign-in, booking and purchase callbacks](docs/context.md).

## Elements

Each web embed has a matching element. Open one for its parameters and an example.

| SwiftUI | Web embed |
| --- | --- |
| [`.sessions(business:theme:applePayMerchantID:)`](docs/context.md) | [`<sessions-context>`](https://go.sessions.website/build/embeds/context) |
| [`SessionsScheduleView`](docs/schedule.md) | [`<sessions-schedule>`](https://go.sessions.website/build/embeds/schedule) |
| [`SessionsAppointmentsView`](docs/appointments.md) | [`<sessions-appointments>`](https://go.sessions.website/build/embeds/appointments) |
| [`.sessionsSheet`](docs/sheet.md) | [`<sessions-sheet>`](https://go.sessions.website/build/embeds/sheet) |
| [`SessionsProductsView`](docs/products.md) | [`<sessions-products>`](https://go.sessions.website/build/embeds/products) |
| [`.sessionsProductSheet(product:)`](docs/product-sheet.md) | [`<sessions-product-sheet>`](https://go.sessions.website/build/embeds/product-sheet) |
| [`SessionsReservationsView`](docs/reservations.md) | [`<sessions-reservations>`](https://go.sessions.website/build/embeds/reservations) |
| [`SessionsAccountView`](docs/account.md) | [`<sessions-account>`](https://go.sessions.website/build/embeds/account) |
| [`SessionsPassesView`](docs/active-products.md) | [`<sessions-active-products>`](https://go.sessions.website/build/embeds/active-products) |
| [`SessionsAccountButton`](docs/account-menu.md) | [`<sessions-account-menu>`](https://go.sessions.website/build/embeds/account-menu) |
| [`SessionsMemberCard`](docs/account-card.md) | [`<sessions-account-card>`](https://go.sessions.website/build/embeds/account-card) |

Elements bring their behaviour with them. Tapping a session opens its sheet for booking, spot picking, contracts and checkout, over your screen and without touching your app's navigation. When an action needs an account, the sign-in sheet opens on its own.

## Theming

Every element takes one of three theme sources, set on .sessions(…) for the whole app, or with .sessionsTheme(_:) on a single element.

- Business (the default): your Sessions brand, as on your Sessions page and the embeds.
- App: follow your app: your AccentColor, system backgrounds, font design and Dynamic Type.
- Custom: set the accent, background, surface and text colours, the corner style and the font in code. Text on your accent is always given an ink with enough contrast to read.

```swift
.sessions(business: "your-handle", theme: .app)        // follow your AccentColor, fonts, light/dark

SessionsProductsView()
    .sessionsTheme(.custom(accent: .teal, corners: .pill, font: .rounded))
```

## Accounts and events

People sign in with a code sent to their email, and stay signed in to your business on that device. Passkeys aren't offered, because your app, not Sessions, holds its signing identity.

If your app has its own login, hand the Kit a Sessions token with setAuthToken, the way the embeds take auth.

Callbacks tell your app when someone signs in, books or buys, the way the embeds dispatch sessions:* events.

```swift
RootView()
    .onSessionsSignIn { user in analytics.identify(user.id) }
    .onSessionsBooked { booking in showConfetti() }
    .onSessionsPurchased { purchase in log(purchase.productName) }

@Environment(\.sessionsKit) private var sessions
// sessions.user, sessions.signIn(), await sessions.signOut(),
// await sessions.setAuthToken(token), sessions.handle(url: url)
```

## UIKit

Apps not built with SwiftUI can configure the Kit once at launch and present any element as a view controller.

```swift
// UIKit: configure once at launch, then present any element.
Sessions.configure(business: "your-handle")
navigationController.pushViewController(SessionsViewController(.schedule(view: .week)), animated: true)
```

## License

Apache License 2.0: see [LICENSE](LICENSE) and [NOTICE](NOTICE). The licence covers this code, not the Sessions name or marks, and using the Kit is subject to the [Sessions terms](https://go.sessions.website/terms).

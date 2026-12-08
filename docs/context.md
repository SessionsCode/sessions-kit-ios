# `.sessions(business:theme:applePayMerchantID:)`

Names the business, and sets the theme and Apple Pay, for every Sessions element inside the view. Put it on your scene or any view; an inner one overrides an outer one.

The web element: [`<sessions-context>`](https://go.sessions.website/build/embeds/context). [Install and set up Sessions Kit for iOS](../README.md) · [This page on the web](https://go.sessions.website/build/embeds/context/ios)

## Usage

```swift
import SessionsKit

@main struct StudioApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                Tab("Schedule", systemImage: "calendar") {
                    NavigationStack { SessionsScheduleView() }
                }
                Tab("Account", systemImage: "person.crop.circle") {
                    NavigationStack { SessionsAccountView() }
                }
            }
        }
        .sessions(
            business: "your-handle",
            theme: .app,
            applePayMerchantID: "merchant.com.example.studio"
        )
        .onSessionsBooked { booking in
            print("Booked \(booking.title)")
        }
    }
}
```

## Parameters

- **`business`** (`String?`): The business’s Sessions handle, with or without `@`. Leave it out to read `SessionsBusiness` from `Info.plist`.
- **`theme`** (`SessionsTheme?`): `.business` (the default, its Sessions brand), `.app` (your AccentColor, fonts and light/dark) or `.custom(accent:background:surface:text:corners:font:)`.
- **`applePayMerchantID`** (`String?`): Your Apple Pay merchant ID, to offer Apple Pay at checkout.
- **`.onSessionsSignIn / .onSessionsBooked / .onSessionsPurchased`** (`(SessionsUser) / (SessionsBooking) / (SessionsPurchase)`): Called when someone signs in, books or buys anywhere below. The web element’s `sessions:*` events.

## In UIKit

```swift
// UIKit: once, at launch.
Sessions.configure(business: "your-handle", theme: .app)
```

## From the web element

- `business`: Set once for the app on `.sessions(business:)`, or as `SessionsBusiness` in `Info.plist`.
- `auth`: Not needed: the Kit signs people in with a code sent to their email and keeps them signed in on the device. An app with its own login hands in a token with `setAuthToken(_:)`.
- `persist`: Always on: a signed-in person stays signed in to this business on the device.

## Events

- `sessions:purchase`: `.onSessionsPurchased { purchase in … }` on any view above the element.

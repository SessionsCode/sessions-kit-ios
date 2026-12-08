# `SessionsMemberCard`

“You at <business>”: the signed-in viewer’s next place, the pass they’d use and their challenge. Draws nothing signed out.

The web element: [`<sessions-account-card>`](https://go.sessions.website/build/embeds/account-card). [Install and set up Sessions Kit for iOS](../README.md) · [This page on the web](https://go.sessions.website/build/embeds/account-card/ios)

## Usage

```swift
ScrollView {
    VStack(spacing: 16) {
        SessionsMemberCard()
        // …your own home screen
    }
}
```

## Parameters

- **`.sessionsTheme(_:)`** (`SessionsTheme`): Overrides the theme for this element: `.business`, `.app` or `.custom(…)`. Defaults to the one set on `.sessions(theme:)`.

## In UIKit

```swift
SessionsViewController(.memberCard)
```

## From the web element

- `business`: Set once for the app on `.sessions(business:)`, or as `SessionsBusiness` in `Info.plist`.
- `auth`: Not needed: the Kit signs people in with a code sent to their email and keeps them signed in on the device. An app with its own login hands in a token with `setAuthToken(_:)`.
- `schedule-url`: Not needed: links open in a sheet over your screen.
- `products-url`: Not needed: links open in a sheet over your screen.

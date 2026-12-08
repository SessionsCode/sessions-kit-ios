# `SessionsAccountView`

The viewer’s account with the business: “You at <business>”, their upcoming bookings, passes, challenges and settings, with their own Schedule (upcoming and past, searchable, with Add to calendar) and Purchases. Signed out, the business’s sign-in page.

The web element: [`<sessions-account>`](https://go.sessions.website/build/embeds/account). [Install and set up Sessions Kit for iOS](../README.md) · [This page on the web](https://go.sessions.website/build/embeds/account/ios)

## Usage

```swift
NavigationStack {
    SessionsAccountView()
}
```

Put it in a `NavigationStack`; its pages push onto it.

## Parameters

- **`.sessionsTheme(_:)`** (`SessionsTheme`): Overrides the theme for this element: `.business`, `.app` or `.custom(…)`. Defaults to the one set on `.sessions(theme:)`.

## In UIKit

```swift
SessionsViewController(.account)
```

## From the web element

- `auth`: Not needed: the Kit signs people in with a code sent to their email and keeps them signed in on the device. An app with its own login hands in a token with `setAuthToken(_:)`.

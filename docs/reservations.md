# `SessionsReservationsView`

The viewer’s upcoming bookings with the business, each opening its session. Signed out, a way to sign in.

The web element: [`<sessions-reservations>`](https://go.sessions.website/build/embeds/reservations). [Install and set up Sessions Kit for iOS](../README.md) · [This page on the web](https://go.sessions.website/build/embeds/reservations/ios)

## Usage

```swift
NavigationStack {
    SessionsReservationsView()
}
```

## Parameters

- **`.sessionsTheme(_:)`** (`SessionsTheme`): Overrides the theme for this element: `.business`, `.app` or `.custom(…)`. Defaults to the one set on `.sessions(theme:)`.

## In UIKit

```swift
SessionsViewController(.reservations)
```

## From the web element

- `auth`: Not needed: the Kit signs people in with a code sent to their email and keeps them signed in on the device. An app with its own login hands in a token with `setAuthToken(_:)`.

Not on iOS yet: `type`, `page-size`

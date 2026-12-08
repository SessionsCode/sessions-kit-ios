# `SessionsPassesView`

The viewer’s passes and memberships with the business, each opening its details. Signed out, a way to sign in.

The web element: [`<sessions-active-products>`](https://go.sessions.website/build/embeds/active-products). [Install and set up Sessions Kit for iOS](../README.md) · [This page on the web](https://go.sessions.website/build/embeds/active-products/ios)

## Usage

```swift
NavigationStack {
    SessionsPassesView()
}
```

## Parameters

- **`.sessionsTheme(_:)`** (`SessionsTheme`): Overrides the theme for this element: `.business`, `.app` or `.custom(…)`. Defaults to the one set on `.sessions(theme:)`.

## In UIKit

```swift
SessionsViewController(.passes)
```

## From the web element

- `auth`: Not needed: the Kit signs people in with a code sent to their email and keeps them signed in on the device. An app with its own login hands in a token with `setAuthToken(_:)`.

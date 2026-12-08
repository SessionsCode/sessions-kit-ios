# `SessionsProductsView`

The business’s passes, memberships, gift cards and goods. Each opens its sheet: terms, then checkout.

The web element: [`<sessions-products>`](https://go.sessions.website/build/embeds/products). [Install and set up Sessions Kit for iOS](../README.md) · [This page on the web](https://go.sessions.website/build/embeds/products/ios)

## Usage

```swift
NavigationStack {
    SessionsProductsView()
        .sessionsTheme(.custom(accent: .teal, corners: .pill))
}
```

It scrolls by itself.

## Parameters

- **`.sessionsTheme(_:)`** (`SessionsTheme`): Overrides the theme for this element: `.business`, `.app` or `.custom(…)`. Defaults to the one set on `.sessions(theme:)`.

## In UIKit

```swift
SessionsViewController(.products)
```

## From the web element

- `business`: Set once for the app on `.sessions(business:)`, or as `SessionsBusiness` in `Info.plist`.
- `auth`: Not needed: the Kit signs people in with a code sent to their email and keeps them signed in on the device. An app with its own login hands in a token with `setAuthToken(_:)`.

Not on iOS yet: `type`, `media`, `heading-style`

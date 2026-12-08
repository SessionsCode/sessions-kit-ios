# `SessionsAppointmentsView`

What the business takes appointments for. Picking one opens its availability and booking over your screen.

The web element: [`<sessions-appointments>`](https://go.sessions.website/build/embeds/appointments). [Install and set up Sessions Kit for iOS](../README.md) · [This page on the web](https://go.sessions.website/build/embeds/appointments/ios)

## Usage

```swift
NavigationStack {
    SessionsAppointmentsView()
}
```

It scrolls by itself.

## Parameters

- **`.sessionsTheme(_:)`** (`SessionsTheme`): Overrides the theme for this element: `.business`, `.app` or `.custom(…)`. Defaults to the one set on `.sessions(theme:)`.

## In UIKit

```swift
SessionsViewController(.appointments)
```

## From the web element

- `business`: Set once for the app on `.sessions(business:)`, or as `SessionsBusiness` in `Info.plist`.
- `auth`: Not needed: the Kit signs people in with a code sent to their email and keeps them signed in on the device. An app with its own login hands in a token with `setAuthToken(_:)`.

Not on iOS yet: `activity`, `length`, `services`, `view`

## Events

- `sessions:sheet-close`: The binding goes back to `nil` (or `isPresented` to `false`).

Not on iOS yet: `sessions:activities-load`, `sessions:activity-change`, `sessions:selection-change`, `sessions:booking-complete`

# `SessionsAccountButton`

For your toolbar: the viewer’s photo or initials, opening their account in a sheet. Signed out, a Sign in button.

The web element: [`<sessions-account-menu>`](https://go.sessions.website/build/embeds/account-menu). [Install and set up Sessions Kit for iOS](../README.md) · [This page on the web](https://go.sessions.website/build/embeds/account-menu/ios)

## Usage

```swift
SessionsScheduleView()
    .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
            SessionsAccountButton()
        }
    }
```

Drawn in your app’s own style, like the bar around it, so it takes no theme.

## Parameters

It takes no parameters.

## From the web element

- `business`: Set once for the app on `.sessions(business:)`, or as `SessionsBusiness` in `Info.plist`.
- `auth`: Not needed: the Kit signs people in with a code sent to their email and keeps them signed in on the device. An app with its own login hands in a token with `setAuthToken(_:)`.
- `schedule-url`: Not needed: links open in a sheet over your screen.

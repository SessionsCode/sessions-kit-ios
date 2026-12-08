# `SessionsScheduleView`

The business’s upcoming classes and events as a list, a week or a month, searchable, with every filter behind one Filter button and the sessions the viewer has booked marked in the brand colour. Tapping a session opens its sheet over your screen; your navigation never moves.

The web element: [`<sessions-schedule>`](https://go.sessions.website/build/embeds/schedule). [Install and set up Sessions Kit for iOS](../README.md) · [This page on the web](https://go.sessions.website/build/embeds/schedule/ios)

## Usage

```swift
NavigationStack {
    SessionsScheduleView(view: .week)
}
```

Put it in a `NavigationStack`, which gives it its title and filter bar. It scrolls by itself.

## Parameters

- **`view`** (`SessionsScheduleView.Layout`): `.automatic` (the viewer’s last pick, else the list), `.list`, `.week` or `.month`. A layout the viewer picks is kept on the device.
- **`location`** (`String?`): One location’s schedule, by its page slug (`downtown` in `/@handle/locations/downtown`). Nil shows every location with the switcher.
- **`.sessionsTheme(_:)`** (`SessionsTheme`): Overrides the theme for this element: `.business`, `.app` or `.custom(…)`. Defaults to the one set on `.sessions(theme:)`.

## In UIKit

```swift
navigationController.pushViewController(
    SessionsViewController(.schedule(view: .week)),
    animated: true
)
```

## From the web element

- `business`: Set once for the app on `.sessions(business:)`, or as `SessionsBusiness` in `Info.plist`.
- `auth`: Not needed: the Kit signs people in with a code sent to their email and keeps them signed in on the device. An app with its own login hands in a token with `setAuthToken(_:)`.
- `structure`: `structure="booking"` is its own element on native: the appointments element.
- `persist`: Always on: the layout the viewer picks is kept on the device.

Not on iOS yet: `week-start-time`, `week-end-time`, `show-price`

## Events

- `sessions:booking-change`: `.onSessionsBooked { booking in … }` on any view above the element, when someone books a session.

Not on iOS yet: `sessions:session-open`, `sessions:session-close`, `sessions:view-change`, `sessions:filters-change`

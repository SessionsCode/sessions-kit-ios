# `.sessionsSheet`

Opens one session — its details, booking, spot picker, contracts and checkout — or one appointment’s booking, in a sheet over your view.

The web element: [`<sessions-sheet>`](https://go.sessions.website/build/embeds/sheet). [Install and set up Sessions Kit for iOS](../README.md) · [This page on the web](https://go.sessions.website/build/embeds/sheet/ios)

## Usage

```swift
struct ClassRow: View {
    let sessionID: String
    @State private var open: String?

    var body: some View {
        Button("Book") { open = sessionID }
            .sessionsSheet(session: $open)
    }
}

// An appointment, opened on a time:
Text("Massage")
    .sessionsSheet(activity: activityID, start: tomorrowAtTen, isPresented: $booking)
```

## Parameters

- **`session`** (`Binding<String?>`): The session’s ID. The sheet is up while it holds one, and closing it sets it back to nil.
- **`activity`** (`String`): A bookable activity’s ID, for an appointment.
- **`start`** (`Date?`): A time to open on, chosen when it is still free. Its length is the service the viewer picks.
- **`isPresented`** (`Binding<Bool>`): Whether the appointment sheet is up.
- **`.sessionsTheme(_:)`** (`SessionsTheme`): Overrides the theme for this element: `.business`, `.app` or `.custom(…)`. Defaults to the one set on `.sessions(theme:)`.

## From the web element

- `business`: Set once for the app on `.sessions(business:)`, or as `SessionsBusiness` in `Info.plist`.
- `auth`: Not needed: the Kit signs people in with a code sent to their email and keeps them signed in on the device. An app with its own login hands in a token with `setAuthToken(_:)`.
- `end`: Not needed: an appointment’s length is the service the viewer picks.

## Events

- `sessions:sheet-close`: The binding goes back to `nil` (or `isPresented` to `false`).

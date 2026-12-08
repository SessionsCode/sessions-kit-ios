# `.sessionsProductSheet(product:)`

Opens one product — its price, terms and checkout — in a sheet over your view.

The web element: [`<sessions-product-sheet>`](https://go.sessions.website/build/embeds/product-sheet). [Install and set up Sessions Kit for iOS](../README.md) · [This page on the web](https://go.sessions.website/build/embeds/product-sheet/ios)

## Usage

```swift
@State private var product: String?

Button("Buy a 10-class pass") { product = passID }
    .sessionsProductSheet(product: $product)
```

## Parameters

- **`product`** (`Binding<String?>`): The product’s ID. The sheet is up while it holds one, and closing it sets it back to nil.
- **`.sessionsTheme(_:)`** (`SessionsTheme`): Overrides the theme for this element: `.business`, `.app` or `.custom(…)`. Defaults to the one set on `.sessions(theme:)`.

## From the web element

- `business`: Set once for the app on `.sessions(business:)`, or as `SessionsBusiness` in `Info.plist`.
- `auth`: Not needed: the Kit signs people in with a code sent to their email and keeps them signed in on the device. An app with its own login hands in a token with `setAuthToken(_:)`.
- `step`: Always `product`: the sheet opens on the product, and Buy leads into checkout. Opening straight on checkout isn’t in the Kit yet.

## Events

- `sessions:sheet-close`: The binding goes back to `nil` (or `isPresented` to `false`).

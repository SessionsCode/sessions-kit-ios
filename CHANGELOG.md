# @sessions/kit

## 0.1.2

### Patch Changes

- In the business's theme, pages draw their headings in the brand's own heading font when the brand has one (a theme that sets its own font keeps it on every heading), the product sheet's top bar no longer lets scrolled text show through around the close button, and checkout lists a credit you already hold above Pay with card. The Android Kit now depends on `org.brotli:dec` to read the brand's WOFF2 fonts.

- The product sheet's guide page now says what became of the web's `step` attribute: the sheet always opens on the product, as `step="product"` does, and Buy leads into checkout.

## 0.1.1

### Patch Changes

- Each repository now includes the full guide: a README covering install, setup, theming, accounts and events, and a page for every element with its example, parameters, and how the web element's attributes and events carry over.

## 0.1.0

### Minor Changes

- First release: one SwiftUI and one Jetpack Compose element per web embed (schedule, appointments, session and product sheets, products, account, account menu and card, reservations, passes), configured once with `.sessions(business:)` or `SessionsProvider`, themed from the business's brand, the host app or custom values, with sign-in by emailed code and sign-in, booking and purchase callbacks.

import SwiftUI
#if canImport(UIKit)
import SessionsBuyer
import SessionsDesignSystem
#endif

/// The viewer, sized for a toolbar: their photo once they're signed in,
/// which opens their account with the business in a sheet; signed out,
/// "Sign in", which opens the sign-in. `<sessions-account-menu>` on the web.
///
/// ```swift
/// .toolbar {
///     ToolbarItem(placement: .topBarTrailing) { SessionsAccountButton() }
/// }
/// ```
public struct SessionsAccountButton: View {
    /// For the business of the enclosing `.sessions(…)` (or the Info.plist).
    public init() {}

    public var body: some View {
        #if canImport(UIKit)
        KitAccountButton().kitScope()
        #endif
    }
}

#if canImport(UIKit)
private struct KitAccountButton: View {
    @Environment(BuyerHost.self) private var session
    @Environment(\.brandTheme) private var brand
    @State private var showingAccount = false

    var body: some View {
        Group {
            switch session.phase {
            case .launching:
                // The keychain read: the photo's place, held.
                Avatar(name: "", url: nil, size: 30)
                    .skeleton()
            case .anonymous:
                Button(L10n.string("accountButton.signIn")) {
                    session.requestSignIn(.browse)
                }
            case .signedIn(let user):
                Button {
                    showingAccount = true
                } label: {
                    Avatar(name: user.name ?? user.email, url: user.photoURL, thumbHash: user.photoThumbHash, size: 30)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.string("accountButton.account"))
            }
        }
        .sheet(isPresented: $showingAccount) {
            NavigationStack {
                BuyerAccountView(showsUpcoming: true)
                    .toolbar { SessionsCloseToolbarItem { showingAccount = false } }
            }
            .presentationBackground(brand.surfaceSecondaryBackground)
        }
        // Signed out from inside the sheet: it has nothing left to show.
        .onChange(of: session.isSignedIn) { _, signedIn in
            if !signedIn { showingAccount = false }
        }
    }
}
#endif

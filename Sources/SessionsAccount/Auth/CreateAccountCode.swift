import Foundation
import SessionsAuth
import SessionsDesignSystem
import SessionsVerticals

extension AuthClient {
    /// Sends the code a confirmation's "Create account" asks for, to the
    /// address a guest just checked out with, before the sign-in sheet opens
    /// on its code step. A name goes only when the guest gave one: the server
    /// names a new account after the address, and an address that already has
    /// an account gets a sign-in code instead. Answers what the sheet opens
    /// on (`SignInAccountStart`), with the reason when the code didn't go.
    ///
    /// Each app's `VerticalsHost(sendCreateAccountCode:)` is this.
    public func sendCreateAccountCode(email: String, name: String?) async -> SignInAccountStart {
        let email = email.trimmingCharacters(in: .whitespaces)
        let name = name?.nilIfBlank
        do {
            let errors = try await createAccount(email: email, name: name ?? "")
            return SignInAccountStart(email: email, name: name, error: errors.first?.message)
        } catch {
            return SignInAccountStart(email: email, name: name, error: error.sessionsFriendlyMessage)
        }
    }
}

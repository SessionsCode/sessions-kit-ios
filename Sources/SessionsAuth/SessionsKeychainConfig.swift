import Foundation

/// Shared keychain configuration for Sessions iOS apps.
///
/// Both the Business and Go apps read/write the current `AuthSession` into
/// the same keychain access group so that signing into one app propagates to
/// the other. For the shared group to be reachable, each app must:
///
/// 1. List `$(AppIdentifierPrefix)website.sessions.shared$(SESSIONS_DEBUG_GROUP_SUFFIX)`
///    under the `keychain-access-groups` entitlement in the app's
///    `.entitlements` file.
/// 2. Be signed under the Apple Team ID that prefixes ``sharedAccessGroup``.
///
/// Construct ``TokenStore`` with these values instead of passing strings
/// manually so the service name and access group stay in sync across apps.
public enum SessionsKeychainConfig {
    /// `kSecAttrService` value for the Sessions auth token. Identical across
    /// all Sessions apps — combined with ``sharedAccessGroup`` this lets any
    /// Sessions app see tokens written by any other.
    public static let sharedService = "website.sessions.auth"

    /// Full keychain access group (team-prefixed) shared between Sessions
    /// Business and Sessions Go. The prefix `G8U72MPU96` is the Apple
    /// Developer Team ID the apps are signed under; if the team id ever
    /// changes, update this string alongside `DEVELOPMENT_TEAM` in each
    /// Xcode project and `TEAMID.*` prefixes in the AASA file.
    ///
    /// A development build (Debug) installs beside the store app under its
    /// own `.dev` bundle id, and keeps its own sign-in: its group is
    /// `website.sessions.shared.dev`, so signing a dev build into a preview
    /// sandbox never signs the store apps out. The entitlements name it with
    /// `$(SESSIONS_DEBUG_GROUP_SUFFIX)`, which the Debug configuration sets as
    /// it sets `DEBUG`: unlike the id suffix, a white-label simulator build
    /// never clears it.
    #if DEBUG
    public static let sharedAccessGroup = "G8U72MPU96.website.sessions.shared.dev"
    #else
    public static let sharedAccessGroup = "G8U72MPU96.website.sessions.shared"
    #endif
}

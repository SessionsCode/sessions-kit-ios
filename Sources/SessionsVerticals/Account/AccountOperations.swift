import Foundation
import SessionsGraphQL
import SessionsModels

// Documents for the buyer account settings, read from the web's own:
// `AccountSettingsPage`, `AccountSessionsPage`, `ConnectedAppsSection`,
// `AccountExportSheet` and `EmailMarketingConsentSection`.

/// `PersonName`'s parts, as the account settings read them.
struct AccountPersonNameData: Decodable, Sendable, Hashable {
    let full: String?
    let first: String?
    let last: String?
    /// The explicit first / last name, or null when it is derived from `full`.
    /// Only the profile documents select them.
    var firstOverride: String? = nil
    var lastOverride: String? = nil
}

/// One stored metadata field (`MetadataEntry`): its key and values.
struct AccountMetadataEntryData: Decodable, Sendable, Hashable {
    let name: String
    let values: [String]
}

struct AccountImageData: Decodable, Sendable, Hashable {
    let id: ID?
    let url: String?
    let thumbhash: String?
}

/// The settings page: the profile, the passkeys, and the businesses whose
/// marketing email the viewer can opt in or out of.
struct AccountProfileQuery: CachedGraphQLOperation {
    static let operationName = "NativeAccountProfile"
    static let document = """
    query NativeAccountProfile {
      me {
        user {
          id
          name { full first last firstOverride lastOverride }
          locale
          pronouns
          gender
          email
          phone
          avatar { id url(width: 288, height: 288) thumbhash }
          metadata { name values }
        }
        passkeys { id name deviceLabel deviceKind createdAt }
        calendar { url googleUrl }
        participatingBusinesses {
          id
          name
          brand { icon { url thumbhash } }
          emailMarketing { collecting descriptor mailingAddress }
          viewerEmailMarketingConsent
          viewerEmailMarketingConsentWithdrawal
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {}

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            struct User: Decodable, Sendable {
                let id: ID
                let name: AccountPersonNameData
                let locale: String?
                let pronouns: String?
                let gender: String?
                let email: String?
                let phone: String?
                let avatar: AccountImageData?
                let metadata: [AccountMetadataEntryData]?
            }
            struct Calendar: Decodable, Sendable {
                let url: String
                let googleUrl: String
            }
            struct Business: Decodable, Sendable {
                struct Brand: Decodable, Sendable {
                    let icon: AccountImageData?
                }
                struct EmailMarketing: Decodable, Sendable {
                    let collecting: Bool
                    let descriptor: String?
                    let mailingAddress: String?
                }
                let id: ID
                let name: String
                let brand: Brand?
                let emailMarketing: EmailMarketing?
                /// `granted` or `withdrawn`, or nil when never asked.
                let viewerEmailMarketingConsent: String?
                /// `emailUnsubscribe` when the toggle is off because of the
                /// viewer's own unsubscribe from one of the business's emails.
                let viewerEmailMarketingConsentWithdrawal: String?
            }
            let user: User
            let passkeys: [PasskeyData]
            let calendar: Calendar
            let participatingBusinesses: [Business]
        }
        let me: Me?
    }

    let variables = Variables()
}

struct PasskeyData: Decodable, Sendable, Hashable {
    let id: ID
    let name: String?
    let deviceLabel: String?
    let deviceKind: String?
    let createdAt: DateTime
}

struct UpdateMeMutation: GraphQLOperation {
    static let operationName = "NativeUpdateMe"
    static let document = """
    mutation NativeUpdateMe(
      $name: String
      $firstName: String
      $lastName: String
      $pronouns: String
      $gender: String
      $avatar: EntityRef
      $locale: Locale
      $phone: String
      $metadata: [MetadataValueInput!]
    ) {
      updateMe(
        name: $name
        firstName: $firstName
        lastName: $lastName
        pronouns: $pronouns
        gender: $gender
        avatar: $avatar
        locale: $locale
        phone: $phone
        metadata: $metadata
      ) {
        user {
          id
          name { full first last firstOverride lastOverride }
          locale
          pronouns
          gender
          phone
          avatar { id url(width: 288, height: 288) thumbhash }
          metadata { name values }
        }
        errors { field message }
      }
    }
    """

    /// Every field is optional, and an unset one is left out of the request,
    /// so a save sends only what changed. An empty string clears a field:
    /// `phone` removes the number, and `firstName` / `lastName` drop the
    /// override so the server derives it from `name` again.
    struct Variables: Encodable, Sendable {
        var name: String?
        var firstName: String?
        var lastName: String?
        var pronouns: String?
        var gender: String?
        var avatar: EntityRef?
        var locale: String?
        var phone: String?
        var metadata: [MetadataValueInput]?

        var isEmpty: Bool {
            name == nil && firstName == nil && lastName == nil && pronouns == nil && gender == nil
                && avatar == nil && locale == nil && phone == nil && metadata == nil
        }
    }

    /// `MetadataValueInput`: `values` replaces what is stored under `name`;
    /// an empty list deletes the key. `translations` is left out, which keeps
    /// any stored translations as they are.
    struct MetadataValueInput: Encodable, Sendable, Equatable {
        let name: String
        let values: [String]
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct User: Decodable, Sendable {
                let id: ID
                let name: AccountPersonNameData
                let locale: String?
                let pronouns: String?
                let gender: String?
                let phone: String?
                let avatar: AccountImageData?
                let metadata: [AccountMetadataEntryData]?
            }
            let user: User?
            let errors: [OperationErrorData]
        }
        let updateMe: Payload
    }

    let variables: Variables
}

struct RequestEmailChangeMutation: GraphQLOperation {
    static let operationName = "NativeRequestEmailChange"
    static let document = """
    mutation NativeRequestEmailChange($email: String!) {
      requestEmailChange(email: $email) {
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable { let email: String }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable { let errors: [OperationErrorData] }
        let requestEmailChange: Payload
    }
    let variables: Variables
}

struct ConfirmEmailChangeMutation: GraphQLOperation {
    static let operationName = "NativeConfirmEmailChange"
    static let document = """
    mutation NativeConfirmEmailChange($email: String!, $code: String!) {
      confirmEmailChange(email: $email, code: $code) {
        user { id email }
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable {
        let email: String
        let code: String
    }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct User: Decodable, Sendable {
                let id: ID
                let email: String?
            }
            let user: User?
            let errors: [OperationErrorData]
        }
        let confirmEmailChange: Payload
    }
    let variables: Variables
}

// MARK: - Passkeys

/// The WebAuthn creation options, as a JSON string, for a new passkey on the
/// signed-in account.
struct StartPasskeyCreateMutation: GraphQLOperation {
    static let operationName = "NativeStartPasskeyCreate"
    static let document = """
    mutation NativeStartPasskeyCreate {
      startPasskeyCreate {
        options
        errors { message }
      }
    }
    """
    struct Variables: Encodable, Sendable {}
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Error: Decodable, Sendable { let message: String }
            let options: String?
            let errors: [Error]
        }
        let startPasskeyCreate: Payload
    }
    let variables = Variables()
}

struct FinishPasskeyCreateMutation: GraphQLOperation {
    static let operationName = "NativeFinishPasskeyCreate"
    static let document = """
    mutation NativeFinishPasskeyCreate($credential: String!, $name: String) {
      finishPasskeyCreate(credential: $credential, name: $name) {
        passkey { id name deviceLabel deviceKind createdAt }
        errors { message }
      }
    }
    """
    struct Variables: Encodable, Sendable {
        let credential: String
        let name: String?
    }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Error: Decodable, Sendable { let message: String }
            let passkey: PasskeyData?
            let errors: [Error]
        }
        let finishPasskeyCreate: Payload
    }
    let variables: Variables
}

struct UpdatePasskeyMutation: GraphQLOperation {
    static let operationName = "NativeUpdatePasskey"
    static let document = """
    mutation NativeUpdatePasskey($id: ID!, $name: String!) {
      updatePasskey(id: $id, name: $name) {
        passkey { id name deviceLabel deviceKind createdAt }
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable {
        let id: ID
        let name: String
    }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let passkey: PasskeyData?
            let errors: [OperationErrorData]
        }
        let updatePasskey: Payload
    }
    let variables: Variables
}

struct DeletePasskeyMutation: GraphQLOperation {
    static let operationName = "NativeDeletePasskey"
    static let document = """
    mutation NativeDeletePasskey($id: ID!) {
      deletePasskey(id: $id) {
        errors { message }
      }
    }
    """
    struct Variables: Encodable, Sendable { let id: ID }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Error: Decodable, Sendable { let message: String }
            let errors: [Error]
        }
        let deletePasskey: Payload
    }
    let variables: Variables
}

// MARK: - Preferences

struct AccountEmailMarketingConsentMutation: GraphQLOperation {
    static let operationName = "NativeSetMyEmailMarketingConsent"
    static let document = """
    mutation NativeSetMyEmailMarketingConsent(
      $business: EntityRef!
      $action: EmailMarketingConsentAction!
    ) {
      setMyEmailMarketingConsent(business: $business, action: $action) {
        business { id viewerEmailMarketingConsent }
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable {
        let business: EntityRef
        /// `grant` or `withdraw`.
        let action: String
    }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Business: Decodable, Sendable {
                let id: ID
                /// `granted` or `withdrawn`, or nil when never asked.
                let viewerEmailMarketingConsent: String?
            }
            let business: Business?
            let errors: [OperationErrorData]
        }
        let setMyEmailMarketingConsent: Payload
    }
    let variables: Variables
}

/// Text-message session reminders from one business, to the number given.
struct SetMySmsReminderConsentMutation: GraphQLOperation {
    static let operationName = "NativeSetMySmsReminderConsent"
    static let document = """
    mutation NativeSetMySmsReminderConsent(
      $business: EntityRef!
      $phone: String
      $consent: Boolean!
    ) {
      setMySmsReminderConsent(business: $business, phone: $phone, consent: $consent) {
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable {
        let business: EntityRef
        let phone: String?
        let consent: Bool
    }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable { let errors: [OperationErrorData] }
        let setMySmsReminderConsent: Payload
    }
    let variables: Variables
}

struct ResetCalendarFeedMutation: GraphQLOperation {
    static let operationName = "NativeResetCalendarFeed"
    static let document = """
    mutation NativeResetCalendarFeed {
      resetCalendarFeed {
        calendar { url googleUrl }
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable {}
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Calendar: Decodable, Sendable {
                let url: String
                let googleUrl: String
            }
            let calendar: Calendar?
            let errors: [OperationErrorData]
        }
        let resetCalendarFeed: Payload
    }
    let variables = Variables()
}

// MARK: - Signed-in sessions

struct AccountSignInsQuery: GraphQLOperation {
    static let operationName = "NativeAccountSignIns"
    static let document = """
    query NativeAccountSignIns {
      me {
        sessions {
          id deviceLabel ipAddress createdAt lastUsedAt current
          business { name brand { icon { url(width: 48, height: 48) thumbhash } } }
        }
      }
    }
    """
    struct Variables: Encodable, Sendable {}
    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            let sessions: [UserSessionData]
        }
        let me: Me?
    }
    let variables = Variables()
}

struct UserSessionData: Decodable, Sendable, Hashable, Identifiable {
    let id: ID
    let deviceLabel: String?
    let ipAddress: String?
    /// The business whose website an embed sign-in is on, if it is one.
    let business: SignInBusiness?

    struct SignInBusiness: Decodable, Sendable, Hashable {
        struct Brand: Decodable, Sendable, Hashable {
            struct Icon: Decodable, Sendable, Hashable {
                let url: String
                let thumbhash: String?
            }
            let icon: Icon?
        }
        let name: String
        let brand: Brand?
    }
    let createdAt: DateTime
    let lastUsedAt: DateTime
    let current: Bool
}

struct RevokeSessionMutation: GraphQLOperation {
    static let operationName = "NativeRevokeSession"
    static let document = """
    mutation NativeRevokeSession($session: ID!) {
      revokeSession(session: $session) {
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable { let session: ID }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable { let errors: [OperationErrorData] }
        let revokeSession: Payload
    }
    let variables: Variables
}

struct RevokeOtherSessionsMutation: GraphQLOperation {
    static let operationName = "NativeRevokeOtherSessions"
    static let document = """
    mutation NativeRevokeOtherSessions {
      revokeOtherSessions {
        revokedCount
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable {}
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let revokedCount: Int
            let errors: [OperationErrorData]
        }
        let revokeOtherSessions: Payload
    }
    let variables = Variables()
}

// MARK: - Connected apps

struct AccountConnectedAppsQuery: GraphQLOperation {
    static let operationName = "NativeAccountConnectedApps"
    static let document = """
    query NativeAccountConnectedApps {
      me {
        oauthGrants {
          id
          app { name logoUrl homepageUrl description }
          scopes
          createdAt
          lastUsedAt
        }
      }
    }
    """
    struct Variables: Encodable, Sendable {}
    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            let oauthGrants: [OAuthGrantData]
        }
        let me: Me?
    }
    let variables = Variables()
}

struct OAuthGrantData: Decodable, Sendable, Hashable, Identifiable {
    struct App: Decodable, Sendable, Hashable {
        let name: String
        let logoUrl: String?
        let homepageUrl: String?
        let description: String?
    }
    let id: ID
    let app: App
    let scopes: [String]
    let createdAt: DateTime
    let lastUsedAt: DateTime?
}

struct RevokeAccountOAuthGrantMutation: GraphQLOperation {
    static let operationName = "NativeRevokeAccountOAuthGrant"
    static let document = """
    mutation NativeRevokeAccountOAuthGrant($id: ID!) {
      revokeOAuthGrant(id: $id) {
        revokedGrantId
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable { let id: ID }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let revokedGrantId: ID?
            let errors: [OperationErrorData]
        }
        let revokeOAuthGrant: Payload
    }
    let variables: Variables
}

// MARK: - Export

struct GenerateAccountExportMutation: GraphQLOperation {
    static let operationName = "NativeGenerateAccountExport"
    static let document = """
    mutation NativeGenerateAccountExport {
      generateAccountExport {
        export { id type rowCount url }
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable {}
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Export: Decodable, Sendable {
                let id: ID
                let type: String
                let rowCount: Int
                let url: String
            }
            let export: Export?
            let errors: [OperationErrorData]
        }
        let generateAccountExport: Payload
    }
    let variables = Variables()
}

import Foundation
import SessionsGraphQL
import SessionsModels

// Documents for the family section of the account settings and the invite a
// co-guardian accepts, read from the web's `AccountSettingsPage` (its
// `me.families`), `FamilyMemberSheet` and `AccountFamilyInvitePage`.

/// The parental-consent notice version the server expects (its
/// `COPPA_NOTICE_VERSION`). A mismatched one is refused.
let childDataConsentNoticeVersion = "2026-06-29"

struct AccountFamiliesQuery: GraphQLOperation {
    static let operationName = "NativeAccountFamilies"
    static let document = """
    query NativeAccountFamilies {
      me {
        features
        user { id name { full } }
        families {
          id
          name
          members {
            id
            role
            dateOfBirth
            age
            canGraduate
            dataConsent { status confirmedAt }
            user {
              id
              name { full }
              email
              avatar { id url thumbhash }
            }
            healthProfile { id allergies medicalConditions medications dietaryRestrictions notes }
            consents { id type granted }
            emergencyContacts { id name phone relationship isPrimary }
          }
          pendingInvites { id email role status }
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
            }
            let features: [String]
            let user: User
            let families: [FamilyData]
        }
        let me: Me?
    }

    let variables = Variables()
}

struct FamilyData: Decodable, Sendable, Hashable {
    struct Member: Decodable, Sendable, Hashable {
        struct DataConsent: Decodable, Sendable, Hashable {
            let status: String
            let confirmedAt: DateTime?
        }
        struct User: Decodable, Sendable, Hashable {
            let id: ID
            let name: AccountPersonNameData
            let email: String?
            let avatar: AccountImageData?
        }
        struct HealthProfile: Decodable, Sendable, Hashable {
            let id: ID
            let allergies: String?
            let medicalConditions: String?
            let medications: String?
            let dietaryRestrictions: String?
            let notes: String?
        }
        struct Consent: Decodable, Sendable, Hashable {
            let id: ID
            let type: String
            let granted: Bool
        }
        struct EmergencyContact: Decodable, Sendable, Hashable {
            let id: ID
            let name: String
            let phone: String
            let relationship: String?
            let isPrimary: Bool?
        }
        let id: ID
        let role: String
        let dateOfBirth: String?
        let age: Int?
        let canGraduate: Bool
        let dataConsent: DataConsent?
        let user: User
        let healthProfile: HealthProfile?
        let consents: [Consent]
        let emergencyContacts: [EmergencyContact]
    }
    struct Invite: Decodable, Sendable, Hashable {
        let id: ID
        let email: String
        let role: String
        let status: String
    }
    let id: ID
    let name: String?
    let members: [Member]
    let pendingInvites: [Invite]
}

// MARK: - Inputs

struct ChildDataConsentInput: Encodable, Sendable {
    let attestation: Bool
    let noticeVersion: String

    static let attested = ChildDataConsentInput(attestation: true, noticeVersion: childDataConsentNoticeVersion)
}

/// Every field is sent, `null` included: the input replaces the whole profile.
struct HealthProfileInput: Encodable, Sendable {
    let allergies: String?
    let medicalConditions: String?
    let medications: String?
    let dietaryRestrictions: String?
    let notes: String?

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(allergies, forKey: .allergies)
        try container.encode(medicalConditions, forKey: .medicalConditions)
        try container.encode(medications, forKey: .medications)
        try container.encode(dietaryRestrictions, forKey: .dietaryRestrictions)
        try container.encode(notes, forKey: .notes)
    }

    private enum CodingKeys: String, CodingKey {
        case allergies, medicalConditions, medications, dietaryRestrictions, notes
    }
}

struct ConsentInput: Encodable, Sendable {
    let type: String
    let granted: Bool
}

struct EmergencyContactInput: Encodable, Sendable {
    /// Omitted for a new contact; `addChild` refuses one that carries an id.
    let id: ID?
    let name: String
    let phone: String
}

// MARK: - Mutations

struct CreateFamilyMutation: GraphQLOperation {
    static let operationName = "NativeCreateFamily"
    static let document = """
    mutation NativeCreateFamily($name: String) {
      createFamily(name: $name) {
        family { id }
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable { let name: String? }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Family: Decodable, Sendable { let id: ID }
            let family: Family?
            let errors: [OperationErrorData]
        }
        let createFamily: Payload
    }
    let variables: Variables
}

struct AddChildMutation: GraphQLOperation {
    static let operationName = "NativeAddChild"
    static let document = """
    mutation NativeAddChild(
      $family: EntityRef!
      $name: String!
      $dateOfBirth: String!
      $consent: ChildDataConsentInput!
      $healthProfile: HealthProfileInput
      $consents: [ConsentInput!]
      $emergencyContacts: [EmergencyContactInput!]
    ) {
      addChild(
        family: $family
        name: $name
        dateOfBirth: $dateOfBirth
        consent: $consent
        healthProfile: $healthProfile
        consents: $consents
        emergencyContacts: $emergencyContacts
      ) {
        member { id }
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable {
        let family: EntityRef
        let name: String
        let dateOfBirth: String
        let consent: ChildDataConsentInput
        let healthProfile: HealthProfileInput?
        let consents: [ConsentInput]
        let emergencyContacts: [EmergencyContactInput]
    }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Member: Decodable, Sendable { let id: ID }
            let member: Member?
            let errors: [OperationErrorData]
        }
        let addChild: Payload
    }
    let variables: Variables
}

struct UpdateFamilyMemberMutation: GraphQLOperation {
    static let operationName = "NativeUpdateFamilyMember"
    static let document = """
    mutation NativeUpdateFamilyMember(
      $member: EntityRef!
      $name: String
      $dateOfBirth: String
      $healthProfile: HealthProfileInput
      $consents: [ConsentInput!]
      $emergencyContacts: [EmergencyContactInput!]
    ) {
      updateFamilyMember(
        member: $member
        name: $name
        dateOfBirth: $dateOfBirth
        healthProfile: $healthProfile
        consents: $consents
        emergencyContacts: $emergencyContacts
      ) {
        member { id }
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable {
        let member: EntityRef
        let name: String?
        let dateOfBirth: String?
        let healthProfile: HealthProfileInput?
        let consents: [ConsentInput]
        let emergencyContacts: [EmergencyContactInput]
    }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Member: Decodable, Sendable { let id: ID }
            let member: Member?
            let errors: [OperationErrorData]
        }
        let updateFamilyMember: Payload
    }
    let variables: Variables
}

struct RemoveFamilyMemberMutation: GraphQLOperation {
    static let operationName = "NativeRemoveFamilyMember"
    static let document = """
    mutation NativeRemoveFamilyMember($member: EntityRef!) {
      removeFamilyMember(member: $member) {
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable { let member: EntityRef }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable { let errors: [OperationErrorData] }
        let removeFamilyMember: Payload
    }
    let variables: Variables
}

struct InviteGuardianMutation: GraphQLOperation {
    static let operationName = "NativeInviteGuardian"
    static let document = """
    mutation NativeInviteGuardian($family: EntityRef!, $email: String!, $role: FamilyRole!) {
      inviteGuardian(family: $family, email: $email, role: $role) {
        invite { id email role status }
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable {
        let family: EntityRef
        let email: String
        let role: String
    }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let invite: FamilyData.Invite?
            let errors: [OperationErrorData]
        }
        let inviteGuardian: Payload
    }
    let variables: Variables
}

struct RevokeFamilyInviteMutation: GraphQLOperation {
    static let operationName = "NativeRevokeFamilyInvite"
    static let document = """
    mutation NativeRevokeFamilyInvite($invite: EntityRef!) {
      revokeFamilyInvite(invite: $invite) {
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable { let invite: EntityRef }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable { let errors: [OperationErrorData] }
        let revokeFamilyInvite: Payload
    }
    let variables: Variables
}

struct GiveChildDataConsentMutation: GraphQLOperation {
    static let operationName = "NativeGiveChildDataConsent"
    static let document = """
    mutation NativeGiveChildDataConsent($member: EntityRef!, $consent: ChildDataConsentInput!) {
      giveChildDataConsent(member: $member, consent: $consent) {
        member { id }
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable {
        let member: EntityRef
        let consent: ChildDataConsentInput
    }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable { let errors: [OperationErrorData] }
        let giveChildDataConsent: Payload
    }
    let variables: Variables
}

struct ResendChildDataConsentMutation: GraphQLOperation {
    static let operationName = "NativeResendChildDataConsent"
    static let document = """
    mutation NativeResendChildDataConsent($member: EntityRef!) {
      resendChildDataConsent(member: $member) {
        member { id }
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable { let member: EntityRef }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable { let errors: [OperationErrorData] }
        let resendChildDataConsent: Payload
    }
    let variables: Variables
}

struct GraduateTeenMutation: GraphQLOperation {
    static let operationName = "NativeGraduateTeen"
    static let document = """
    mutation NativeGraduateTeen($member: EntityRef!, $email: String!) {
      graduateTeen(member: $member, email: $email) {
        member { id }
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable {
        let member: EntityRef
        let email: String
    }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable { let errors: [OperationErrorData] }
        let graduateTeen: Payload
    }
    let variables: Variables
}

// MARK: - Accepting an invite

struct FamilyInvitePreviewQuery: GraphQLOperation {
    static let operationName = "NativeFamilyInvitePreview"
    static let document = """
    query NativeFamilyInvitePreview($token: String!) {
      familyInvite(token: $token) {
        id
        email
        role
        status
        familyName
        invitedBy {
          id
          name { full }
          avatar { id url thumbhash }
        }
        expiresAt
      }
    }
    """
    struct Variables: Encodable, Sendable { let token: String }
    struct Data: Decodable, Sendable {
        struct Invite: Decodable, Sendable {
            struct Inviter: Decodable, Sendable {
                let id: ID
                let name: AccountPersonNameData
                let avatar: AccountImageData?
            }
            let id: ID
            let email: String
            let role: String
            let status: String
            let familyName: String?
            let invitedBy: Inviter?
            let expiresAt: DateTime?
        }
        let familyInvite: Invite?
    }
    let variables: Variables
}

struct AcceptFamilyInviteMutation: GraphQLOperation {
    static let operationName = "NativeAcceptFamilyInvite"
    static let document = """
    mutation NativeAcceptFamilyInvite($token: String!) {
      acceptFamilyInvite(token: $token) {
        family { id }
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable { let token: String }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Family: Decodable, Sendable { let id: ID }
            let family: Family?
            let errors: [OperationErrorData]
        }
        let acceptFamilyInvite: Payload
    }
    let variables: Variables
}

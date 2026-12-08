import Foundation
import SessionsGraphQL
import SessionsModels

// Availability alerts on a session that can't be booked: the web's
// availability-alert documents, under their own names,
// plus one read of the session that says whether to offer one.

/// `AvailabilityAlertFields`.
struct AvailabilityAlertData: Decodable, Sendable, Hashable {
    struct Business: Decodable, Sendable, Hashable { let id: ID; let handle: String?; let name: String }
    struct Window: Decodable, Sendable, Hashable { let from: Int?; let until: Int? }
    struct Activity: Decodable, Sendable, Hashable { let id: ID; let name: String; let structure: String? }
    let id: ID
    let kind: String
    let status: String
    let channels: [String]
    let smsPhone: String?
    let business: Business
    let daysOfWeek: [String]
    let timeOfDay: Window?
    let activity: Activity?
    let staffMember: AlertStaffData?
}

struct AlertStaffData: Decodable, Sendable, Hashable {
    struct Name: Decodable, Sendable, Hashable { let full: String }
    struct Image: Decodable, Sendable, Hashable { let url: String?; let thumbhash: String? }
    let id: ID
    let name: Name
    let profileImage: Image?
}

private let alertFields = """
fragment AvailabilityAlertFields on AvailabilityAlert {
  id
  kind
  status
  channels
  smsPhone
  business {
    id
    handle
    name
  }
  daysOfWeek
  timeOfDay {
    from
    until
  }
  activity {
    id
    name
    structure
  }
  staffMember {
    id
    name {
      full
    }
    profileImage {
      url
      thumbhash
    }
  }
  lastNotifiedAt
  createdAt
}
"""

/// Whether the session can take an alert, and what the sheet needs to set one.
struct SessionAvailabilityAlertQuery: GraphQLOperation {
    static let operationName = "SessionAvailabilityAlert"
    static let document = """
    query SessionAvailabilityAlert($session: ID!) {
      session(id: $session) {
        id
        startAt
        availability
        registration {
          status
        }
        myBooking {
          id
        }
        myWaitlistBooking {
          id
        }
        staff {
          staffMember {
            id
            name {
              full
            }
            profileImage {
              url
              thumbhash
            }
          }
        }
        activity {
          id
          name
          business {
            id
            name
          }
          registration {
            status
            scope
          }
          staff {
            staffMember {
              id
              name {
                full
              }
              profileImage {
                url
                thumbhash
              }
            }
          }
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let session: ID
    }

    struct Data: Decodable, Sendable {
        struct Session: Decodable, Sendable {
            struct Registration: Decodable, Sendable { let status: String? }
            struct Ref: Decodable, Sendable { let id: ID }
            struct Assignment: Decodable, Sendable { let staffMember: AlertStaffData }
            struct Activity: Decodable, Sendable {
                struct Business: Decodable, Sendable { let id: ID; let name: String }
                struct Registration: Decodable, Sendable { let status: String?; let scope: String? }
                let id: ID
                let name: String
                let business: Business?
                let registration: Registration
                let staff: [Assignment]
            }
            let id: ID
            let startAt: DateTime?
            let availability: String?
            let registration: Registration
            let myBooking: Ref?
            let myWaitlistBooking: Ref?
            let staff: [Assignment]
            let activity: Activity?
        }
        let session: Session?
    }

    let variables: Variables
}

/// The viewer's alerts on the activity, and where they can be reached — and,
/// for an alert opened from the account's list, who leads the activity (the
/// "With" picker). An alert that follows a staff member everywhere has no
/// activity: its channels are the business's.
struct AvailabilityAlertSheetQuery: GraphQLOperation {
    static let operationName = "NativeAvailabilityAlertSheet"
    static let document = """
    query NativeAvailabilityAlertSheet(
      $activity: EntityRef
      $business: EntityRef
      $activityId: ID!
      $hasActivity: Boolean!
      $withStaff: Boolean!
    ) {
      activity(id: $activityId) @include(if: $hasActivity) {
        id
        staff @include(if: $withStaff) {
          staffMember {
            id
            name {
              full
            }
            profileImage {
              url
              thumbhash
            }
          }
        }
      }
      me {
        user {
          id
          email
          phone
        }
        availabilityAlerts(activity: $activity) {
          ...AvailabilityAlertFields
        }
        availabilityAlertChannels(activity: $activity, business: $business)
      }
    }

    \(alertFields)
    """

    struct Variables: Encodable, Sendable {
        let activity: EntityRef?
        let business: EntityRef?
        let activityId: ID
        let hasActivity: Bool
        let withStaff: Bool

        init(activity: ID?, business: ID? = nil, withStaff: Bool = false) {
            self.activity = activity.map { EntityRef(id: $0) }
            self.business = business.map { EntityRef(id: $0) }
            // Skipped by `@include` without one; the variable still needs a value.
            activityId = activity ?? ID("")
            hasActivity = activity != nil
            self.withStaff = withStaff && activity != nil
        }
    }

    struct Data: Decodable, Sendable {
        struct Activity: Decodable, Sendable {
            struct Assignment: Decodable, Sendable { let staffMember: AlertStaffData }
            let id: ID
            let staff: [Assignment]?
        }
        struct Me: Decodable, Sendable {
            struct User: Decodable, Sendable { let id: ID; let email: String?; let phone: String? }
            let user: User
            let availabilityAlerts: [AvailabilityAlertData]
            let availabilityAlertChannels: [String]
        }
        let activity: Activity?
        let me: Me?
    }

    let variables: Variables
}

struct TimeOfDayRangeInput: Encodable, Sendable, Hashable {
    let from: Int?
    let until: Int?
}

struct CreateAvailabilityAlertMutation: GraphQLOperation {
    static let operationName = "CreateAvailabilityAlert"
    static let document = """
    mutation CreateAvailabilityAlert(
      $activity: EntityRef
      $kind: AvailabilityAlertKind!
      $staffMember: EntityRef
      $daysOfWeek: [DayOfWeek!]
      $timeOfDay: TimeOfDayRangeInput
      $channels: [AvailabilityAlertChannel!]!
      $smsPhone: String
    ) {
      createAvailabilityAlert(
        activity: $activity
        kind: $kind
        staffMember: $staffMember
        daysOfWeek: $daysOfWeek
        timeOfDay: $timeOfDay
        channels: $channels
        smsPhone: $smsPhone
      ) {
        availabilityAlert {
          ...AvailabilityAlertFields
        }
        errors {
          field
          message
        }
      }
    }

    \(alertFields)
    """

    struct Variables: Encodable, Sendable {
        let activity: EntityRef?
        let kind: String
        let staffMember: EntityRef?
        /// Nil for a sign-ups alert, which takes no filters.
        let daysOfWeek: [String]?
        let timeOfDay: TimeOfDayRangeInput?
        let channels: [String]
        let smsPhone: String?
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let availabilityAlert: AvailabilityAlertData?
            let errors: [OperationErrorData]
        }
        let createAvailabilityAlert: Payload
    }

    let variables: Variables
}

struct UpdateAvailabilityAlertMutation: GraphQLOperation {
    static let operationName = "UpdateAvailabilityAlert"
    static let document = """
    mutation UpdateAvailabilityAlert(
      $id: ID!
      $channels: [AvailabilityAlertChannel!]
      $paused: Boolean
      $staffMember: EntityRef
      $daysOfWeek: [DayOfWeek!]
      $timeOfDay: TimeOfDayRangeInput
      $smsPhone: String
    ) {
      updateAvailabilityAlert(
        id: $id
        channels: $channels
        paused: $paused
        staffMember: $staffMember
        daysOfWeek: $daysOfWeek
        timeOfDay: $timeOfDay
        smsPhone: $smsPhone
      ) {
        availabilityAlert {
          ...AvailabilityAlertFields
        }
        errors {
          field
          message
        }
      }
    }

    \(alertFields)
    """

    struct Variables: Encodable, Sendable {
        /// A sessions alert's who and when, sent whole.
        struct Filters: Sendable {
            let staffMember: EntityRef?
            let daysOfWeek: [String]
            let timeOfDay: TimeOfDayRangeInput?
        }

        let id: ID
        var channels: [String]?
        var paused: Bool?
        /// Nil leaves them as they are — always, for a sign-ups alert, which
        /// refuses them.
        var filters: Filters?
        var smsPhone: String?

        // Anything absent is left as the alert has it; within the filters, a
        // cleared `staffMember` / `timeOfDay` must be sent as null.
        enum CodingKeys: String, CodingKey { case id, channels, paused, staffMember, daysOfWeek, timeOfDay, smsPhone }
        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(id, forKey: .id)
            try container.encodeIfPresent(channels, forKey: .channels)
            try container.encodeIfPresent(paused, forKey: .paused)
            if let filters {
                try container.encode(filters.staffMember, forKey: .staffMember)
                try container.encode(filters.daysOfWeek, forKey: .daysOfWeek)
                try container.encode(filters.timeOfDay, forKey: .timeOfDay)
            }
            try container.encodeIfPresent(smsPhone, forKey: .smsPhone)
        }
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let availabilityAlert: AvailabilityAlertData?
            let errors: [OperationErrorData]
        }
        let updateAvailabilityAlert: Payload
    }

    let variables: Variables
}

struct DeleteAvailabilityAlertMutation: GraphQLOperation {
    static let operationName = "DeleteAvailabilityAlert"
    static let document = """
    mutation DeleteAvailabilityAlert($id: ID!) {
      deleteAvailabilityAlert(id: $id) {
        deletedId
        errors {
          field
          message
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let id: ID
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let deletedId: ID?
            let errors: [OperationErrorData]
        }
        let deleteAvailabilityAlert: Payload
    }

    let variables: Variables
}

/// Every alert the viewer has set — the web's `AccountAlertsPage`. The field
/// takes no business, so a white-label app keeps its own business's.
struct MyAvailabilityAlertsQuery: CachedGraphQLOperation {
    static let operationName = "NativeMyAvailabilityAlerts"
    static let document = """
    query NativeMyAvailabilityAlerts {
      me {
        availabilityAlerts {
          ...AvailabilityAlertFields
        }
      }
    }

    \(alertFields)
    """

    let variables = EmptyVariables()

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            let availabilityAlerts: [AvailabilityAlertData]
        }
        let me: Me?
    }
}

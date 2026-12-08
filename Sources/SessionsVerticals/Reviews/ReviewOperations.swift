import Foundation
import SessionsGraphQL
import SessionsModels

// Documents for writing, updating and deleting a review, read from the web's
// own: `BusinessPublicReviewsViewerQuery`, `AccountReviewsPageQuery`, and the
// `AddReview` / `UpdateReview` / `DeleteReview` mutations next to
// `ReviewSheetModel.ts`.

struct ReviewImageData: Decodable, Sendable, Hashable {
    let url: String?
    let thumbhash: String?
}

/// The viewer's own review of one business, and whether they may write one —
/// the per-viewer half of the web's reviews block, never cached across
/// viewers. Also carries the business's name and icon for the sheet header.
struct BusinessReviewsViewerQuery: CachedGraphQLOperation {
    static let operationName = "BusinessReviewsViewer"
    static let document = """
    query BusinessReviewsViewer($handle: String!) {
      business(handle: $handle) {
        id
        name
        brand { icon { url thumbhash } }
        viewerCanReview
        viewerReview { id rating body language }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let handle: String
    }

    struct Data: Decodable, Sendable {
        struct Business: Decodable, Sendable {
            struct Brand: Decodable, Sendable {
                let icon: ReviewImageData?
            }

            struct ViewerReview: Decodable, Sendable {
                let id: ID
                let rating: Int
                let body: String?
                let language: String?
            }

            let id: ID
            let name: String
            let brand: Brand?
            let viewerCanReview: Bool
            let viewerReview: ViewerReview?
        }

        let business: Business?
    }

    let variables: Variables
}

/// Every review the signed-in buyer has written, newest first — the web's
/// "My reviews" account page.
struct MyReviewsQuery: CachedGraphQLOperation {
    static let operationName = "MyReviews"
    static let document = """
    query MyReviews {
      me {
        user {
          id
          reviews {
            id
            rating
            body
            language
            status
            createdAt
            business {
              id
              handle
              name
              brand { icon { url thumbhash } }
            }
            staff {
              id
              name { full }
              profileImage { url thumbhash }
            }
            response { body at }
          }
        }
      }
    }
    """

    let variables = EmptyVariables()

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            struct User: Decodable, Sendable {
                struct Review: Decodable, Sendable {
                    struct Business: Decodable, Sendable {
                        struct Brand: Decodable, Sendable {
                            let icon: ReviewImageData?
                        }

                        let id: ID
                        let handle: String?
                        let name: String
                        let brand: Brand?
                    }

                    struct Staff: Decodable, Sendable {
                        struct Name: Decodable, Sendable { let full: String }
                        let id: ID
                        let name: Name
                        let profileImage: ReviewImageData?
                    }

                    struct Response: Decodable, Sendable {
                        let body: String
                    }

                    let id: ID
                    let rating: Int
                    let body: String?
                    let language: String?
                    let status: String
                    let createdAt: DateTime
                    let business: Business
                    let staff: Staff?
                    let response: Response?
                }

                let id: ID
                let reviews: [Review]
            }

            let user: User?
        }

        let me: Me?
    }
}

struct AddReviewMutation: GraphQLOperation {
    static let operationName = "AddReview"
    static let document = """
    mutation AddReview(
      $target: ReviewTargetInput!
      $session: EntityRef
      $rating: Int!
      $body: String
      $language: String
    ) {
      addReview(
        target: $target
        session: $session
        rating: $rating
        body: $body
        language: $language
      ) {
        review {
          id
          rating
          body
          language
          status
        }
        errors {
          field
          message
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        /// Exactly one of `business` or `staff`.
        struct Target: Encodable, Sendable {
            let business: EntityRef?
            let staff: EntityRef?
        }

        let target: Target
        let session: EntityRef?
        let rating: Int
        let body: String?
        let language: String?
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Review: Decodable, Sendable {
                let id: ID
            }

            let review: Review?
            let errors: [OperationErrorData]
        }

        let addReview: Payload
    }

    let variables: Variables
}

struct UpdateReviewMutation: GraphQLOperation {
    static let operationName = "UpdateReview"
    static let document = """
    mutation UpdateReview(
      $review: EntityRef!
      $rating: Int!
      $body: String
      $language: String
    ) {
      updateReview(
        review: $review
        rating: $rating
        body: $body
        language: $language
      ) {
        review {
          id
          rating
          body
          language
        }
        errors {
          field
          message
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let review: EntityRef
        let rating: Int
        let body: String?
        let language: String?
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Review: Decodable, Sendable {
                let id: ID
            }

            let review: Review?
            let errors: [OperationErrorData]
        }

        let updateReview: Payload
    }

    let variables: Variables
}

struct DeleteReviewMutation: GraphQLOperation {
    static let operationName = "DeleteReview"
    static let document = """
    mutation DeleteReview($review: EntityRef!) {
      deleteReview(review: $review) {
        deletedReviewId
        errors {
          field
          message
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let review: EntityRef
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let deletedReviewId: ID?
            let errors: [OperationErrorData]
        }

        let deleteReview: Payload
    }

    let variables: Variables
}

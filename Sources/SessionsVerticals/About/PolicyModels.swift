import Foundation
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

/// One link in a business's policies — the web's footer list, the home
/// footer's on native.
struct PolicyLink: Identifiable, Sendable, Hashable {
    enum Destination: Sendable, Hashable {
        /// A page Sessions hosts (`/@handle/policies/:slug`), rendered natively.
        case hosted(slug: String)
        /// A policy the business keeps on its own site.
        case external(URL)
    }

    let id: ID
    let label: String
    let destination: Destination

    /// The web's `policyBlockLabel`: the business's own label, else the
    /// built-in kind's translated name.
    static func label(for block: BusinessPolicyBlock) -> String {
        if let custom = block.customLabel?.nilIfBlank { return custom }
        switch block.builtInKind {
        case "privacy": return L10n.string("policy.privacy", table: .about)
        case "terms": return L10n.string("policy.terms", table: .about)
        case "cancellationRefund": return L10n.string("policy.cancellationRefund", table: .about)
        case "californiaPrivacy": return L10n.string("policy.californiaPrivacy", table: .about)
        case "consumerHealthData": return L10n.string("policy.consumerHealthData", table: .about)
        default: return ""
        }
    }

    /// The visible blocks, in the business's order, as the web footer lists
    /// them. Hidden blocks are configured but not surfaced; an external block
    /// without a URL has nowhere to go.
    static func links(from blocks: [BusinessPolicyBlock]) -> [PolicyLink] {
        blocks.compactMap { block in
            guard block.visible else { return nil }
            let label = label(for: block)
            guard !label.isEmpty else { return nil }
            if block.mode == "externalUrl" {
                guard let raw = block.url, let url = URL(string: raw) else { return nil }
                return PolicyLink(id: block.id, label: label, destination: .external(url))
            }
            return PolicyLink(id: block.id, label: label, destination: .hosted(slug: block.slug))
        }
    }
}

/// A hosted policy, ready to read.
struct PolicyDocument: Sendable, Hashable {
    let label: String
    /// The document's own leading `# Title`, split off so the contents list can
    /// sit between it and the body (as on the web).
    let title: String?
    let blocks: [MarkdownBlock]
    let updatedAt: Date?

    /// The `h2`s, which the web lists as "On this page" once there are enough
    /// of them to be worth a contents list.
    var contents: [MarkdownBlock] {
        blocks.filter { if case .heading(2, _) = $0.kind { true } else { false } }
    }

    /// Below this many sections a policy is short enough to scan by scrolling
    /// (the web's `CONTENTS_MINIMUM_SECTIONS`).
    static let contentsMinimumSections = 5
}

@MainActor
@Observable
final class BusinessPolicyModel {
    enum State: Sendable {
        case loading
        case loaded(PolicyDocument)
        /// No hosted policy at this slug — unpublished, hidden or external.
        case notFound(businessName: String?)
        case failed
    }

    private(set) var state: State = .loading

    private let client: GraphQLClient
    private let handle: String
    private let slug: String

    init(client: GraphQLClient, handle: String, slug: String) {
        self.client = client
        self.handle = handle
        self.slug = slug
        // Opens on the policy as it read last time; `load` refreshes it.
        if let cached = client.cached(BusinessPolicyQuery(variables: .init(handle: handle))),
           case .loaded(let document) = Self.state(from: cached, slug: slug) {
            state = .loaded(document)
        }
    }

    func load() async {
        if case .loaded = state {} else { state = .loading }
        do {
            let data = try await client.run(BusinessPolicyQuery(variables: .init(handle: handle)))
            let fresh = Self.state(from: data, slug: slug)
            if case .loaded(let current) = state, case .loaded(let document) = fresh, current == document { return }
            state = fresh
        } catch is CancellationError {
            return
        } catch {
            if case .loaded = state { return }
            state = .failed
        }
    }

    static func state(from data: BusinessPolicyQuery.Data, slug: String) -> State {
        guard let business = data.business else { return .notFound(businessName: nil) }
        guard let block = business.policies.blocks.first(where: { $0.slug == slug }),
              block.mode != "externalUrl",
              let markdown = block.contentMarkdown?.nilIfBlank
        else {
            return .notFound(businessName: business.name)
        }
        let split = PolicyMarkdown.splitLeadingTitle(markdown)
        return .loaded(PolicyDocument(
            label: PolicyLink.label(for: block),
            title: split.title,
            blocks: PolicyMarkdown.parse(split.body),
            updatedAt: block.contentUpdatedAt?.date
        ))
    }
}

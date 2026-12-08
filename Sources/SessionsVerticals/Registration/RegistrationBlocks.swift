import Foundation
import Observation
import SessionsModels

/// The `registrationBlocks` selection every shared flow reads, interpolated
/// into each document so the six union members stay in step across them. The
/// same selection as the web's `PublicLeagueSheet` / `PublicSessionDetails`.
let registrationBlocksSelection = """
registrationBlocks {
  __typename
  ... on TextRegistrationBlock { key label placeholder helperText inputType required filters { kind values } }
  ... on ContractRegistrationBlock { title content helperText signatureRequired filters { kind values } }
  ... on SelectRegistrationBlock { key label helperText required options { value label } filters { kind values } }
  ... on AcknowledgementRegistrationBlock { key prompt label helperText required filters { kind values } }
  ... on EmailMarketingRegistrationBlock { descriptor filters { kind values } }
  ... on SectionHeaderRegistrationBlock { sectionTitle: title subtitle filters { kind values } }
}
"""

/// Wire shape of one `RegistrationBlock` union member.
struct RegistrationBlockData: Decodable, Sendable {
    struct Option: Decodable, Sendable { let value: String; let label: String }
    struct Filter: Decodable, Sendable { let kind: String; let values: [String] }

    let typename: String
    let key: String?
    let label: String?
    let placeholder: String?
    let helperText: String?
    let inputType: String?
    let required: Bool?
    let title: String?
    let content: String?
    let signatureRequired: Bool?
    let options: [Option]?
    let prompt: String?
    let descriptor: String?
    let sectionTitle: String?
    let subtitle: String?
    let filters: [Filter]?

    enum CodingKeys: String, CodingKey {
        case typename = "__typename"
        case key, label, placeholder, helperText, inputType, required, title, content
        case signatureRequired, options, prompt, descriptor, sectionTitle, subtitle, filters
    }
}

/// Who a registration is for, as block filters name it.
public enum RegistrationType: String, Sendable, Hashable {
    case individual
    case team
}

/// One block of a registration form, projected off the wire union.
public struct RegistrationFormBlock: Identifiable, Sendable, Hashable {
    public enum Kind: Sendable, Hashable {
        case text(key: String, label: String, placeholder: String?, inputType: String, required: Bool)
        case select(key: String, label: String, options: [Option], required: Bool)
        case contract(title: String?, content: String, signatureRequired: Bool)
        case acknowledgement(key: String, prompt: String, label: String, required: Bool)
        case emailMarketing(descriptor: String?)
        case sectionHeader(title: String, subtitle: String?)
    }

    public struct Option: Sendable, Hashable, Identifiable {
        public let value: String
        public let label: String
        public var id: String { value }
    }

    /// Position in the activity's list — contracts carry no key, so the index
    /// is what tells two of them apart.
    public let index: Int
    public let kind: Kind
    public let helperText: String?
    /// `registrationType` values the block is limited to, or nil for every
    /// registration.
    let registrationTypes: Set<String>?

    public var id: Int { index }

    init?(index: Int, data: RegistrationBlockData) {
        self.index = index
        self.helperText = data.helperText
        self.registrationTypes = data.filters?
            .first { $0.kind == "registrationType" }
            .map { Set($0.values) }
        switch data.typename {
        case "TextRegistrationBlock":
            guard let key = data.key, let label = data.label else { return nil }
            kind = .text(
                key: key,
                label: label,
                placeholder: data.placeholder,
                inputType: data.inputType ?? "text",
                required: data.required ?? false
            )
        case "SelectRegistrationBlock":
            guard let key = data.key, let label = data.label else { return nil }
            kind = .select(
                key: key,
                label: label,
                options: (data.options ?? []).map { Option(value: $0.value, label: $0.label) },
                required: data.required ?? false
            )
        case "ContractRegistrationBlock":
            guard let content = data.content else { return nil }
            kind = .contract(
                title: data.title,
                content: content,
                signatureRequired: data.signatureRequired ?? false
            )
        case "AcknowledgementRegistrationBlock":
            guard let key = data.key, let prompt = data.prompt, let label = data.label else { return nil }
            kind = .acknowledgement(key: key, prompt: prompt, label: label, required: data.required ?? false)
        case "EmailMarketingRegistrationBlock":
            kind = .emailMarketing(descriptor: data.descriptor)
        case "SectionHeaderRegistrationBlock":
            guard let title = data.sectionTitle else { return nil }
            kind = .sectionHeader(title: title, subtitle: data.subtitle)
        default:
            return nil
        }
    }

    /// Mirrors the web's `blockAppliesToRegistration`: a block with
    /// no `registrationType` clause applies to everything, and a caller with no
    /// registration type in hand (a plain session booking) sees every block.
    func applies(to type: RegistrationType?) -> Bool {
        guard let type, let registrationTypes else { return true }
        return registrationTypes.contains(type.rawValue)
    }
}

/// The answers to a registration form, and the `formData` they become.
///
/// Keys and values match the web's `RegistrationBlocksModel#formDataInput`:
/// one entry per answered block (acknowledgements as `"true"`), then
/// `website.sessions.contract.accepted` when any contract was agreed to and
/// `website.sessions.contract.signature` carrying the first drawn signature as
/// a PNG data URL.
@MainActor
@Observable
public final class RegistrationForm {
    static let contractAcceptedKey = "website.sessions.contract.accepted"
    static let contractSignatureKey = "website.sessions.contract.signature"

    public let blocks: [RegistrationFormBlock]
    public var registrationType: RegistrationType?

    public private(set) var answers: [String: String] = [:]
    /// Contract indices the participant agreed to.
    public private(set) var acceptedContracts: Set<Int> = []
    /// Drawn signatures, as PNG data URLs, by contract index.
    public private(set) var signatures: [Int: String] = [:]
    public var emailMarketingConsent = false

    init(blocks: [RegistrationFormBlock], registrationType: RegistrationType? = nil) {
        self.blocks = blocks
        self.registrationType = registrationType
    }

    convenience init(data: [RegistrationBlockData], registrationType: RegistrationType? = nil) {
        self.init(
            blocks: data.enumerated().compactMap { RegistrationFormBlock(index: $0.offset, data: $0.element) },
            registrationType: registrationType
        )
    }

    public var visibleBlocks: [RegistrationFormBlock] {
        blocks.filter { $0.applies(to: registrationType) }
    }

    public var hasEmailMarketingBlock: Bool {
        visibleBlocks.contains {
            if case .emailMarketing = $0.kind { return true }
            return false
        }
    }

    public func answer(_ key: String) -> String { answers[key] ?? "" }

    public func setAnswer(_ value: String, for key: String) {
        answers[key] = value
    }

    public func isAcknowledged(_ key: String) -> Bool { answers[key] == "true" }

    public func setAcknowledged(_ acknowledged: Bool, for key: String) {
        answers[key] = acknowledged ? "true" : ""
    }

    public func isAccepted(contract index: Int) -> Bool { acceptedContracts.contains(index) }

    public func signature(contract index: Int) -> String? { signatures[index] }

    /// Agrees to a contract, with the signature when it asks for one.
    public func accept(contract index: Int, signature: String?) {
        acceptedContracts.insert(index)
        if let signature { signatures[index] = signature }
    }

    public func revoke(contract index: Int) {
        acceptedContracts.remove(index)
        signatures[index] = nil
    }

    /// Whether every required block visible for this registration is answered.
    public var isComplete: Bool {
        visibleBlocks.allSatisfy { block in
            switch block.kind {
            case .text(let key, _, _, _, let required),
                 .select(let key, _, _, let required):
                return !required || !(answers[key] ?? "").trimmingCharacters(in: .whitespaces).isEmpty
            case .acknowledgement(let key, _, _, let required):
                return !required || answers[key] == "true"
            case .contract(_, _, let signatureRequired):
                return acceptedContracts.contains(block.index)
                    && (!signatureRequired || signatures[block.index] != nil)
            case .emailMarketing, .sectionHeader:
                return true
            }
        }
    }

    var formData: [RegistrationDataInput]? {
        let visibleKeys = Set(visibleBlocks.compactMap { block -> String? in
            switch block.kind {
            case .text(let key, _, _, _, _), .select(let key, _, _, _), .acknowledgement(let key, _, _, _):
                return key
            default:
                return nil
            }
        })
        var entries = answers
            .filter { visibleKeys.contains($0.key) && !$0.value.isEmpty }
            .map { RegistrationDataInput(key: $0.key, value: $0.value) }
            .sorted { $0.key < $1.key }
        let visibleContracts = Set(visibleBlocks.map(\.index))
        let accepted = acceptedContracts.intersection(visibleContracts)
        if !accepted.isEmpty {
            entries.append(RegistrationDataInput(key: Self.contractAcceptedKey, value: "true"))
        }
        if let first = accepted.sorted().lazy.compactMap({ self.signatures[$0] }).first {
            entries.append(RegistrationDataInput(key: Self.contractSignatureKey, value: first))
        }
        return entries.isEmpty ? nil : entries
    }
}

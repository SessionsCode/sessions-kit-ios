import Foundation

public struct DateTime: Codable, Hashable, Sendable {
    public let date: Date

    public init(_ date: Date) {
        self.date = date
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        if let parsed = try? Self.withFractional.parse(raw) {
            date = parsed
        } else if let parsed = try? Self.withoutFractional.parse(raw) {
            date = parsed
        } else {
            throw DecodingError.dataCorruptedError(
                in: try decoder.singleValueContainer(),
                debugDescription: "Could not parse DateTime: \(raw)"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Self.withFractional.format(date))
    }

    private static let withFractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let withoutFractional = Date.ISO8601FormatStyle(includingFractionalSeconds: false)
}

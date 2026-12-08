import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The business's brand gradient as the Live Activity and widgets paint it:
/// the same stops, angle and contrast-checked ink as its monogram on the web
/// (`BrandMonogram`), carried as plain values because this module links
/// nothing — the app fills it in from its brand theme.
public struct LiveSurfaceGradient: Codable, Hashable, Sendable {
    public struct Stop: Codable, Hashable, Sendable {
        /// `#rrggbb`.
        public var hex: String
        /// 0–1 along the gradient line.
        public var offset: Double

        public init(hex: String, offset: Double) {
            self.hex = hex
            self.offset = offset
        }
    }

    public var stops: [Stop]
    /// CSS `linear-gradient` angle: 0 points up, turning clockwise.
    public var angle: Double
    /// The text colour that reads across the whole gradient, `#rrggbb`.
    public var inkHex: String

    public init(stops: [Stop], angle: Double, inkHex: String) {
        self.stops = stops
        self.angle = angle
        self.inkHex = inkHex
    }
}

/// The business's icon for the Lock Screen: fetched once by the app when the
/// booking lands, shrunk to a small PNG and kept with the stored booking,
/// where the widget extension reads it.
public enum LiveSurfaceIcon {
    /// Pixels on the long side: the Lock Screen tile is 44 pt at 3×.
    public static let maxPixels = 132

    /// The icon at `url`, downsampled; nil if it can't be fetched or read.
    public static func fetch(_ url: URL, session: URLSession = .shared) async -> Data? {
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true
        else { return nil }
        return downsample(data)
    }

    /// Any image data as a PNG no larger than ``maxPixels`` on a side.
    public static func downsample(_ data: Data, maxPixels: Int = maxPixels) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxPixels,
              ] as CFDictionary)
        else { return nil }
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return out as Data
    }
}

/// Where a tap on the Lock Screen's booking goes: the session's page in the
/// app, or that page with its check-in code up (the activity's QR button).
/// A private scheme the widget hands its own app — never a web link, so it
/// can't open in Safari or be claimed by another app.
public struct NextBookingLink: Hashable, Sendable {
    public static let scheme = "sessions-booking"

    public var sessionId: String
    public var businessHandle: String
    public var title: String
    /// Open the check-in code sheet once the page has the booking.
    public var showsCheckIn: Bool

    public init(sessionId: String, businessHandle: String, title: String, showsCheckIn: Bool) {
        self.sessionId = sessionId
        self.businessHandle = businessHandle
        self.title = title
        self.showsCheckIn = showsCheckIn
    }

    /// `sessions-booking://session?id=…&handle=…&title=…[&show=check-in]`.
    public var url: URL? {
        var components = URLComponents()
        components.scheme = Self.scheme
        components.host = "session"
        components.queryItems = [
            URLQueryItem(name: "id", value: sessionId),
            URLQueryItem(name: "handle", value: businessHandle),
            URLQueryItem(name: "title", value: title),
        ] + (showsCheckIn ? [URLQueryItem(name: "show", value: "check-in")] : [])
        return components.url
    }

    public init?(_ url: URL) {
        guard url.scheme?.lowercased() == Self.scheme, url.host == "session",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let id = items.first(where: { $0.name == "id" })?.value, !id.isEmpty,
              let handle = items.first(where: { $0.name == "handle" })?.value, !handle.isEmpty
        else { return nil }
        sessionId = id
        businessHandle = handle
        title = items.first(where: { $0.name == "title" })?.value ?? ""
        showsCheckIn = items.first(where: { $0.name == "show" })?.value == "check-in"
    }
}

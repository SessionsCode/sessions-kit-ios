import CoreText
import CryptoKit
import Foundation
import Observation
import SwiftUI

/// A business's webfonts, loaded from the `@font-face` stylesheets the API
/// hands out (the kiosk API's `business.fontStylesheets`), so a brand that
/// sets its type in, say, Fraunces reads in Fraunces here too.
///
/// Each stylesheet is fetched once, its upright faces for Latin text picked
/// out, and each face's file fetched and read into a Core Text descriptor
/// (nothing is installed system-wide, or even process-wide). Stylesheets and files are kept on disk, so a kiosk that
/// restarts offline still has its brand's type. Anything that goes wrong — a
/// timeout, a sheet that isn't CSS, a file Core Text refuses — leaves that
/// family on the system font; it never throws or crashes.
///
/// Core Text reads TrueType, OpenType, WOFF and WOFF2 directly, and the
/// stylesheets Sessions serves are WOFF2 (often a variable `wght` axis), so
/// a weight is asked of a variable face through its axis.
public final class BrandFonts: @unchecked Sendable {
    public static let shared = BrandFonts()

    /// One loaded face: its descriptor, the weights it covers, whether it
    /// has a `wght` axis to set, and the widths of its `wdth` axis if it has
    /// one.
    struct Face: @unchecked Sendable {
        let descriptor: CTFontDescriptor
        let weights: ClosedRange<Double>
        let variable: Bool
        var widths: ClosedRange<Double>? = nil
    }

    private let lock = NSLock()
    /// Lowercased family name → its loaded upright faces.
    private var families: [String: [Face]] = [:]
    /// Files loaded so far (by cache key), so a refresh is free.
    private var registeredFiles: Set<String> = []
    private var loadedStylesheets: Set<URL> = []

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 30
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: configuration)
    }()

    /// The largest face file taken, so a broken sheet can't fill the disk.
    private static let maxFileBytes = 4 * 1024 * 1024
    private static let maxFacesPerSheet = 12

    init() {}

    // MARK: Lookup

    /// Whether `family` (as a CSS stack names it) has been loaded here.
    public func hasFamily(_ family: String) -> Bool {
        lock.withLock { families[family.lowercased()] != nil }
    }

    /// The loaded `family` at `size` and `weight`, or nil when it isn't
    /// loaded (yet). A variable face is set on its `wght` axis; a family of
    /// static faces gives the nearest weight it has. `width` is a CSS
    /// `font-stretch` percentage, set on a face's `wdth` axis when it has one
    /// and otherwise ignored, as a browser does.
    ///
    /// The font is final: SwiftUI's `.weight(_:)`, `.width(_:)` and
    /// `.fontWidth(_:)` re-resolve a font made from a Core Text descriptor by
    /// name, which drops this face for the system font at its regular
    /// weight. Ask for the weight and width here instead.
    public func font(family: String, size: CGFloat, weight: Font.Weight, width: Double? = nil) -> Font? {
        guard let faces = lock.withLock({ families[family.lowercased()] }), !faces.isEmpty else { return nil }
        let target = Self.cssWeight(weight)
        let face = faces.min { lhs, rhs in
            Self.distance(target, lhs.weights) < Self.distance(target, rhs.weights)
        }!
        var descriptor = face.descriptor
        if face.variable {
            let clamped = min(max(target, face.weights.lowerBound), face.weights.upperBound)
            descriptor = CTFontDescriptorCreateCopyWithVariation(descriptor, Self.wghtAxis as CFNumber, clamped)
        }
        if let width, let widths = face.widths {
            let clamped = min(max(width, widths.lowerBound), widths.upperBound)
            descriptor = CTFontDescriptorCreateCopyWithVariation(descriptor, Self.wdthAxis as CFNumber, clamped)
        }
        return Font(CTFontCreateWithFontDescriptor(descriptor, size, nil))
    }

    private static let wghtAxis: UInt32 = 0x7767_6874 // 'wght'
    private static let wdthAxis: UInt32 = 0x7764_7468 // 'wdth'


    // MARK: Loading

    /// Loads every stylesheet not loaded yet. Safe to call on every refresh.
    public func load(stylesheets: [URL]) async {
        for url in stylesheets where url.scheme == "https" || url.isLoopback {
            let isNew = lock.withLock { loadedStylesheets.insert(url).inserted }
            guard isNew else { continue }
            if await load(stylesheet: url) {
                await MainActor.run { BrandFontGeneration.shared.bump() }
            } else {
                // Let a later refresh try again.
                _ = lock.withLock { loadedStylesheets.remove(url) }
            }
        }
    }

    private func load(stylesheet url: URL) async -> Bool {
        guard let data = await fetch(url, maxBytes: 512 * 1024, expectCSS: true),
              let css = String(data: data, encoding: .utf8)
        else { return false }
        var registered = false
        for face in Self.parseFaces(css, base: url).prefix(Self.maxFacesPerSheet) {
            guard let fileData = await fetch(face.url, maxBytes: Self.maxFileBytes, expectCSS: false) else { continue }
            if register(fileData, key: Self.cacheKey(face.url), family: face.family, weights: face.weights) {
                registered = true
            }
        }
        return registered
    }

    private func register(_ data: Data, key: String, family: String, weights: ClosedRange<Double>?) -> Bool {
        if lock.withLock({ registeredFiles.contains(key) }) { return true }
        // Core Text reads TrueType, OpenType, WOFF and WOFF2; anything else
        // (or a damaged file) gives no descriptor and is skipped.
        guard let descriptor = (CTFontManagerCreateFontDescriptorsFromData(data as CFData) as? [CTFontDescriptor])?.first
        else { return false }
        let ctFont = CTFontCreateWithFontDescriptor(descriptor, 12, nil)
        let axes = (CTFontCopyVariationAxes(ctFont) as? [[String: Any]]) ?? []
        let wghtAxis = axes.first { ($0[kCTFontVariationAxisIdentifierKey as String] as? NSNumber)?.uint32Value == Self.wghtAxis }
        let variable = wghtAxis != nil
        var range = weights ?? 400...400
        if let axis = wghtAxis,
           let low = (axis[kCTFontVariationAxisMinimumValueKey as String] as? NSNumber)?.doubleValue,
           let high = (axis[kCTFontVariationAxisMaximumValueKey as String] as? NSNumber)?.doubleValue,
           low <= high {
            range = low...high
        }
        let widths = axes.first { ($0[kCTFontVariationAxisIdentifierKey as String] as? NSNumber)?.uint32Value == Self.wdthAxis }
            .flatMap { axis -> ClosedRange<Double>? in
                guard let low = (axis[kCTFontVariationAxisMinimumValueKey as String] as? NSNumber)?.doubleValue,
                      let high = (axis[kCTFontVariationAxisMaximumValueKey as String] as? NSNumber)?.doubleValue,
                      low <= high
                else { return nil }
                return low...high
            }
        let face = Face(descriptor: descriptor, weights: range, variable: variable, widths: widths)
        lock.withLock {
            registeredFiles.insert(key)
            families[family.lowercased(), default: []].append(face)
        }
        return true
    }

    /// The bytes at `url`: from the network when it answers, else the copy
    /// kept on disk from last time. Saved to disk on every good answer.
    private func fetch(_ url: URL, maxBytes: Int, expectCSS: Bool) async -> Data? {
        let file = Self.cacheDirectory?.appendingPathComponent(Self.cacheKey(url))
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  data.count <= maxBytes
            else { throw URLError(.badServerResponse) }
            if expectCSS {
                // A link that isn't a stylesheet (an upstream project page)
                // is skipped, never parsed.
                let type = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                guard type.contains("css") else { return nil }
            }
            if let file { try? data.write(to: file, options: .atomic) }
            return data
        } catch {
            guard let file else { return nil }
            return try? Data(contentsOf: file)
        }
    }

    private static let cacheDirectory: URL? = {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let directory = caches.appendingPathComponent("BrandFonts", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()

    private static func cacheKey(_ url: URL) -> String {
        SHA256.hash(data: Data(url.absoluteString.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Parsing

    struct ParsedFace: Equatable {
        let family: String
        let url: URL
        let weights: ClosedRange<Double>?
    }

    /// The upright faces of each `@font-face` that draw Latin text (no
    /// `unicode-range`, or one that covers "A"), with the file Core Text can
    /// read best: TrueType or OpenType first, then WOFF2, then WOFF. `local()`
    /// sources (a metric-matched fallback) are skipped.
    static func parseFaces(_ css: String, base: URL) -> [ParsedFace] {
        var faces: [ParsedFace] = []
        var rest = Substring(css)
        while let start = rest.range(of: "@font-face", options: .caseInsensitive) {
            guard let open = rest[start.upperBound...].firstIndex(of: "{"),
                  let close = rest[open...].firstIndex(of: "}")
            else { break }
            let block = rest[rest.index(after: open)..<close]
            rest = rest[rest.index(after: close)...]
            let declarations = declarations(block)
            guard let family = declarations["font-family"].map(unquote), !family.isEmpty else { continue }
            if let style = declarations["font-style"]?.lowercased(), style != "normal" { continue }
            if let range = declarations["unicode-range"], !coversLatinA(range) { continue }
            guard let src = declarations["src"], let url = bestSource(src, base: base) else { continue }
            faces.append(ParsedFace(family: family, url: url, weights: declarations["font-weight"].flatMap(weightRange)))
        }
        return faces
    }

    private static func declarations(_ block: Substring) -> [String: String] {
        var result: [String: String] = [:]
        for declaration in block.split(separator: ";") {
            guard let colon = declaration.firstIndex(of: ":") else { continue }
            let name = declaration[..<colon].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let value = declaration[declaration.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            result[name] = value
        }
        return result
    }

    private static func unquote(_ value: String) -> String {
        value.trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
    }

    private static func bestSource(_ src: String, base: URL) -> URL? {
        var candidates: [(rank: Int, url: URL)] = []
        for entry in src.split(separator: ",") {
            guard let open = entry.range(of: "url(", options: .caseInsensitive),
                  let close = entry[open.upperBound...].firstIndex(of: ")")
            else { continue }
            let raw = unquote(String(entry[open.upperBound..<close]))
            guard let url = URL(string: raw, relativeTo: base)?.absoluteURL,
                  url.scheme == "https" || url.isLoopback
            else { continue }
            let format = entry.lowercased()
            let path = url.path.lowercased()
            let rank: Int
            if format.contains("truetype") || format.contains("opentype") || path.hasSuffix(".ttf") || path.hasSuffix(".otf") {
                rank = 0
            } else if format.contains("woff2") || path.hasSuffix(".woff2") {
                rank = 1
            } else if format.contains("woff") || path.hasSuffix(".woff") {
                rank = 2
            } else {
                continue
            }
            candidates.append((rank, url))
        }
        return candidates.min { $0.rank < $1.rank }?.url
    }

    /// `U+0000-00FF, U+0131, U+2000-206F, U+4??` covers U+0041?
    private static func coversLatinA(_ range: String) -> Bool {
        for part in range.split(separator: ",") {
            var token = part.trimmingCharacters(in: .whitespaces).uppercased()
            guard token.hasPrefix("U+") else { continue }
            token.removeFirst(2)
            let bounds: (UInt32, UInt32)?
            if token.contains("?") {
                bounds = UInt32(token.replacingOccurrences(of: "?", with: "0"), radix: 16).flatMap { low in
                    UInt32(token.replacingOccurrences(of: "?", with: "F"), radix: 16).map { (low, $0) }
                }
            } else if let dash = token.firstIndex(of: "-") {
                bounds = UInt32(token[..<dash], radix: 16).flatMap { low in
                    UInt32(token[token.index(after: dash)...], radix: 16).map { (low, $0) }
                }
            } else {
                bounds = UInt32(token, radix: 16).map { ($0, $0) }
            }
            if let (low, high) = bounds, low <= 0x41, 0x41 <= high { return true }
        }
        return false
    }

    /// `400`, `100 900`, `bold`.
    private static func weightRange(_ value: String) -> ClosedRange<Double>? {
        let numbers = value.split(whereSeparator: \.isWhitespace).compactMap { part -> Double? in
            switch part.lowercased() {
            case "normal": 400
            case "bold": 700
            default: Double(part)
            }
        }
        guard let low = numbers.first else { return nil }
        let high = numbers.count > 1 ? numbers[1] : low
        return min(low, high)...max(low, high)
    }

    // MARK: Weights

    static func cssWeight(_ weight: Font.Weight) -> Double {
        switch weight {
        case .ultraLight: 100
        case .thin: 200
        case .light: 300
        case .regular: 400
        case .medium: 500
        case .semibold: 600
        case .bold: 700
        case .heavy: 800
        case .black: 900
        default: 400
        }
    }

    private static func distance(_ target: Double, _ range: ClosedRange<Double>) -> Double {
        if range.contains(target) { return 0 }
        return min(abs(target - range.lowerBound), abs(target - range.upperBound))
    }
}

/// Bumped whenever a brand family finishes loading: read `value` in a
/// view body so text redraws in the brand's face once it arrives.
/// ``BrandTheme``'s font helpers read it, so any view that sets its text in
/// the brand's type redraws by itself. Not main-actor bound, so those
/// helpers can read it from anywhere; it is only bumped on the main actor.
@Observable
public final class BrandFontGeneration: @unchecked Sendable {
    public static let shared = BrandFontGeneration()
    public private(set) var value = 0

    @MainActor
    func bump() { value += 1 }
}

private extension URL {
    /// Plain http to this machine, for a local mock in a debug build.
    var isLoopback: Bool {
        scheme == "http" && (host == "127.0.0.1" || host == "localhost")
    }
}

// MARK: - A brand's webfonts in the buyer apps

extension BrandTheme {
    /// The `@font-face` stylesheets for the brand's webfonts, built from its
    /// font tokens the way the web links them: a catalogue slug
    /// (`--sessions-typography-font: poppins`) is
    /// `/assets/fonts/poppins.css` (served whatever its revision), and a
    /// business's own font (`custom:<business>/<font>/<revision>`) is
    /// `/assets/fonts/custom/<business>/<font>/<revision>.css`. Empty for a
    /// brand on the system stack.
    public func fontStylesheets(origin: URL) -> [URL] {
        var urls: [URL] = []
        for name in ["--sessions-typography-font", "--sessions-typography-heading-font"] {
            guard let token = value(name)?.trimmingCharacters(in: .whitespaces), !token.isEmpty,
                  let path = Self.fontStylesheetPath(token),
                  let url = URL(string: path, relativeTo: origin)?.absoluteURL,
                  !urls.contains(url)
            else { continue }
            urls.append(url)
        }
        return urls
    }

    static func fontStylesheetPath(_ token: String) -> String? {
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        func isSafe(_ part: Substring) -> Bool {
            !part.isEmpty && part.unicodeScalars.allSatisfy(safe.contains)
        }
        if token.hasPrefix("custom:") {
            let parts = token.dropFirst("custom:".count).split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 3, parts.allSatisfy(isSafe) else { return nil }
            return "/assets/fonts/custom/\(parts[0])/\(parts[1])/\(parts[2]).css"
        }
        guard isSafe(Substring(token)) else { return nil }
        return "/assets/fonts/\(token).css"
    }

    /// The brand's heading webfont at `size` and `weight`, once
    /// ``BrandFonts`` has loaded it; nil for a brand on the system stack or
    /// while its font is still on its way.
    public func loadedHeadingFont(size: CGFloat, weight: Font.Weight) -> Font? {
        guard let stack = typographyHeadingFamily else { return nil }
        for entry in stack.split(separator: ",") {
            let family = entry.trimmingCharacters(in: CharacterSet(charactersIn: " '\""))
            if family.isEmpty { continue }
            if let font = BrandFonts.shared.font(family: family, size: size, weight: weight) { return font }
        }
        return nil
    }
}

/// Starts loading the brand's webfonts from the app's web origin.
private struct BrandFontLoader: ViewModifier {
    let theme: BrandTheme
    @Environment(\.sessionsAssetOrigin) private var origin

    func body(content: Content) -> some View {
        let stylesheets = origin.map { theme.fontStylesheets(origin: $0) } ?? []
        content.task(id: stylesheets) {
            guard !stylesheets.isEmpty else { return }
            await BrandFonts.shared.load(stylesheets: stylesheets)
        }
    }
}

/// A heading in the brand's heading font when it has a webfont loaded (The
/// Rig's Archivo Black, as its web pages draw them), scaled with Dynamic
/// Type from `style`'s size; else `fallback`, the system role.
private struct BrandHeadingFont: ViewModifier {
    let fallback: Font
    let weight: Font.Weight
    @ScaledMetric private var size: CGFloat
    @Environment(\.brandTheme) private var brand

    init(fallback: Font, style: Font.TextStyle, weight: Font.Weight) {
        self.fallback = fallback
        self.weight = weight
        self._size = ScaledMetric(wrappedValue: Self.baseSize(style), relativeTo: style)
    }

    func body(content: Content) -> some View {
        // Read so a brand webfont that finishes loading redraws the text.
        _ = BrandFontGeneration.shared.value
        return content.font(brand.loadedHeadingFont(size: size, weight: weight) ?? fallback)
    }

    /// The text style's size at the default Dynamic Type setting.
    private static func baseSize(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline, .body: 17
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        @unknown default: 17
        }
    }
}

public extension View {
    /// Loads the brand's webfonts (from the app's `sessionsAssetOrigin`), so
    /// headings set with ``brandHeadingFont(_:style:weight:)`` take them.
    func loadsBrandFonts(_ theme: BrandTheme) -> some View {
        modifier(BrandFontLoader(theme: theme))
    }

    /// A heading in the brand's own heading font once loaded, else
    /// `fallback` — the system role it stands in for (`style` and `weight`
    /// should match it).
    func brandHeadingFont(_ fallback: Font, style: Font.TextStyle, weight: Font.Weight) -> some View {
        modifier(BrandHeadingFont(fallback: fallback, style: style, weight: weight))
    }
}

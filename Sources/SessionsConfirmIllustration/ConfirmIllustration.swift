import SwiftUI

/// What a part of an illustration is, which decides how it's painted.
public enum ConfirmIllustrationRole: String, Sendable {
    /// The thing acted on: a faint fill, a strong outline.
    case card
    /// Text lines and rules on the card.
    case line
    /// A dashed outline: the place something leaves behind.
    case gap
    /// The act's own strokes, in the accent.
    case accent
    /// The act's chip: an accent tint with an accent outline.
    case soft
    /// A solid accent dot.
    case dot
    /// A solid grey mark: an avatar, a filled slot.
    case badge
}

/// SVG `rotate(degrees cx cy)` on the 112 × 84 grid.
public struct ConfirmIllustrationRotation: Sendable, Equatable {
    public var degrees: Double
    public var cx: Double
    public var cy: Double

    public init(degrees: Double, cx: Double, cy: Double) {
        self.degrees = degrees
        self.cx = cx
        self.cy = cy
    }

    var transform: CGAffineTransform {
        CGAffineTransform(translationX: -cx, y: -cy)
            .concatenating(CGAffineTransform(rotationAngle: degrees * .pi / 180))
            .concatenating(CGAffineTransform(translationX: cx, y: cy))
    }
}

/// One shape of an illustration: a role and its SVG path data.
public struct ConfirmIllustrationPart: Sendable {
    public var role: ConfirmIllustrationRole
    public var d: String
    public var rotate: ConfirmIllustrationRotation?

    public init(_ role: ConfirmIllustrationRole, _ d: String, rotate: ConfirmIllustrationRotation? = nil) {
        self.role = role
        self.d = d
        self.rotate = rotate
    }
}

extension ConfirmIllustrationKind {
    /// The grid every drawing is made on.
    public static let gridSize = CGSize(width: 112, height: 84)

    /// Each part's path, parsed once per kind.
    var paths: [(part: ConfirmIllustrationPart, path: Path)] {
        ConfirmIllustrationPathCache.shared.paths(for: self)
    }
}

private final class ConfirmIllustrationPathCache: @unchecked Sendable {
    static let shared = ConfirmIllustrationPathCache()
    private let lock = NSLock()
    private var cache: [ConfirmIllustrationKind: [(part: ConfirmIllustrationPart, path: Path)]] = [:]

    func paths(for kind: ConfirmIllustrationKind) -> [(part: ConfirmIllustrationPart, path: Path)] {
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[kind] { return cached }
        let parsed = kind.parts.map { part -> (part: ConfirmIllustrationPart, path: Path) in
            let cgPath = (try? SVGPathData.path(part.d)) ?? CGMutablePath()
            var path = Path(cgPath)
            if let rotate = part.rotate { path = path.applying(rotate.transform) }
            return (part, path)
        }
        cache[kind] = parsed
        return parsed
    }
}

/// A short confirmation's spot illustration, drawn from the shared set every
/// platform uses (`confirm-illustrations.json`):
/// one drawing per kind of act, on a 112 × 84 grid with round 2.2 strokes.
///
/// Colours come only from the foreground, the accent and the surface the art
/// sits on, so it follows dark mode, the brand and the sheet's depth. Pass the
/// sheet's own background as `surface` when it isn't the system background.
public struct ConfirmIllustration: View {
    public var kind: ConfirmIllustrationKind
    public var accent: Color
    public var surface: Color

    public init(kind: ConfirmIllustrationKind, accent: Color = .accentColor, surface: Color = .confirmIllustrationSurface) {
        self.kind = kind
        self.accent = accent
        self.surface = surface
    }

    public var body: some View {
        Canvas { context, size in
            let grid = ConfirmIllustrationKind.gridSize
            let scale = min(size.width / grid.width, size.height / grid.height)
            context.translateBy(
                x: (size.width - grid.width * scale) / 2, y: (size.height - grid.height * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            for (part, path) in kind.paths {
                draw(path, as: part.role, in: &context)
            }
        }
        .aspectRatio(ConfirmIllustrationKind.gridSize, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private static let stroke = StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)

    private func draw(_ path: Path, as role: ConfirmIllustrationRole, in context: inout GraphicsContext) {
        let ink = Color.primary
        /// A tint laid over the surface, so the part hides what's under it.
        func fillOverSurface(_ tint: Color) {
            context.fill(path, with: .color(surface))
            context.fill(path, with: .color(tint))
        }
        switch role {
        case .card:
            fillOverSurface(ink.opacity(0.06))
            context.stroke(path, with: .color(ink.opacity(0.55)), style: Self.stroke)
        case .line:
            context.stroke(path, with: .color(ink.opacity(0.4)), style: Self.stroke)
        case .gap:
            context.stroke(
                path, with: .color(ink.opacity(0.45)),
                style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round, dash: [2.5, 3.5]))
        case .accent:
            context.stroke(path, with: .color(accent), style: Self.stroke)
        case .soft:
            fillOverSurface(accent.opacity(0.14))
            context.stroke(path, with: .color(accent), style: Self.stroke)
        case .dot:
            context.fill(path, with: .color(accent))
        case .badge:
            fillOverSurface(ink.opacity(0.22))
        }
    }
}

extension Color {
    /// The surface a confirmation sheet draws on, per platform.
    public static var confirmIllustrationSurface: Color {
        #if os(iOS)
            Color(uiColor: .systemBackground)
        #elseif os(macOS)
            Color(nsColor: .windowBackgroundColor)
        #else
            Color.black
        #endif
    }
}

#Preview("Every kind") {
    ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140))], spacing: 16) {
            ForEach(ConfirmIllustrationKind.allCases, id: \.self) { kind in
                VStack {
                    ConfirmIllustration(kind: kind).frame(width: 140)
                    Text(kind.rawValue).font(.caption)
                }
            }
        }
        .padding()
    }
}

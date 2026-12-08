import CoreGraphics
import Foundation

/// Reads SVG path data (`d`) into a `CGPath`: M, L, H, V, C, S, Q, T, A and Z,
/// absolute and relative, with implicit repeats. Arcs are converted to cubic
/// Béziers (at most a quarter turn each), the way a browser draws them, so a
/// near-full arc like `a4 4 0 1 0 0.01 0` draws a whole circle.
public enum SVGPathData {
    public struct ParseError: Error, Equatable {
        public let message: String
    }

    public static func path(_ d: String) throws -> CGPath {
        var scanner = Tokens(Array(d.utf8))
        let path = CGMutablePath()
        var current = CGPoint.zero
        var start = CGPoint.zero
        // The previous segment's second control point, for S and T.
        var lastCubic: CGPoint?
        var lastQuad: CGPoint?
        var command: UInt8 = 0

        while true {
            scanner.skipSeparators()
            guard let next = scanner.peek else { break }
            if Tokens.isCommand(next) {
                command = next
                scanner.advance()
            } else if command == 0 {
                throw ParseError(message: "Path data must start with a command")
            } else if command == UInt8(ascii: "M") {
                // Numbers after a moveto are implicit linetos.
                command = UInt8(ascii: "L")
            } else if command == UInt8(ascii: "m") {
                command = UInt8(ascii: "l")
            } else if command == UInt8(ascii: "Z") || command == UInt8(ascii: "z") {
                throw ParseError(message: "Unexpected number after Z")
            }

            let relative = command >= UInt8(ascii: "a")
            let base = relative ? current : .zero
            func point() throws -> CGPoint {
                let x = try scanner.number(), y = try scanner.number()
                return CGPoint(x: base.x + x, y: base.y + y)
            }

            var cubic: CGPoint?
            var quad: CGPoint?
            switch command | 0x20 {  // lower-cased
            case UInt8(ascii: "m"):
                current = try point()
                start = current
                path.move(to: current)
            case UInt8(ascii: "l"):
                current = try point()
                path.addLine(to: current)
            case UInt8(ascii: "h"):
                let x = try scanner.number()
                current = CGPoint(x: relative ? current.x + x : x, y: current.y)
                path.addLine(to: current)
            case UInt8(ascii: "v"):
                let y = try scanner.number()
                current = CGPoint(x: current.x, y: relative ? current.y + y : y)
                path.addLine(to: current)
            case UInt8(ascii: "c"):
                let c1 = try point(), c2 = try point(), end = try point()
                path.addCurve(to: end, control1: c1, control2: c2)
                cubic = c2
                current = end
            case UInt8(ascii: "s"):
                let c1 = lastCubic.map { reflect($0, about: current) } ?? current
                let c2 = try point(), end = try point()
                path.addCurve(to: end, control1: c1, control2: c2)
                cubic = c2
                current = end
            case UInt8(ascii: "q"):
                let control = try point(), end = try point()
                path.addQuadCurve(to: end, control: control)
                quad = control
                current = end
            case UInt8(ascii: "t"):
                let control = lastQuad.map { reflect($0, about: current) } ?? current
                let end = try point()
                path.addQuadCurve(to: end, control: control)
                quad = control
                current = end
            case UInt8(ascii: "a"):
                let rx = try scanner.number(), ry = try scanner.number()
                let rotation = try scanner.number()
                let largeArc = try scanner.flag(), sweep = try scanner.flag()
                let end = try point()
                addArc(
                    to: path, from: current, to: end, rx: rx, ry: ry, rotation: rotation,
                    largeArc: largeArc, sweep: sweep)
                current = end
            case UInt8(ascii: "z"):
                path.closeSubpath()
                current = start
            default:
                throw ParseError(message: "Unsupported command \(Character(UnicodeScalar(command)))")
            }
            lastCubic = cubic
            lastQuad = quad
        }
        return path
    }

    private static func reflect(_ point: CGPoint, about center: CGPoint) -> CGPoint {
        CGPoint(x: 2 * center.x - point.x, y: 2 * center.y - point.y)
    }

    /// SVG's endpoint arc, by the implementation notes in SVG 1.1 F.6.5–F.6.6.
    private static func addArc(
        to path: CGMutablePath, from p0: CGPoint, to p1: CGPoint, rx rxIn: Double, ry ryIn: Double,
        rotation: Double, largeArc: Bool, sweep: Bool
    ) {
        if p0 == p1 { return }
        var rx = abs(rxIn), ry = abs(ryIn)
        if rx == 0 || ry == 0 {
            path.addLine(to: p1)
            return
        }
        let phi = rotation * .pi / 180
        let cosPhi = cos(phi), sinPhi = sin(phi)
        let dx = (p0.x - p1.x) / 2, dy = (p0.y - p1.y) / 2
        let x1p = cosPhi * dx + sinPhi * dy
        let y1p = -sinPhi * dx + cosPhi * dy

        // Scale radii up when they can't reach.
        let lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
        if lambda > 1 {
            rx *= lambda.squareRoot()
            ry *= lambda.squareRoot()
        }

        let numerator = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p
        let denominator = rx * rx * y1p * y1p + ry * ry * x1p * x1p
        var coefficient = (max(0, numerator) / denominator).squareRoot()
        if largeArc == sweep { coefficient = -coefficient }
        let cxp = coefficient * rx * y1p / ry
        let cyp = -coefficient * ry * x1p / rx
        let cx = cosPhi * cxp - sinPhi * cyp + (p0.x + p1.x) / 2
        let cy = sinPhi * cxp + cosPhi * cyp + (p0.y + p1.y) / 2

        func angle(_ ux: Double, _ uy: Double, _ vx: Double, _ vy: Double) -> Double {
            let dot = ux * vx + uy * vy
            let length = (ux * ux + uy * uy).squareRoot() * (vx * vx + vy * vy).squareRoot()
            var value = acos(max(-1, min(1, dot / length)))
            if ux * vy - uy * vx < 0 { value = -value }
            return value
        }
        let theta1 = angle(1, 0, (x1p - cxp) / rx, (y1p - cyp) / ry)
        var delta = angle((x1p - cxp) / rx, (y1p - cyp) / ry, (-x1p - cxp) / rx, (-y1p - cyp) / ry)
        if !sweep && delta > 0 { delta -= 2 * .pi }
        if sweep && delta < 0 { delta += 2 * .pi }

        let segments = max(1, Int((abs(delta) / (.pi / 2)).rounded(.up)))
        let step = delta / Double(segments)
        let handle = 4.0 / 3.0 * tan(step / 4)

        func pointOnEllipse(_ theta: Double) -> CGPoint {
            let x = rx * cos(theta), y = ry * sin(theta)
            return CGPoint(x: cx + cosPhi * x - sinPhi * y, y: cy + sinPhi * x + cosPhi * y)
        }
        func derivative(_ theta: Double) -> CGPoint {
            let x = -rx * sin(theta), y = ry * cos(theta)
            return CGPoint(x: cosPhi * x - sinPhi * y, y: sinPhi * x + cosPhi * y)
        }

        var theta = theta1
        for index in 0..<segments {
            let next = theta + step
            let from = pointOnEllipse(theta)
            let to = index == segments - 1 ? p1 : pointOnEllipse(next)
            let d0 = derivative(theta), d1 = derivative(next)
            path.addCurve(
                to: to,
                control1: CGPoint(x: from.x + handle * d0.x, y: from.y + handle * d0.y),
                control2: CGPoint(x: to.x - handle * d1.x, y: to.y - handle * d1.y))
            theta = next
        }
    }
}

private struct Tokens {
    let bytes: [UInt8]
    var index = 0

    init(_ bytes: [UInt8]) { self.bytes = bytes }

    var peek: UInt8? { index < bytes.count ? bytes[index] : nil }
    mutating func advance() { index += 1 }

    static func isCommand(_ byte: UInt8) -> Bool {
        switch byte | 0x20 {
        case UInt8(ascii: "m"), UInt8(ascii: "l"), UInt8(ascii: "h"), UInt8(ascii: "v"),
            UInt8(ascii: "c"), UInt8(ascii: "s"), UInt8(ascii: "q"), UInt8(ascii: "t"),
            UInt8(ascii: "a"), UInt8(ascii: "z"):
            return byte >= UInt8(ascii: "A")
        default:
            return false
        }
    }

    mutating func skipSeparators() {
        while let byte = peek,
            byte == UInt8(ascii: " ") || byte == UInt8(ascii: ",") || byte == 0x0A || byte == 0x0D
                || byte == 0x09
        {
            advance()
        }
    }

    /// An arc flag: a single 0 or 1, which may run straight into the next
    /// number (`a4 4 0 1010 10`).
    mutating func flag() throws -> Bool {
        skipSeparators()
        guard let byte = peek, byte == UInt8(ascii: "0") || byte == UInt8(ascii: "1") else {
            throw SVGPathData.ParseError(message: "Expected an arc flag at \(index)")
        }
        advance()
        return byte == UInt8(ascii: "1")
    }

    mutating func number() throws -> Double {
        skipSeparators()
        let startIndex = index
        if let sign = peek, sign == UInt8(ascii: "-") || sign == UInt8(ascii: "+") { advance() }
        var sawDot = false, sawDigit = false
        while let byte = peek {
            if byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9") {
                sawDigit = true
                advance()
            } else if byte == UInt8(ascii: ".") && !sawDot {
                sawDot = true
                advance()
            } else {
                break
            }
        }
        if let e = peek, e == UInt8(ascii: "e") || e == UInt8(ascii: "E"), sawDigit {
            advance()
            if let sign = peek, sign == UInt8(ascii: "-") || sign == UInt8(ascii: "+") { advance() }
            while let byte = peek, byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9") { advance() }
        }
        guard sawDigit, let value = Double(String(decoding: bytes[startIndex..<index], as: UTF8.self)) else {
            throw SVGPathData.ParseError(message: "Expected a number at \(startIndex)")
        }
        return value
    }
}

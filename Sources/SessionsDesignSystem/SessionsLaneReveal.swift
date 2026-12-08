import SwiftUI

/// The S's reveal: each lane fades in and draws on along the curve, from its
/// thin start to its heavy finish, thickening as it goes. The back lane leaves first and the
/// others follow a beat apart, like a staggered start on a track; each leans a
/// touch past its finish and settles, and the lead lane lands with a small
/// swell of weight. The same numbers as the web's `laneReveal.ts` and Android's
/// `SessionsLaneReveal.kt`.
enum SessionsLaneReveal {
    /// How long each lane takes to draw, and the beat between one lane and the next.
    static let duration: Double = 0.9
    static let stagger: Double = 0.1
    /// The spring the draw rides: damping ratio and natural frequency (per run).
    static let damping: Double = 0.6
    static let frequency: Double = 9
    /// How much of the spring's overshoot carries past the finish.
    static let lean: Double = 0.25
    /// A lane's weight when it leaves, against its full weight.
    static let startWeight: Double = 0.4
    /// The lead lane's landing swell: how much heavier, when it starts and for how long.
    static let swell: Double = 0.06
    static let swellAt: Double = 0.45
    static let swellFor: Double = 0.36
    /// The share of its draw a lane spends fading in.
    static let fadeFor: Double = 0.3

    /// The whole reveal, in seconds.
    static func length(lanes: Int) -> Double {
        Double(lanes - 1) * stagger + duration
    }

    /// Where lane `index` (back lane first) is `elapsed` seconds in: how much of
    /// its length is drawn (a little over 1 while it leans past its finish), its
    /// weight against its full weight, and how far it has faded in.
    static func at(index: Int, elapsed: Double, lanes: Int) -> (reach: Double, weight: Double, opacity: Double) {
        let started = elapsed - Double(index) * stagger
        let t = min(1, max(0, started / duration))
        let sprung = spring(t)
        let reach = sprung <= 1 ? sprung : 1 + (sprung - 1) * lean
        var weight = startWeight + (1 - startWeight) * (1 - pow(1 - t, 3))
        if index == lanes - 1 {
            let v = (started - duration * swellAt) / swellFor
            if v > 0, v < 1 { weight *= 1 + swell * sin(.pi * v) * (1 - v) }
        }
        let fade = min(1, t / fadeFor)
        return (reach, weight, fade * fade * (3 - 2 * fade))
    }

    /// A damped spring from 0 to 1, landing exactly at `t` = 1.
    private static func spring(_ t: Double) -> Double {
        if t >= 1 { return 1 }
        let wd = frequency * (1 - damping * damping).squareRoot()
        return 1 - exp(-damping * frequency * t)
            * (cos(wd * t) + (damping * frequency / wd) * sin(wd * t))
    }

    /// A lane's centre line in the unit square: x, y and width per sample.
    struct Spine {
        let points: [SIMD3<Double>]
        let along: [Double]
        let length: Double

        init(_ flat: [CGFloat]) {
            var points: [SIMD3<Double>] = []
            var index = 0
            while index + 2 < flat.count {
                points.append(SIMD3(Double(flat[index]), Double(flat[index + 1]), Double(flat[index + 2])))
                index += 3
            }
            var along: [Double] = [0]
            for i in 1..<points.count {
                let d = points[i] - points[i - 1]
                along.append(along[i - 1] + (d.x * d.x + d.y * d.y).squareRoot())
            }
            self.points = points
            self.along = along
            self.length = along.last ?? 0
        }

        /// The point `distance` along the line; past the finish it runs straight on.
        func point(at distance: Double) -> SIMD3<Double> {
            if distance >= length {
                let a = points[points.count - 2], b = points[points.count - 1]
                let d = b - a
                let k = (distance - length) / (d.x * d.x + d.y * d.y).squareRoot()
                return SIMD3(b.x + d.x * k, b.y + d.y * k, b.z)
            }
            var i = 1
            while along[i] < distance { i += 1 }
            let t = (distance - along[i - 1]) / (along[i] - along[i - 1])
            return points[i - 1] + (points[i] - points[i - 1]) * t
        }
    }

    /// The lane drawn `reach` of the way along `spine` at `weight` of its width,
    /// round at both ends, in `rect`. Empty before it has left.
    static func path(_ spine: Spine, reach: Double, weight: Double, in rect: CGRect) -> Path {
        let distance = spine.length * reach
        var centre: [SIMD3<Double>] = []
        for i in spine.points.indices where spine.along[i] < distance {
            centre.append(spine.points[i])
        }
        guard distance > 0.0005 else { return Path() }
        centre.append(spine.point(at: distance))
        guard centre.count >= 2 else { return Path() }

        let side = Double(min(rect.width, rect.height))
        func place(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: rect.minX + x * side, y: rect.minY + y * side)
        }
        let n = centre.count
        var left: [CGPoint] = [], right: [CGPoint] = []
        for i in 0..<n {
            let tangent = centre[min(n - 1, i + 1)] - centre[max(0, i - 1)]
            let tl = max((tangent.x * tangent.x + tangent.y * tangent.y).squareRoot(), 1e-9)
            let tx = tangent.x / tl, ty = tangent.y / tl
            let half = centre[i].z * weight / 2
            left.append(place(centre[i].x - ty * half, centre[i].y + tx * half))
            right.append(place(centre[i].x + ty * half, centre[i].y - tx * half))
        }
        return Path { path in
            path.addLines(left)
            // Round head, from the left edge over to the right.
            let head = centre[n - 1]
            let headAngle = atan2(left[n - 1].y - place(head.x, head.y).y, left[n - 1].x - place(head.x, head.y).x)
            path.addArc(center: place(head.x, head.y), radius: head.z * weight / 2 * side,
                        startAngle: .radians(headAngle), endAngle: .radians(headAngle - .pi), clockwise: true)
            for point in right.reversed() { path.addLine(to: point) }
            // Round tail, back to where it began.
            let tail = centre[0]
            let tailAngle = atan2(right[0].y - place(tail.x, tail.y).y, right[0].x - place(tail.x, tail.y).x)
            path.addArc(center: place(tail.x, tail.y), radius: tail.z * weight / 2 * side,
                        startAngle: .radians(tailAngle), endAngle: .radians(tailAngle - .pi), clockwise: true)
            path.closeSubpath()
        }
    }
}

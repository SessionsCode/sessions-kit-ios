import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Minimal ThumbHash support: decodes the average ("DC") color from a
/// base64-encoded ThumbHash string. We use this as the placeholder fill behind
/// a remote image while it loads — the representative color gives the same
/// "blurred preview" feel as a full ThumbHash reconstruction, without the cost
/// or risk of decoding every AC term for what are usually small avatars.
public enum ThumbHash {
    public static func averageColor(fromBase64 base64: String?) -> Color? {
        guard let base64,
              let data = Data(base64Encoded: base64) ?? Data(base64Encoded: padded(base64)),
              data.count >= 3 else { return nil }
        let bytes = [UInt8](data)
        // An all-zero hash ("AAAAAAA=") is an image with no hash, not a
        // colour: decoded, it's a saturated blue no picture is.
        guard bytes.contains(where: { $0 != 0 }) else { return nil }
        let header24 = Int(bytes[0]) | (Int(bytes[1]) << 8) | (Int(bytes[2]) << 16)
        let lDC = Double(header24 & 63) / 63
        let pDC = Double((header24 >> 6) & 63) / 31.5 - 1
        let qDC = Double((header24 >> 12) & 63) / 31.5 - 1

        // ThumbHash stores luminance/chrominance (L, P, Q); convert the DC
        // terms back to RGB using the reference transform.
        let blue = lDC - 2.0 / 3.0 * pDC
        let red = (3.0 * lDC - blue + qDC) / 2.0
        let green = red - qDC

        return Color(
            red: clamp(red),
            green: clamp(green),
            blue: clamp(blue)
        )
    }

    private static func clamp(_ value: Double) -> Double {
        min(1, max(0, value))
    }

    /// Restores `=` padding so non-padded base64 still decodes.
    private static func padded(_ value: String) -> String {
        let remainder = value.count % 4
        return remainder == 0 ? value : value + String(repeating: "=", count: 4 - remainder)
    }
}

#if canImport(UIKit)
extension ThumbHash {
    /// The whole ThumbHash, decoded: a ~32 pt blurred picture of the photo,
    /// for a placeholder big enough that the average colour alone reads as
    /// a flat block (a page's cover). Decoded once per hash and kept.
    /// The reference decoder (evanw/thumbhash `thumbHashToRGBA`).
    public static func image(fromBase64 base64: String?) -> UIImage? {
        guard let base64 else { return nil }
        if let kept = ThumbHashImageCache.cache.object(forKey: base64 as NSString) { return kept }
        guard let data = Data(base64Encoded: base64) ?? Data(base64Encoded: padded(base64)),
              data.count >= 5 else { return nil }
        let hash = [UInt8](data)
        guard hash.contains(where: { $0 != 0 }), let image = decode(hash) else { return nil }
        ThumbHashImageCache.cache.setObject(image, forKey: base64 as NSString)
        return image
    }

    private static func decode(_ hash: [UInt8]) -> UIImage? {
        let header24 = Int(hash[0]) | (Int(hash[1]) << 8) | (Int(hash[2]) << 16)
        let header16 = Int(hash[3]) | (Int(hash[4]) << 8)
        let lDC = Double(header24 & 63) / 63
        let pDC = Double((header24 >> 6) & 63) / 31.5 - 1
        let qDC = Double((header24 >> 12) & 63) / 31.5 - 1
        let lScale = Double((header24 >> 18) & 31) / 31
        let hasAlpha = (header24 >> 23) != 0
        let pScale = Double((header16 >> 3) & 63) / 63
        let qScale = Double((header16 >> 9) & 63) / 63
        let isLandscape = (header16 >> 15) != 0
        let lx = max(3, isLandscape ? (hasAlpha ? 5 : 7) : header16 & 7)
        let ly = max(3, isLandscape ? header16 & 7 : (hasAlpha ? 5 : 7))
        if hasAlpha, hash.count < 6 { return nil }
        let aDC = hasAlpha ? Double(hash[5] & 15) / 15 : 1
        let aScale = hasAlpha ? Double(hash[5] >> 4) / 15 : 0

        let acStart = hasAlpha ? 6 : 5
        var acIndex = 0
        func channel(_ nx: Int, _ ny: Int, _ scale: Double) -> [Double]? {
            var ac: [Double] = []
            for cy in 0..<ny {
                var cx = cy == 0 ? 1 : 0
                while cx * ny < nx * (ny - cy) {
                    let byte = acStart + (acIndex >> 1)
                    guard byte < hash.count else { return nil }
                    let nibble = (Int(hash[byte]) >> ((acIndex & 1) << 2)) & 15
                    ac.append((Double(nibble) / 7.5 - 1) * scale)
                    acIndex += 1
                    cx += 1
                }
            }
            return ac
        }
        guard let lAC = channel(lx, ly, lScale),
              let pAC = channel(3, 3, pScale * 1.25),
              let qAC = channel(3, 3, qScale * 1.25) else { return nil }
        let aAC = hasAlpha ? channel(5, 5, aScale) ?? [] : []

        let ratio = Double(isLandscape ? (hasAlpha ? 5 : 7) : header16 & 7)
            / Double(isLandscape ? header16 & 7 : (hasAlpha ? 5 : 7))
        guard ratio.isFinite, ratio > 0 else { return nil }
        let w = Int((ratio > 1 ? 32 : 32 * ratio).rounded())
        let h = Int((ratio > 1 ? 32 / ratio : 32).rounded())
        guard w > 0, h > 0 else { return nil }
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        let nx = max(lx, hasAlpha ? 5 : 3)
        let ny = max(ly, hasAlpha ? 5 : 3)
        var fx = [Double](repeating: 0, count: nx)
        var fy = [Double](repeating: 0, count: ny)
        var i = 0
        for y in 0..<h {
            for x in 0..<w {
                var l = lDC, p = pDC, q = qDC, a = aDC
                for cx in 0..<nx { fx[cx] = cos(.pi / Double(w) * (Double(x) + 0.5) * Double(cx)) }
                for cy in 0..<ny { fy[cy] = cos(.pi / Double(h) * (Double(y) + 0.5) * Double(cy)) }
                var j = 0
                for cy in 0..<ly {
                    var cx = cy == 0 ? 1 : 0
                    let fy2 = fy[cy] * 2
                    while cx * ly < lx * (ly - cy) {
                        l += lAC[j] * fx[cx] * fy2
                        j += 1; cx += 1
                    }
                }
                j = 0
                for cy in 0..<3 {
                    var cx = cy == 0 ? 1 : 0
                    let fy2 = fy[cy] * 2
                    while cx < 3 - cy {
                        let f = fx[cx] * fy2
                        p += pAC[j] * f
                        q += qAC[j] * f
                        j += 1; cx += 1
                    }
                }
                if hasAlpha, !aAC.isEmpty {
                    j = 0
                    for cy in 0..<5 {
                        var cx = cy == 0 ? 1 : 0
                        let fy2 = fy[cy] * 2
                        while cx < 5 - cy {
                            a += aAC[j] * fx[cx] * fy2
                            j += 1; cx += 1
                        }
                    }
                }
                let b = l - 2.0 / 3.0 * p
                let r = (3 * l - b + q) / 2
                let g = r - q
                let alpha = clamp(a)
                // Premultiplied, as the bitmap context below expects.
                rgba[i] = UInt8(clamp(r) * alpha * 255)
                rgba[i + 1] = UInt8(clamp(g) * alpha * 255)
                rgba[i + 2] = UInt8(clamp(b) * alpha * 255)
                rgba[i + 3] = UInt8(alpha * 255)
                i += 4
            }
        }
        let image: CGImage? = rgba.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            return context.makeImage()
        }
        return image.map { UIImage(cgImage: $0) }
    }
}

private enum ThumbHashImageCache {
    nonisolated(unsafe) static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 120
        return cache
    }()
}
#endif

import SwiftUI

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

import SwiftUI

extension Image {
    /// A brand's mark from `BrandGlyphs.xcassets` (`social-<platform>`),
    /// exported from the web's `brandGlyphs.ts` by `pnpm generate-brand-glyphs`:
    /// the music platforms an artist links, and the apps a share sheet sends to.
    public static func sessionsBrandGlyph(_ name: String) -> Image {
        Image(name, bundle: .module)
    }
}

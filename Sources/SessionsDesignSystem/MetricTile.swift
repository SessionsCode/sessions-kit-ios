import SwiftUI

/// A compact dashboard tile showing a large value with a caption and optional
/// icon. Used on the account home and challenge summaries.
public struct MetricTile: View {
    @Environment(\.brandTheme) private var brand

    private let value: String
    private let caption: String
    private let systemImage: String?
    private let tint: Color?

    public init(value: String, caption: String, systemImage: String? = nil, tint: Color? = nil) {
        self.value = value
        self.caption = caption
        self.systemImage = systemImage
        self.tint = tint
    }

    public var body: some View {
        let color = tint ?? brand.accentColor
        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.headline)
                    .foregroundStyle(color)
            }
            Text(value)
                .font(SessionsTypography.numberLarge)
                .foregroundStyle(.primary)
                .contentTransition(.numericText())
            Text(caption)
                .font(SessionsTypography.caption)
                .foregroundStyle(Color.sessionsSubduedText)
                .lineLimit(2)
        }
        // Fills the height a row gives it, content pinned to the top, so tiles
        // whose captions wrap differently still line up as one row (give the
        // row `.fixedSize(horizontal: false, vertical: true)`).
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(SessionsSpacing.lg)
        .background(
            brand.surfacePrimaryBackground,
            in: RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
                .stroke(brand.surfacePrimaryBorder.opacity(0.5), lineWidth: 0.5)
        }
    }
}

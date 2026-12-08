import SwiftUI

/// A circular progress indicator used for challenge completion. Renders a
/// track plus an accent-colored arc and an optional center label.
public struct ProgressRing<Label: View>: View {
    @Environment(\.brandTheme) private var brand

    private let progress: Double
    private let lineWidth: CGFloat
    private let label: Label

    public init(
        progress: Double,
        lineWidth: CGFloat = 8,
        @ViewBuilder label: () -> Label
    ) {
        self.progress = min(max(progress, 0), 1)
        self.lineWidth = lineWidth
        self.label = label()
    }

    public var body: some View {
        ZStack {
            Circle()
                .stroke(brand.accentColor.opacity(0.16), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    brand.accentColor,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.4), value: progress)
            label
        }
    }
}

public extension ProgressRing where Label == EmptyView {
    init(progress: Double, lineWidth: CGFloat = 8) {
        self.init(progress: progress, lineWidth: lineWidth) { EmptyView() }
    }
}

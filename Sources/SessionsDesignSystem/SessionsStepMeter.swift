import SwiftUI

/// How far along a multi-sheet flow is, as a thin segmented line: one segment
/// per step that asks something of the person, the steps done and the current
/// one filled in the accent colour. While the step is being submitted, its
/// segment runs as an indeterminate progress bar — a still, dimmer fill under
/// Reduce Motion. The web's `BookingProgress`.
///
/// Drawn along a bottom bar's top edge, end to end, in place of its hairline
/// (``SessionsActionBar/init(showsHairline:summary:action:)``), as an overlay:
/// it takes no layout, so the button under it never moves when it appears.
public struct SessionsStepMeter: View {
    let steps: Int
    let current: Int
    let busy: Bool
    let label: String

    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// `current` counts from 0. `label` names the meter for VoiceOver:
    /// "Step 1 of 2".
    public init(steps: Int, current: Int, busy: Bool = false, label: String) {
        self.steps = steps
        self.current = current
        self.busy = busy
        self.label = label
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<max(steps, 1), id: \.self) { index in
                segment(index)
            }
        }
        .frame(height: 2)
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityValue(busy ? Text(verbatim: "…") : Text(verbatim: ""))
    }

    private func segment(_ index: Int) -> some View {
        let filled = index <= current
        return Rectangle()
            // A step still to come keeps the bar's edge, as its hairline did.
            .fill(Color.sessionsSeparator)
            .overlay(alignment: .leading) {
                if index == current, busy {
                    if reduceMotion {
                        Rectangle().fill(brand.accentColor.opacity(0.6))
                    } else {
                        RunningBar(color: brand.accentColor)
                    }
                } else if filled {
                    Rectangle().fill(brand.accentColor)
                        .transition(.opacity)
                }
            }
            .clipped()
            .animation(reduceMotion ? nil : .easeOut(duration: 0.36), value: current)
    }
}

/// A bar that sweeps across its track and starts again, until it goes.
private struct RunningBar: View {
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            TimelineView(.animation) { timeline in
                let period = 1.1
                let phase = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
                // Eased like the web's cubic-bezier(0.4, 0, 0.2, 1).
                let eased = phase < 0.5 ? 2 * phase * phase : 1 - pow(-2 * phase + 2, 2) / 2
                Rectangle()
                    .fill(color)
                    .frame(width: proxy.size.width)
                    .offset(x: (eased * 2 - 1) * proxy.size.width)
            }
        }
    }
}

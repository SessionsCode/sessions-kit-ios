import Foundation

/// Facts on one line — "8 classes · Billed monthly", "Membership · The
/// Rig" — joined so a wrapped line never ends on its "·": a no-break space
/// goes before each dot, so the dot always rides with the fact before it.
/// By default each fact is also kept whole ("Use within 30 days" never
/// splits), so a narrow row breaks only between facts, as the web's price
/// board keeps each `MetaPart` on one line.
public enum FactLine {
    /// A no-break space, the dot, then an ordinary space a line may break at.
    public static let separator = "\u{00A0}· "

    /// The non-empty `parts`, in order, joined by ``separator``. With
    /// `keepingPartsWhole` false only the dot is held, for a line whose last
    /// fact is free text that should wrap (a business's name).
    public static func join(_ parts: [String?], keepingPartsWhole: Bool = true) -> String {
        parts
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { keepingPartsWhole ? whole($0) : $0 }
            .joined(separator: separator)
    }

    /// `text` with its spaces made no-break, so it stays on one line.
    public static func whole(_ text: String) -> String {
        text.replacingOccurrences(of: " ", with: "\u{00A0}")
    }
}

#if canImport(SwiftUI)
import SwiftUI

/// Facts that wrap between one another with a "·" only between two facts
/// on the same line — never a line that ends or starts on the dot, as the
/// web's `FactLine` and Android's `FactsLine` draw them. Each fact stays
/// whole ("Use within 3 months" never splits); one too wide for the row
/// wraps on its own line.
public struct FactsLineView: View {
    private let facts: [String]

    public init(_ facts: [String?]) {
        self.facts = facts
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    public var body: some View {
        FactsFlow {
            ForEach(Array(facts.enumerated()), id: \.offset) { index, fact in
                if index > 0 {
                    Text(verbatim: "·").accessibilityHidden(true)
                }
                Text(fact)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(facts.joined(separator: ", "))
    }
}

/// Lays out alternating facts and dots: a dot that would end a line or
/// start the next is left out (placed off the row), so a break replaces it.
private struct FactsFlow: Layout {
    var spacing: CGFloat = 5
    var lineSpacing: CGFloat = 1

    private struct Placement { var origin: CGPoint; var shown: Bool }

    private func arrange(_ sizes: [CGSize], width: CGFloat) -> ([Placement], CGSize) {
        var placements = Array(repeating: Placement(origin: .zero, shown: false), count: sizes.count)
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, widest: CGFloat = 0
        var index = 0
        while index < sizes.count {
            let fact = sizes[index]
            if index == 0 {
                placements[index] = Placement(origin: .zero, shown: true)
                x = fact.width; lineHeight = fact.height
                index += 1
                continue
            }
            // A dot, then its fact.
            let dot = sizes[index]
            let next = index + 1 < sizes.count ? sizes[index + 1] : .zero
            let needed = spacing + dot.width + spacing + next.width
            if x + needed <= width {
                placements[index] = Placement(origin: CGPoint(x: x + spacing, y: y), shown: true)
                placements[index + 1] = Placement(origin: CGPoint(x: x + spacing + dot.width + spacing, y: y), shown: true)
                x += needed
                lineHeight = max(lineHeight, next.height)
            } else {
                widest = max(widest, x)
                y += lineHeight + lineSpacing
                placements[index] = Placement(origin: .zero, shown: false)
                placements[index + 1] = Placement(origin: CGPoint(x: 0, y: y), shown: true)
                x = next.width; lineHeight = next.height
            }
            index += 2
        }
        widest = max(widest, x)
        return (placements, CGSize(width: widest, height: y + lineHeight))
    }

    private func sizes(_ subviews: Subviews, width: CGFloat) -> [CGSize] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        return arrange(sizes(subviews, width: width), width: width).1
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sized = sizes(subviews, width: bounds.width)
        let (placements, _) = arrange(sized, width: bounds.width)
        for (index, subview) in subviews.enumerated() {
            let placement = placements[index]
            if placement.shown {
                subview.place(
                    at: CGPoint(x: bounds.minX + placement.origin.x, y: bounds.minY + placement.origin.y),
                    proposal: ProposedViewSize(width: min(sized[index].width, bounds.width), height: nil)
                )
            } else {
                // A dropped dot: off the row and zero-sized, so nothing draws.
                subview.place(at: CGPoint(x: bounds.minX - 10_000, y: bounds.minY), proposal: .zero)
            }
        }
    }
}
#endif

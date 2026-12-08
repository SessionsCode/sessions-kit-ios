import SwiftUI
import SessionsDesignSystem
import SessionsVerticals
import SessionsModels

/// Tier cards comparing the operator's chosen passes and memberships: name and
/// pitch, the viewer's price (list price struck through when a rule lowered
/// it), a membership's cadence, a pass's session count (or "Unlimited"), time limit and per-session
/// cost, the comparison rows (✓ / – / text), and "Select" into that product.
/// Cards scroll sideways on a phone, the recommended tier badged.
struct PricingTableView: View {
    let config: PricingTableBlockConfig
    let context: HomeContext
    let actions: HomeBlockActions

    nonisolated static func hasContent(_ config: PricingTableBlockConfig?) -> Bool {
        !(config?.columns.isEmpty ?? true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            HomeBlockHeading(title: config.title.nonBlank ?? L10n.string("pricing.title"))
                .padding(.horizontal, SessionsSpacing.lg)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: SessionsSpacing.md) {
                    ForEach(Array(config.columns.enumerated()), id: \.element.id) { index, column in
                        PricingTierCard(
                            column: column,
                            features: config.features.map { feature in
                                (feature.label, feature.cells.indices.contains(index) ? feature.cells[index] : nil)
                            },
                            context: context
                        ) {
                            actions.onOpenProduct(column.id)
                        }
                        .containerRelativeFrame(.horizontal) { width, _ in
                            config.columns.count == 1 ? width - SessionsSpacing.lg * 2 : min(width * 0.78, 340)
                        }
                    }
                }
                .padding(.horizontal, SessionsSpacing.lg)
                // Room for the recommended badge above the first row.
                .padding(.top, SessionsSpacing.md)
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollClipDisabled()
        }
    }
}

private struct PricingTierCard: View {
    let column: PricingTableColumn
    let features: [(label: String, cell: PricingTableCell?)]
    let context: HomeContext
    let onSelect: @MainActor () -> Void
    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary

    private func price(_ cents: Int) -> String {
        Money.format(cents, currencyCode: context.currencyCode)
    }

    private var discounted: Bool { column.effectivePriceCents < column.priceCents }

    private var statPrimary: String? {
        if column.kind == .membership, let cycle = column.billingCycle {
            return L10n.allowance(sessionCount: column.sessionCount, cycle: cycle, vocabulary: vocabulary)
        }
        if column.kind == .pass {
            // No count is an unlimited pass.
            return column.sessionCount.map(vocabulary.productSessionCount) ?? vocabulary.productUnlimitedSessions
        }
        return nil
    }

    /// A pass's time limit, as the price board says it: "Use within 30
    /// days" / "Use by Mar 1". An unlimited pass always has one.
    private var validity: String? {
        guard column.kind == .pass else { return nil }
        return column.expiration?.validity(timeZone: context.timeZone)
    }

    /// "$22/session" for a multi-session pack — never for a free one, where it
    /// would only repeat the price.
    private var statPerSession: String? {
        guard column.kind == .pass, let count = column.sessionCount, count > 1,
              column.effectivePriceCents > 0 else { return nil }
        let perSession = Int((Double(column.effectivePriceCents) / Double(count)).rounded())
        return vocabulary.productPerSessionPrice(price(perSession))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                Text(column.name)
                    .font(SessionsTypography.rowTitleStrong)
                if let blurb = column.blurb.nonBlank {
                    Text(blurb)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.xs) {
                    if discounted {
                        Text(price(column.priceCents))
                            .font(SessionsTypography.rowSubtitle)
                            .strikethrough()
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                    Text(price(discounted ? column.effectivePriceCents : column.priceCents))
                        .font(SessionsTypography.numberLarge)
                    if column.kind == .membership, let cycle = column.billingCycle {
                        Text(L10n.cadence(cycle))
                            .font(SessionsTypography.rowSubtitle)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                }
                .accessibilityElement(children: .combine)
                if let statPrimary {
                    Text([statPrimary, validity, statPerSession].compactMap { $0 }.joined(separator: " · "))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
            if !features.isEmpty {
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    ForEach(Array(features.enumerated()), id: \.offset) { _, feature in
                        featureRow(label: feature.label, cell: feature.cell)
                    }
                }
            }
            Spacer(minLength: 0)
            Button(L10n.string("pricing.select"), action: onSelect)
                .buttonStyle(.sessions(column.highlight ? .primary : .secondary))
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .sessionsCardSurface()
        .overlay {
            if column.highlight {
                RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
                    .strokeBorder(brand.accentColor, lineWidth: 2)
            }
        }
        .overlay(alignment: .top) {
            if column.highlight {
                Pill(L10n.string("pricing.recommended"), prominent: true)
                    .offset(y: -SessionsSpacing.md)
            }
        }
    }

    @ViewBuilder
    private func featureRow(label: String, cell: PricingTableCell?) -> some View {
        let text = cell?.text.nonBlank
        let included = text != nil || (cell?.included ?? false)
        HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
            Text(label)
                .font(SessionsTypography.rowSubtitle)
                .foregroundStyle(included ? brand.surfacePrimaryText : Color.sessionsSubduedText)
            Spacer(minLength: SessionsSpacing.sm)
            if let text {
                Text(text)
                    .font(SessionsTypography.rowSubtitle.weight(.semibold))
                    .multilineTextAlignment(.trailing)
            } else {
                Image(systemName: included ? "checkmark" : "minus")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(included ? brand.accentTextColor : Color.sessionsSubduedText)
                    .accessibilityLabel(Text(included ? L10n.string("pricing.included") : L10n.string("pricing.notIncluded")))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

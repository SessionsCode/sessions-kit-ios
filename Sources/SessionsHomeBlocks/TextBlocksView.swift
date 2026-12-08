import SwiftUI
import SessionsDesignSystem
import SessionsModels

// The text-shaped blocks — rich text, the call-to-action banner, FAQ, and the
// stats strip — plus the pieces they share: a block heading, the block CTA
// button, the live countdown, and a small Markdown renderer.

// MARK: - Shared pieces

/// A block's section heading, inset to the page gutter.
/// Every home block's heading: the title, an optional subtitle under it, and
/// an optional trailing action ("See all", "Follow") on the title's baseline —
/// one shape on every block, in both buyer apps.
struct HomeBlockHeading<Accessory: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var accessory: Accessory

    var body: some View {
        SectionHeader(title, subtitle: subtitle) { accessory }
            .accessibilityElement(children: .contain)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension HomeBlockHeading where Accessory == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// A heading's trailing text action, in the brand's accent.
struct HomeBlockHeadingAction: View {
    let label: String
    let action: @MainActor () -> Void

    @Environment(\.brandTheme) private var brand

    var body: some View {
        Button(label, action: action)
            .font(SessionsTypography.caption.weight(.semibold))
            .foregroundStyle(brand.accentTextColor)
    }
}

extension Optional where Wrapped == String {
    /// The trimmed value, or nil when absent/blank — web's `title?.trim() || …`.
    var nonBlank: String? {
        guard let trimmed = self?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}

/// A block's call-to-action (rich text, banner). Routes through the same
/// `onCta` the hero uses, so every target kind lands where the hero's would.
struct BlockCtaButton: View {
    let cta: HeroCta
    let actions: HomeBlockActions

    var body: some View {
        Button(cta.label) { actions.onCta(cta) }
            .buttonStyle(.sessions(cta.variant == .secondary ? .secondary : .primary, fullWidth: false))
    }
}

/// A live countdown to `target`, ticking once a second. Renders nothing once
/// the instant has passed — the block around it still renders (web
/// `CountdownTimer`).
struct CountdownView: View {
    let target: Date
    @Environment(\.brandTheme) private var brand

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let remaining = Int(target.timeIntervalSince(timeline.date))
            if remaining > 0 {
                HStack(spacing: SessionsSpacing.sm) {
                    cell(remaining / 86_400, L10n.string("countdown.days"))
                    cell((remaining % 86_400) / 3_600, L10n.string("countdown.hours"))
                    cell((remaining % 3_600) / 60, L10n.string("countdown.minutes"))
                    cell(remaining % 60, L10n.string("countdown.seconds"))
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func cell(_ value: Int, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(String(format: "%02d", value))
                .font(SessionsTypography.numberMedium)
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
            Text(label)
                .font(SessionsTypography.caption)
                .foregroundStyle(Color.sessionsSubduedText)
        }
        .frame(minWidth: 52)
        .padding(.vertical, SessionsSpacing.sm)
        .background(brand.surfaceTertiaryBackground, in: RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous))
    }
}

/// Operator Markdown: inline styling (bold, italic, links) per line, with
/// `#` headings and `-`/`*` bullets drawn as such and blank lines splitting
/// paragraphs. Enough for the copy the block editors produce.
struct MarkdownText: View {
    let source: String

    private enum Line: Hashable {
        case heading(String)
        case bullet(String)
        case paragraph(String)
    }

    private var paragraphs: [[Line]] {
        var result: [[Line]] = []
        var current: [Line] = []
        for raw in source.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                if !current.isEmpty { result.append(current); current = [] }
                continue
            }
            if line.hasPrefix("#") {
                current.append(.heading(line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                current.append(.bullet(String(line.dropFirst(2))))
            } else {
                current.append(.paragraph(line))
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, lines in
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        view(for: line)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func view(for line: Line) -> some View {
        switch line {
        case .heading(let text):
            Text(Self.inline(text)).font(SessionsTypography.rowTitleStrong)
        case .bullet(let text):
            HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
                Text(verbatim: "•")
                Text(Self.inline(text))
            }
        case .paragraph(let text):
            Text(Self.inline(text))
        }
    }

    static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
    }
}

// MARK: - Rich text

/// "About us" copy with an optional image beside it (stacked on a phone, the
/// image first when it sits on the start side) and an optional CTA.
struct RichTextBlockView: View {
    let config: RichTextBlockConfig
    let context: HomeContext
    let actions: HomeBlockActions
    @Environment(\.brandTheme) private var brand

    nonisolated static func hasContent(_ config: RichTextBlockConfig?) -> Bool {
        config?.body.nonBlank != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            if let title = config.title.nonBlank {
                HomeBlockHeading(title: title)
            }
            if config.imageSide == .start { image }
            if let body = config.body.nonBlank {
                MarkdownText(source: body)
                    .font(.body)
            }
            if let cta = config.cta {
                BlockCtaButton(cta: cta, actions: actions)
                    .padding(.top, SessionsSpacing.xs)
            }
            if config.imageSide != .start { image }
        }
        .padding(.horizontal, SessionsSpacing.lg)
    }

    @ViewBuilder
    private var image: some View {
        if let image = config.image {
            RemoteImage(path: image.url, base: context.assetBaseURL, thumbHash: image.thumbhash)
                .aspectRatio(image.aspectRatio ?? 4.0 / 3.0, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous))
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Call to action banner

/// An accent-tinted announcement banner: heading, body, a live countdown
/// (hidden once it passes) and a button.
struct CallToActionBlockView: View {
    let config: CallToActionBlockConfig
    let actions: HomeBlockActions
    @Environment(\.brandTheme) private var brand

    nonisolated static func hasContent(_ config: CallToActionBlockConfig?) -> Bool {
        config?.heading.nonBlank != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            HomeBlockHeading(title: config.heading ?? "")
            if let body = config.body.nonBlank {
                Text(body)
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
            if let countdownTo = config.countdownTo {
                CountdownView(target: countdownTo.date)
            }
            if let cta = config.cta {
                BlockCtaButton(cta: cta, actions: actions)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(SessionsSpacing.lg)
        .background {
            RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
                .fill(brand.accentColor.opacity(0.1))
        }
        .overlay {
            RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
                .strokeBorder(brand.accentColor.opacity(0.25))
        }
        .padding(.horizontal, SessionsSpacing.lg)
    }
}

// MARK: - FAQ

/// Collapsible questions; each opens independently (visitors compare answers,
/// so opening one never closes another). Answers are Markdown.
struct FaqBlockView: View {
    let config: FaqBlockConfig
    @State private var open: Set<Int> = []
    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    nonisolated static func hasContent(_ config: FaqBlockConfig?) -> Bool {
        !(config?.items.isEmpty ?? true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            HomeBlockHeading(title: config.title.nonBlank ?? L10n.string("faq.title"))
            SessionsCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(config.items.enumerated()), id: \.offset) { index, item in
                        row(index: index, item: item)
                        if index < config.items.count - 1 {
                            Divider().padding(.leading, SessionsSpacing.lg)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, SessionsSpacing.lg)
    }

    private func row(index: Int, item: FaqItem) -> some View {
        let isOpen = open.contains(index)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy) {
                    if isOpen { open.remove(index) } else { open.insert(index) }
                }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.md) {
                    Text(item.question)
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(brand.surfacePrimaryText)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.sessionsSubduedText)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .padding(SessionsSpacing.lg)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOpen ? [.isSelected] : [])
            .accessibilityHint(Text(isOpen ? L10n.string("faq.collapse") : L10n.string("faq.expand")))
            if isOpen {
                MarkdownText(source: item.answer)
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .padding(.horizontal, SessionsSpacing.lg)
                    .padding(.bottom, SessionsSpacing.lg)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .clipped()
    }
}

// MARK: - Goal

/// Live progress toward a headcount target — "42 of 60 riders" over a bar (web
/// `GoalBlock`). The visible summary is hidden from VoiceOver; the bar is one
/// accessibility element whose value is the count (and "Goal reached" once
/// met), so the count is read once, not as a bare percentage. It
/// fills in once on appear (not under Reduce Motion) and stops at full when the
/// count passes the target.
struct GoalBlockView: View {
    let config: GoalBlockConfig
    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale
    @State private var shown = false

    nonisolated static func hasContent(_ config: GoalBlockConfig?) -> Bool {
        config != nil
    }

    private var target: Int { max(1, config.target) }
    private var current: Int { max(0, config.current) }
    private var fraction: Double { min(1, Double(current) / Double(target)) }
    private var reached: Bool { current >= target }

    private var progress: String {
        L10n.goalProgress(
            current.formatted(.number.locale(locale)),
            target.formatted(.number.locale(locale)),
            config.unitLabel.nonBlank ?? L10n.string("goal.defaultUnit")
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            if let heading = config.heading.nonBlank {
                HomeBlockHeading(title: heading)
            }
            if let subheading = config.subheading.nonBlank {
                Text(subheading)
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.md) {
                    Text(progress)
                        .font(SessionsTypography.numberMedium)
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityHidden(true)
                    if reached {
                        Text(L10n.string("goal.reached"))
                            .font(SessionsTypography.rowTitleStrong)
                            .foregroundStyle(brand.accentTextColor)
                            .accessibilityHidden(true)
                    } else if config.showPercent {
                        Text((Double(current * 100 / target) / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale)))
                            .font(SessionsTypography.rowTitleStrong)
                            .monospacedDigit()
                            .foregroundStyle(Color.sessionsSubduedText)
                            .accessibilityHidden(true)
                    }
                }
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        // Full width, slid back by what is left (as on web), so
                        // a small count keeps its round cap.
                        Capsule()
                            .fill(brand.accentColor)
                            .offset(x: -proxy.size.width * (1 - (shown ? fraction : 0)))
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 14)
                .accessibilityElement()
                .accessibilityLabel(config.heading.nonBlank ?? L10n.string("goal.progressLabel"))
                .accessibilityValue(reached ? "\(progress). \(L10n.string("goal.reached"))" : progress)
            }
            .sessionsCardSurface(padding: SessionsSpacing.lg)
        }
        .padding(.horizontal, SessionsSpacing.lg)
        .onAppear {
            guard !shown else { return }
            if reduceMotion {
                shown = true
            } else {
                withAnimation(.spring(duration: 0.9, bounce: 0)) { shown = true }
            }
        }
    }
}

// MARK: - Stats

/// A strip of value + label pairs ("1,200" / "members"), two per row.
struct StatsBlockView: View {
    let config: StatsBlockConfig
    @Environment(\.brandTheme) private var brand

    nonisolated static func hasContent(_ config: StatsBlockConfig?) -> Bool {
        !(config?.items.isEmpty ?? true)
    }

    private let columns = [
        GridItem(.flexible(), spacing: SessionsSpacing.md),
        GridItem(.flexible(), spacing: SessionsSpacing.md),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            if let title = config.title.nonBlank {
                HomeBlockHeading(title: title)
            }
            LazyVGrid(columns: columns, spacing: SessionsSpacing.md) {
                ForEach(Array(config.items.enumerated()), id: \.offset) { _, item in
                    VStack(spacing: SessionsSpacing.xs) {
                        Text(item.value)
                            .font(SessionsTypography.numberLarge)
                            .foregroundStyle(brand.accentTextColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text(item.label)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .sessionsCardSurface(padding: SessionsSpacing.md)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(.horizontal, SessionsSpacing.lg)
    }
}

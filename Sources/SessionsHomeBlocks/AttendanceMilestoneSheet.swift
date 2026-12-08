import SwiftUI
import SessionsDesignSystem
import SessionsVerticals

/// Where the account card's attendance-milestone (or goal) tile leads: the
/// buyer's count here, drawn large in a ring toward the next milestone, the
/// ladder of milestones with the ones they have reached filled in, their
/// goal ("Set a goal" / "Update goal", the web's account page has the same),
/// and one way forward — book the next session. A challenge's tile opens the
/// challenge instead; this is the lifetime count, which has no page of its
/// own.
struct AttendanceMilestoneSheet: View {
    let milestone: HomeAccountSummary.Milestone
    /// Their goal here, if they set one.
    let goal: AttendanceGoal?
    /// Saves (or, with nil, removes) their goal; nil while nobody is known
    /// to be signed in, which leaves the goal out.
    let onSaveGoal: ((AttendanceGoal?) -> Void)?
    let onBookNext: () -> Void

    @State private var editsGoal = false

    @Environment(\.brandTheme) private var brand
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .largeTitle) private var ringSize: CGFloat = 148
    @ScaledMetric(relativeTo: .body) private var stepSize: CGFloat = 40
    /// Sized to the content (ring, count, ladder, the pinned button) so the
    /// sheet doesn't open mostly empty; it grows with the text size, and
    /// `.large` stays a drag away.
    @ScaledMetric(relativeTo: .body) private var sheetHeight: CGFloat = 580

    /// The ladder up to two past the next milestone, so the next step reads
    /// as a step and the far end of the scale doesn't crowd the row.
    private var ladder: [Int] {
        let nextIndex = sessionMilestones.firstIndex(where: { $0 > milestone.done }) ?? sessionMilestones.count - 1
        return Array(sessionMilestones.prefix(min(sessionMilestones.count, nextIndex + 3)).suffix(6))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: SessionsSpacing.xl) {
                    ring
                    VStack(spacing: SessionsSpacing.xs) {
                        Text(milestone.complete ? L10n.string("homeAccount.goalMet") : L10n.homeAccountToGo(milestone.toGo))
                            .font(SessionsTypography.heroTitle)
                            .foregroundStyle(brand.surfacePrimaryText)
                        // Under way, "4 to go" and the ringed step on the
                        // ladder already name the next milestone; met, the
                        // one after it (nothing past the top of the ladder).
                        if milestone.complete, let next = sessionMilestones.first(where: { $0 > milestone.done }) {
                            Text(L10n.milestoneNextAt(next))
                                .font(SessionsTypography.body)
                                .monospacedDigit()
                                .foregroundStyle(brand.surfacePrimaryTextSubdued)
                                .multilineTextAlignment(.center)
                        }
                    }
                    steps
                    if onSaveGoal != nil {
                        Button {
                            editsGoal = true
                        } label: {
                            Text(L10n.string(goal == nil ? "goal.set" : "goal.update"))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.sessionsSecondary)
                    }
                }
                .padding(.horizontal, SessionsSpacing.xl)
                .padding(.vertical, SessionsSpacing.lg)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            // The one way forward stays pinned to the sheet's foot, inside
            // its edge, however tall the content above it grows.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button {
                    dismiss()
                    onBookNext()
                } label: {
                    Text(L10n.string("milestone.bookNext"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.sessionsPrimary)
                .padding(.horizontal, SessionsSpacing.xl)
                .padding(.top, SessionsSpacing.md)
                .padding(.bottom, SessionsSpacing.lg)
                .background(brand.surfacePrimaryBackground)
            }
            .background(brand.surfacePrimaryBackground)
            .navigationTitle(L10n.string("milestone.title"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $editsGoal) {
                if let onSaveGoal {
                    AttendanceGoalEditor(goal: goal) { goal in
                        onSaveGoal(goal)
                        editsGoal = false
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("milestone.done")) { dismiss() }
                }
            }
        }
        // The ring, headline, ladder and button don't all fit at half
        // height, so the sheet opens full.
        .presentationDetents([.height(sheetHeight), .large])
        .presentationDragIndicator(.visible)
    }

    /// The count, large, inside its ring toward the next milestone, with
    /// "attended" under it.
    private var ring: some View {
        ZStack {
            Circle().stroke(brand.accentColor.opacity(0.16), lineWidth: 12)
            Circle()
                .trim(from: 0, to: milestone.fraction)
                .stroke(brand.accentColor, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: SessionsSpacing.xxs) {
                Text("\(milestone.done)")
                    .font(.system(size: ringSize * 0.34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(brand.surfacePrimaryText)
                    .minimumScaleFactor(0.5)
                Text(L10n.string("milestone.attended"))
                    .font(SessionsTypography.caption.weight(.semibold))
                    .foregroundStyle(brand.accentTextColor)
            }
        }
        .frame(width: ringSize, height: ringSize)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(milestone.done) \(L10n.string("milestone.attended"))")
    }

    /// The milestones as a row of steps: reached ones filled with a check,
    /// the next one ringed in the accent, the ones after it quiet.
    private var steps: some View {
        HStack(spacing: 0) {
            ForEach(Array(ladder.enumerated()), id: \.element) { index, step in
                if index > 0 {
                    Rectangle()
                        .fill(step <= milestone.done ? brand.accentColor : brand.surfacePrimaryText.opacity(0.12))
                        .frame(height: 2)
                        .frame(maxWidth: .infinity)
                }
                stepMark(step)
            }
        }
        .padding(SessionsSpacing.lg)
        .background(
            brand.surfacePrimaryText.opacity(0.04),
            in: RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
        )
    }

    private func stepMark(_ step: Int) -> some View {
        let reached = step <= milestone.done
        let isNext = !reached && step == milestone.target
        return ZStack {
            Circle().fill(reached ? brand.accentColor : brand.surfacePrimaryBackground)
            if !reached {
                Circle().strokeBorder(
                    isNext ? brand.accentColor : brand.surfacePrimaryText.opacity(0.16),
                    lineWidth: isNext ? 2 : 1
                )
            }
            Text("\(step)")
                .font(SessionsTypography.caption.weight(.bold))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .foregroundStyle(
                    reached ? brand.accentOnColor : (isNext ? brand.accentTextColor : brand.surfacePrimaryTextSubdued)
                )
                .padding(SessionsSpacing.xxs)
        }
        .frame(width: stepSize, height: stepSize)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reached ? "\(step), \(L10n.string("milestone.reached"))" : "\(step)")
    }
}

/// Sets, changes or removes their goal: how many a period, and whether the
/// period is a week or a month — the web account page's goal sheet. Pushed
/// inside the milestone sheet; Save commits, Remove asks first.
struct AttendanceGoalEditor: View {
    let goal: AttendanceGoal?
    let onSave: (AttendanceGoal?) -> Void

    @Environment(\.brandTheme) private var brand
    @State private var count: Int
    @State private var cadence: AttendanceGoal.Cadence
    @State private var confirmation: ConfirmationRequest?

    init(goal: AttendanceGoal?, onSave: @escaping (AttendanceGoal?) -> Void) {
        self.goal = goal
        self.onSave = onSave
        _count = State(initialValue: goal?.count ?? AttendanceGoal.defaultCount)
        _cadence = State(initialValue: goal?.cadence ?? .week)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                Stepper(value: $count, in: 1...AttendanceGoal.maxCount) {
                    VStack(alignment: .leading, spacing: SessionsSpacing.xxs) {
                        Text(L10n.string("goal.label"))
                            .font(SessionsTypography.caption)
                            .foregroundStyle(brand.surfacePrimaryTextSubdued)
                        Text("\(count)")
                            .font(SessionsTypography.sectionTitle)
                            .monospacedDigit()
                            .foregroundStyle(brand.surfacePrimaryText)
                            .contentTransition(.numericText())
                    }
                }
                .sessionsAnimation(value: count)
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    Text(L10n.string("goal.period"))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(brand.surfacePrimaryTextSubdued)
                    Picker(L10n.string("goal.period"), selection: $cadence) {
                        Text(L10n.string("goal.weekly")).tag(AttendanceGoal.Cadence.week)
                        Text(L10n.string("goal.monthly")).tag(AttendanceGoal.Cadence.month)
                    }
                    .pickerStyle(.segmented)
                }
                if goal != nil {
                    Button(L10n.string("goal.remove")) {
                        confirmation = ConfirmationRequest(
                            title: L10n.string("goal.remove"),
                            message: L10n.string("goal.removeBody"),
                            confirmLabel: L10n.string("goal.remove"),
                            illustration: .remove,
                            tone: .neutral,
                            successMessage: L10n.string("goal.removed"),
                            failureMessage: L10n.string("goal.removed"),
                            perform: { onSave(nil) }
                        )
                    }
                    .buttonStyle(.sessionsSecondary)
                }
            }
            .padding(.horizontal, SessionsSpacing.xl)
            .padding(.vertical, SessionsSpacing.lg)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button {
                onSave(AttendanceGoal(count: count, cadence: cadence))
            } label: {
                Text(L10n.string("goal.save"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.sessionsPrimary)
            .padding(.horizontal, SessionsSpacing.xl)
            .padding(.top, SessionsSpacing.md)
            .padding(.bottom, SessionsSpacing.lg)
            .background(brand.surfacePrimaryBackground)
        }
        .background(brand.surfacePrimaryBackground)
        .navigationTitle(L10n.string(goal == nil ? "goal.set" : "goal.update"))
        .navigationBarTitleDisplayMode(.inline)
        .sessionsConfirmation($confirmation)
    }
}

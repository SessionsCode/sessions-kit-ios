import SwiftUI
import SessionsDesignSystem
import SessionsModels

// MARK: - Door age rule

extension L10n {
    /// The door age rule's copy (`Admission.xcstrings`), the web's
    /// `admissionAge` strings.
    enum Admission {
        /// "19+"; nil when the session sets no rule.
        static func chip(_ age: AdmissionAge) -> String? {
            age.minimumAge.map { L10n.string("admission.minimum \($0)", table: .admission) }
        }

        static var photoId: String { L10n.string("admission.photoId", table: .admission) }

        /// The line above the checkout checkbox, the web's prompt: "19+ ·
        /// Photo ID required at the door" (the separator is the same in every
        /// locale).
        static func prompt(age: Int) -> String {
            "\(chip(.minimum(age)) ?? "") · \(photoId)"
        }

        /// The checkout checkbox: the buyer alone, or their whole party.
        static func confirm(age: Int, party: Bool) -> String {
            party
                ? L10n.string("admission.confirm.party \(age)", table: .admission)
                : L10n.string("admission.confirm.one \(age)", table: .admission)
        }

        static var required: String { L10n.string("admission.confirm.required", table: .admission) }
    }
}

public extension View {
    /// Accepting an offered place on an 18+ / 19+ / 21+ session: joining the
    /// queue asked nothing, so the buyer of the place confirms the rule here.
    /// Draws nothing for a session without one.
    func admissionAgeOfferConfirmation(
        _ age: AdmissionAge,
        party: Bool,
        isPresented: Binding<Bool>,
        onConfirm: @escaping () -> Void
    ) -> some View {
        alert(
            age.minimumAge.map { L10n.Admission.prompt(age: $0) } ?? "",
            isPresented: isPresented
        ) {
            Button(L10n.string("bookingCard.acceptOffer"), action: onConfirm)
            Button(L10n.string("common.cancel"), role: .cancel) {}
        } message: {
            if let minimum = age.minimumAge {
                Text(L10n.Admission.confirm(age: minimum, party: party))
            }
        }
    }
}

/// A session's door age rule among its facts: the "19+" chip, and under it,
/// that photo ID is checked at the door. Draws nothing for a session without
/// a rule. `leading` sets other chips (the picker's "Few left") in the same
/// row ahead of the age chip, wrapping only when the row runs out, the ID
/// line under them all.
public struct AdmissionAgeFact: View {
    let age: AdmissionAge
    let leading: AnyView?

    public init(_ age: AdmissionAge) {
        self.age = age
        self.leading = nil
    }

    init(_ age: AdmissionAge, @ViewBuilder leading: () -> some View) {
        self.age = age
        self.leading = AnyView(leading())
    }

    public var body: some View {
        if let chip = L10n.Admission.chip(age) {
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                FlowLayout(spacing: SessionsSpacing.sm) {
                    if let leading {
                        leading
                    }
                    Pill(chip, systemImage: "person.text.rectangle")
                }
                Text(L10n.Admission.photoId)
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
            .accessibilityElement(children: .combine)
        } else if let leading {
            leading
        }
    }
}

/// The checkout's age-rule checkbox, in its own row above Pay. Unticked at
/// Pay (or refused by the server for it), the row turns critical and says why.
struct AdmissionAgeCheckbox: View {
    /// The rule itself, "19+ · Photo ID required at the door", above the box.
    let prompt: String
    let label: String
    @Binding var isOn: Bool
    let invalid: Bool

    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
            Text(prompt)
                .font(SessionsTypography.rowSubtitle.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            Toggle(isOn: $isOn) {
                Text(label)
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .toggleStyle(CheckboxToggleStyle(
                tint: brand.accentTextColor,
                idle: invalid ? Color.sessionsCriticalText : Color.sessionsSubduedText
            ))
            // The inline error is its own element; tie it to the box, and say
            // it aloud when a refused Pay raises it.
            .accessibilityHint(invalid ? L10n.Admission.required : "")

            if invalid {
                SessionsInlineError(L10n.Admission.required)
            }
        }
        .sessionsAnimation(value: invalid)
        .onChange(of: invalid) { _, isInvalid in
            guard isInvalid else { return }
            AccessibilityNotification.Announcement(L10n.Admission.required).post()
        }
    }
}

/// A checkbox, not a switch: the box leads its label, and the whole row taps.
private struct CheckboxToggleStyle: ToggleStyle {
    let tint: Color
    let idle: Color

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundStyle(configuration.isOn ? tint : idle)
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
                configuration.label
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

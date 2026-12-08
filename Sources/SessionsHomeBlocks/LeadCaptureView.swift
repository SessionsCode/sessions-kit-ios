import SwiftUI
import SessionsDesignSystem
import SessionsVerticals

/// Newsletter / free-pass signup: name + email into the business's mailing
/// list (`subscribeToMarketingEmails`), with the consent disclosure the server
/// records and, for a signed-out visitor, the bot challenge. Shown only while
/// the business collects email-marketing consent; swaps to the success
/// message once subscribed.
struct LeadCaptureView: View {
    let config: LeadCaptureBlockConfig
    let context: HomeContext
    /// The shared flows' host: the public client, the web origin the bot
    /// challenge loads from, and whether a viewer is signed in. Optional so a
    /// host that injects none simply hides the block.
    @Environment(VerticalsHost.self) private var host: VerticalsHost?
    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var name = ""
    @State private var email = ""
    @State private var token: String?
    @State private var challengeGeneration = 0
    @State private var submitting = false
    @State private var submitted = false
    @State private var error: String?

    nonisolated static func hasContent(_ config: LeadCaptureBlockConfig?, context: HomeContext) -> Bool {
        config != nil && context.emailMarketing?.collecting == true
    }

    /// The challenge applies to a signed-out visitor at a business whose
    /// platform armed one.
    private var siteKey: String? {
        guard host?.isSignedIn == false else { return nil }
        return context.botChallengeSiteKey.nonBlank
    }

    var body: some View {
        if let host {
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                HomeBlockHeading(title: config.title.nonBlank ?? L10n.string("lead.title"))
                if let body = config.body.nonBlank {
                    Text(body)
                        .font(SessionsTypography.rowSubtitle)
                }
                if submitted {
                    Label {
                        Text(config.successMessage.nonBlank ?? L10n.string("lead.success"))
                    } icon: {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(brand.positiveColor)
                    }
                    .font(SessionsTypography.rowTitle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .sessionsCardSurface()
                    .transition(.opacity)
                } else {
                    form(host)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, SessionsSpacing.lg)
            .animation(reduceMotion ? nil : .default, value: submitted)
            .animation(reduceMotion ? nil : .default, value: error)
        }
    }

    private func form(_ host: VerticalsHost) -> some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            SessionsFieldGroup([
                SessionsField(id: "lead.name", label: L10n.string("lead.name"), kind: .name, text: $name),
                SessionsField(id: "lead.email", label: L10n.string("lead.email"), kind: .email, text: $email),
            ])
            if let siteKey {
                BotChallengeView(origin: host.webOrigin, siteKey: siteKey) { token = $0 }
                    .id(challengeGeneration)
            }
            Text(L10n.leadDisclosure(
                businessName: context.businessName,
                descriptor: context.emailMarketing?.descriptor
            ))
            .font(SessionsTypography.caption)
            .foregroundStyle(Color.sessionsSubduedText)
            if let error {
                Text(error)
                    .font(SessionsTypography.caption)
                    .foregroundStyle(brand.criticalColor)
            }
            Button(config.buttonLabel.nonBlank ?? L10n.string("lead.button")) {
                Task { await submit(host) }
            }
            .buttonStyle(.sessions(.primary, isLoading: submitting))
            .disabled(submitting)
        }
    }

    private func submit(_ host: VerticalsHost) async {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            error = L10n.string("lead.emailRequired")
            return
        }
        error = nil
        submitting = true
        let outcome = await MarketingEmailSubscription.subscribe(
            client: context.businessHandle.map { host.businessClient(handle: $0) } ?? host.client,
            email: trimmed,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).nonBlankString,
            botChallengeToken: siteKey == nil ? nil : token
        )
        submitting = false
        switch outcome {
        case .subscribed:
            submitted = true
            Haptics.notify(.success)
        case .failed(let message):
            error = message ?? L10n.string("lead.genericError")
            // The token is single-use; arm a fresh challenge for the retry.
            if siteKey != nil {
                token = nil
                challengeGeneration += 1
            }
            Haptics.notify(.error)
        }
    }
}

private extension String {
    var nonBlankString: String? { isEmpty ? nil : self }
}

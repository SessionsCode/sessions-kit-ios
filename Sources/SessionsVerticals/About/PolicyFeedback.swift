import SwiftUI
import SessionsDesignSystem

// Loading and not-found states for the hosted policy screen, built
// on the shared design-system skeleton, error and empty primitives.

/// A policy document's shape while it loads: the title, then paragraphs under
/// section headings.
struct PolicySkeleton: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                SkeletonText(characters: 22, font: SessionsTypography.heroTitle)
                ForEach(0..<3, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                        SkeletonText(characters: 20, font: SessionsTypography.sectionTitle)
                            .padding(.top, SessionsSpacing.md)
                        SkeletonText(characters: 44, font: SessionsTypography.rowSubtitle, lines: 4)
                    }
                }
            }
            .padding(SessionsSpacing.lg)
        }
        .scrollDisabled(true)
        .accessibilityHidden(true)
    }
}

/// No hosted policy at this slug — the web serves the business's "Page not
/// found" here, so the copy is the same.
struct PolicyNotFoundState: View {
    let businessName: String?

    var body: some View {
        SessionsEmptyState(
            L10n.string("policy.notFound.heading", table: .about),
            message: businessName.map { String(format: L10n.string("policy.notFound.bodyWithBusiness %@", table: .about), $0) }
                ?? L10n.string("policy.notFound.body", table: .about),
            systemImage: "doc.questionmark"
        )
    }
}

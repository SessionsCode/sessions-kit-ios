import SwiftUI
import SessionsDesignSystem

/// A business's hosted policy — the native counterpart of the web's
/// `/@handle/policies/:slug` page: the document's own title, an "On this page"
/// contents list once it has enough sections, the Markdown body, and the date
/// its content last changed.
struct BusinessPolicyScreen: View {
    let handle: String
    let slug: String
    /// The link's label, shown as the title while the document loads.
    let label: String

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @State private var model: BusinessPolicyModel?
    /// What `model` was made for; a change makes a new one.
    @State private var modelKey: String?

    var body: some View {
        Group {
            switch model?.state ?? .loading {
            case .loading:
                PolicySkeleton()
            case .failed:
                SessionsErrorState { Task { await model?.load() } }
            case .notFound(let businessName):
                PolicyNotFoundState(businessName: businessName)
            case .loaded(let document):
                PolicyDocumentView(document: document)
                    .refreshable { await model?.load() }
            }
        }
        .navigationTitle(label)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .background(brand.surfaceSecondaryBackground)
        // Made on appear, not in the task, so a kept answer draws on the
        // first frame rather than after a skeleton.
        .onAppear { makeModel() }
        .task(id: slug) {
            await makeModel().load()
        }
    }

    @discardableResult
    private func makeModel() -> BusinessPolicyModel {
        if let model, modelKey == slug { return model }
        let model = BusinessPolicyModel(client: host.client, handle: handle, slug: slug)
        self.model = model
        modelKey = slug
        return model
    }
}

private struct PolicyDocumentView: View {
    let document: PolicyDocument

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                    if let title = document.title {
                        Text(PolicyMarkdown.inline(title))
                            .font(SessionsTypography.pageTitle)
                            .accessibilityAddTraits(.isHeader)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    let contents = document.contents
                    if contents.count >= PolicyDocument.contentsMinimumSections {
                        PolicyContents(headings: contents) { id in
                            withAnimation { proxy.scrollTo(id, anchor: .top) }
                        }
                    }

                    MarkdownBlocksView(blocks: document.blocks)

                    if let updatedAt = document.updatedAt {
                        // Below the document: the effective date is what a
                        // customer checks after reading. An explicit long date,
                        // never "today", so it reads the same a year later.
                        Text(String(
                            format: L10n.string("policy.updated %@", table: .about),
                            updatedAt.formatted(date: .long, time: .omitted)
                        ))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .padding(.top, SessionsSpacing.md)
                    }
                }
                .textSelection(.enabled)
                .padding(SessionsSpacing.lg)
            }
        }
    }
}

/// "On this page" — the document's sections, each scrolling to its heading.
private struct PolicyContents: View {
    let headings: [MarkdownBlock]
    let onSelect: (Int) -> Void

    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            Text(L10n.string("policy.contents", table: .about))
                .font(SessionsTypography.caption.weight(.semibold))
                .foregroundStyle(Color.sessionsSubduedText)
                .accessibilityAddTraits(.isHeader)
            ForEach(headings) { heading in
                if case .heading(_, let text) = heading.kind {
                    Button {
                        onSelect(heading.id)
                    } label: {
                        Text(PolicyMarkdown.inline(text))
                            .font(SessionsTypography.rowSubtitle)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(brand.accentTextColor)
                }
            }
        }
        .padding(SessionsSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.sessionsBackground,
            in: RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
        )
    }
}

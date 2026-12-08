import Foundation
import SwiftUI
import SessionsDesignSystem

/// One block of a Markdown document. Policies use headings, paragraphs and
/// lists (Sessions' defaults) and whatever a business writes itself, so the
/// block grammar covers CommonMark's common blocks; inline emphasis and links
/// are left to `AttributedString(markdown:)`.
struct MarkdownBlock: Identifiable, Sendable, Hashable {
    enum Kind: Sendable, Hashable {
        case heading(Int, String)
        case paragraph(String)
        case bullets([String])
        case numbered(start: Int, items: [String])
        case quote(String)
        case rule
    }

    /// The block's position in the document — stable, and what the contents
    /// list scrolls to.
    let id: Int
    let kind: Kind
}

enum PolicyMarkdown {
    /// The web's `splitLeadingTitle`: a leading `# Title` comes off the
    /// document so the contents list can render between it and the body.
    static func splitLeadingTitle(_ source: String) -> (title: String?, body: String) {
        let text = String(source.drop(while: \.isWhitespace))
        guard text.hasPrefix("# ") || text.hasPrefix("#\t") else { return (nil, text) }
        let firstBreak = text.firstIndex(of: "\n") ?? text.endIndex
        let title = text[text.index(after: text.startIndex)..<firstBreak]
            .trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return (nil, text) }
        let body = text[firstBreak...].drop(while: { $0 == "\n" })
        return (title, String(body))
    }

    static func parse(_ source: String) -> [MarkdownBlock] {
        var kinds: [MarkdownBlock.Kind] = []
        var paragraph: [String] = []
        var quote: [String] = []
        var list: (ordered: Bool, start: Int, items: [String])?

        func flushParagraph() {
            if !paragraph.isEmpty {
                kinds.append(.paragraph(paragraph.joined(separator: " ")))
                paragraph = []
            }
        }
        func flushQuote() {
            if !quote.isEmpty {
                kinds.append(.quote(quote.joined(separator: " ")))
                quote = []
            }
        }
        func flushList() {
            if let current = list {
                kinds.append(current.ordered
                    ? .numbered(start: current.start, items: current.items)
                    : .bullets(current.items))
                list = nil
            }
        }
        func flushAll() {
            flushParagraph()
            flushQuote()
            flushList()
        }

        for rawLine in source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                flushParagraph()
                flushQuote()
                continue
            }
            if let heading = heading(line) {
                flushAll()
                kinds.append(.heading(heading.level, heading.text))
                continue
            }
            if isRule(line) {
                flushAll()
                kinds.append(.rule)
                continue
            }
            if let item = bullet(line) {
                flushParagraph()
                flushQuote()
                if list?.ordered == false {
                    list?.items.append(item)
                } else {
                    flushList()
                    list = (false, 1, [item])
                }
                continue
            }
            if let item = numbered(line) {
                flushParagraph()
                flushQuote()
                if list?.ordered == true {
                    list?.items.append(item.text)
                } else {
                    flushList()
                    list = (true, item.number, [item.text])
                }
                continue
            }
            if line.hasPrefix(">") {
                flushParagraph()
                flushList()
                quote.append(String(line.dropFirst()).trimmingCharacters(in: .whitespaces))
                continue
            }
            // A lazy continuation of the last list item, while no blank line
            // has ended the list's paragraph.
            if var current = list, paragraph.isEmpty, rawLine.first?.isWhitespace == true,
               let last = current.items.last {
                current.items[current.items.count - 1] = last + " " + line
                list = current
                continue
            }
            flushList()
            flushQuote()
            paragraph.append(line)
        }
        flushAll()
        return kinds.enumerated().map { MarkdownBlock(id: $0.offset, kind: $0.element) }
    }

    private static func heading(_ line: String) -> (level: Int, text: String)? {
        let hashes = line.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(hashes) else { return nil }
        let rest = line.dropFirst(hashes)
        guard rest.first == " " || rest.first == "\t" else { return nil }
        var text = rest.trimmingCharacters(in: .whitespaces)
        // An optional closing run of `#`s.
        while text.hasSuffix("#") { text.removeLast() }
        return (hashes, text.trimmingCharacters(in: .whitespaces))
    }

    private static func isRule(_ line: String) -> Bool {
        let compact = line.filter { !$0.isWhitespace }
        guard compact.count >= 3, let first = compact.first, "-*_".contains(first) else { return false }
        return compact.allSatisfy { $0 == first }
    }

    private static func bullet(_ line: String) -> String? {
        guard let first = line.first, "-*+".contains(first) else { return nil }
        let rest = line.dropFirst()
        guard rest.first == " " || rest.first == "\t" else { return nil }
        return rest.trimmingCharacters(in: .whitespaces)
    }

    private static func numbered(_ line: String) -> (number: Int, text: String)? {
        let digits = line.prefix(while: \.isNumber)
        guard !digits.isEmpty, digits.count <= 9, let number = Int(digits) else { return nil }
        let rest = line.dropFirst(digits.count)
        guard let marker = rest.first, marker == "." || marker == ")" else { return nil }
        let after = rest.dropFirst()
        guard after.first == " " || after.first == "\t" else { return nil }
        return (number, after.trimmingCharacters(in: .whitespaces))
    }

    /// Inline Markdown — emphasis, code, links — for one block's text.
    static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
    }
}

/// Renders parsed Markdown blocks in the policy page's reading column, or —
/// `.inline` — inside a form, as a purchase page's contract or a
/// registration contract, where the web's `Markdown` draws the same blocks.
struct MarkdownBlocksView: View {
    enum Scale: Sendable { case document, inline }

    let blocks: [MarkdownBlock]
    var scale: Scale = .document

    @Environment(\.brandTheme) private var brand

    /// A business's own Markdown, parsed whole: a leading `# Title` stays a
    /// heading here, as the web renders it.
    init(markdown: String, scale: Scale) {
        self.blocks = PolicyMarkdown.parse(markdown)
        self.scale = scale
    }

    init(blocks: [MarkdownBlock], scale: Scale = .document) {
        self.blocks = blocks
        self.scale = scale
    }

    private var bodyFont: Font { scale == .document ? .body : .callout }

    var body: some View {
        VStack(alignment: .leading, spacing: scale == .document ? SessionsSpacing.md : SessionsSpacing.sm) {
            ForEach(blocks) { block in
                view(for: block)
                    .id(block.id)
            }
        }
    }

    @ViewBuilder
    private func view(for block: MarkdownBlock) -> some View {
        switch block.kind {
        case .heading(let level, let text):
            Text(PolicyMarkdown.inline(text))
                .font(font(forHeading: level))
                .foregroundStyle(Color.primary)
                .padding(.top, level <= 2 && scale == .document ? SessionsSpacing.md : SessionsSpacing.xs)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .paragraph(let text):
            Text(PolicyMarkdown.inline(text))
                .font(bodyFont)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .bullets(let items):
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    listRow(marker: "•", text: item)
                }
            }
        case .numbered(let start, let items):
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    listRow(marker: "\(start + index).", text: item)
                }
            }
        case .quote(let text):
            Text(PolicyMarkdown.inline(text))
                .font(bodyFont)
                .foregroundStyle(Color.sessionsSubduedText)
                .padding(.leading, SessionsSpacing.md)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(Color.sessionsSeparator)
                        .frame(width: 3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
        case .rule:
            Divider()
        }
    }

    private func listRow(marker: String, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
            Text(marker)
                .font(bodyFont)
                .foregroundStyle(Color.sessionsSubduedText)
                .monospacedDigit()
            Text(PolicyMarkdown.inline(text))
                .font(bodyFont)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func font(forHeading level: Int) -> Font {
        switch (scale, level) {
        case (.document, 1): SessionsTypography.pageTitle
        case (.document, 2), (.inline, 1): SessionsTypography.sectionTitle
        default: SessionsTypography.rowTitleStrong
        }
    }
}

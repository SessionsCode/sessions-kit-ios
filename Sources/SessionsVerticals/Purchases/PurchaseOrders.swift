import SwiftUI
#if canImport(QuickLook)
import QuickLook
#endif
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

// MARK: - Receipt PDF

/// An order's receipt as a PDF on the phone. The link needs the viewer's
/// session, which Safari doesn't have, so the app fetches it with its own
/// client, writes it under `Receipts/` in the temporary directory, and Quick
/// Look shows it — Share, Save to Files and Print from there. The twin of
/// `TicketPdfFile`.
enum ReceiptPdfFile {
    static var directory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Receipts", isDirectory: true)
    }

    /// `Receipts/<server's filename>`, or `Receipts/receipt.pdf` when it names
    /// none or names something that isn't a PDF.
    static func file(named filename: String?) -> URL {
        let name = filename.flatMap { $0.lowercased().hasSuffix(".pdf") ? $0 : nil } ?? "receipt.pdf"
        return directory.appendingPathComponent(name, isDirectory: false)
    }

    static func download(_ link: String, client: GraphQLClient) async throws -> URL {
        guard let url = client.absoluteLink(link) else { throw URLError(.badURL) }
        let (data, filename) = try await client.download(url)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = file(named: filename)
        try data.write(to: file, options: .atomic)
        return file
    }
}

/// Fetches a receipt and holds it for Quick Look, for a row or a fact that
/// opens one. Pair with ``View/receiptPreview(_:)``.
@MainActor
@Observable
final class ReceiptOpener {
    private(set) var isOpening = false
    var file: URL?
    var failed = false

    @ObservationIgnored fileprivate var client: GraphQLClient?

    func open(_ link: String) {
        guard !isOpening, let client else { return }
        isOpening = true
        Task {
            defer { isOpening = false }
            do {
                file = try await ReceiptPdfFile.download(link, client: client)
            } catch {
                if !error.isCancellation { failed = true }
            }
        }
    }
}

private struct ReceiptPreviewModifier: ViewModifier {
    @Bindable var opener: ReceiptOpener
    @Environment(VerticalsHost.self) private var host

    func body(content: Content) -> some View {
        content
            #if canImport(QuickLook) && os(iOS)
            .quickLookPreview($opener.file)
            #endif
            .toast(Binding(
                get: { opener.failed ? .critical(L10n.string("orders.receiptFailed", table: .account)) : nil },
                set: { if $0 == nil { opener.failed = false } }
            ))
            .onAppear { opener.client = host.client }
    }
}

extension View {
    /// Shows the receipt `opener` fetched in Quick Look, and says so when it
    /// couldn't be fetched.
    func receiptPreview(_ opener: ReceiptOpener) -> some View {
        modifier(ReceiptPreviewModifier(opener: opener))
    }
}

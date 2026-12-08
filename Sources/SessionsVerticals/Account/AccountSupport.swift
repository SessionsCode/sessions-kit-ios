import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// The failure a destructive `perform` throws: the server's message, shown
/// as the failure toast's second line.
func accountFailure(_ message: String?) -> Error {
    UserFacingError(message ?? L10n.string("common.genericError", table: .account))
}

// MARK: - Rows

/// A settings section, in one shape everywhere: the heading, its card, then
/// at most one short line under the card that explains it — the grouped
/// list's footer, never help text both above and below a control.
struct AccountSection<Content: View, Accessory: View>: View {
    let title: String
    let description: String?
    @ViewBuilder let accessory: () -> Accessory
    @ViewBuilder let content: () -> Content

    init(
        _ title: String,
        description: String? = nil,
        @ViewBuilder accessory: @escaping () -> Accessory = { EmptyView() },
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.description = description
        self.accessory = accessory
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            SectionHeader(title) { accessory() }
            content()
            if let description {
                AccountSectionFooter(description)
            }
        }
        // A section that hides itself (Connected apps, Family) leaves no gap.
        .modifier(SelfHidingSectionPadding())
    }
}

public extension EnvironmentValues {
    /// The surface behind account settings, for the pages it pushes
    /// (Communication) to wear the same; nil for the brand's secondary
    /// surface.
    @Entry var accountPageBackground: Color? = nil
}

/// The line under a settings card that explains it.
struct AccountSectionFooter: View {
    let text: String
    var tone: Color = .sessionsSubduedText

    init(_ text: String, tone: Color = .sessionsSubduedText) {
        self.text = text
        self.tone = tone
    }

    var body: some View {
        Text(text)
            .font(SessionsTypography.caption)
            .foregroundStyle(tone)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, SessionsSpacing.md)
    }
}

/// An action as the last row of a settings card — Add a passkey, Add card,
/// Sign out — in the accent (or critical) colour, rather than a full-width
/// button stacked under the card.
public struct AccountActionRow: View {
    public enum Tone: Sendable { case accent, critical, standard }

    let title: String
    let systemImage: String?
    let tone: Tone
    let isLoading: Bool

    @Environment(\.brandTheme) private var brand
    @Environment(\.isEnabled) private var isEnabled

    public init(_ title: String, systemImage: String? = nil, tone: Tone = .accent, isLoading: Bool = false) {
        self.title = title
        self.systemImage = systemImage
        self.tone = tone
        self.isLoading = isLoading
    }

    public var body: some View {
        HStack(spacing: SessionsSpacing.md) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.body.weight(.semibold))
                    .frame(width: 24)
            }
            Text(title)
                .font(SessionsTypography.rowTitle)
            Spacer(minLength: SessionsSpacing.sm)
            if isLoading { ProgressView().controlSize(.small) }
        }
        .foregroundStyle(color.opacity(isEnabled ? 1 : 0.4))
        .padding(SessionsSpacing.md)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private var color: Color {
        switch tone {
        case .accent: brand.accentTextColor
        case .critical: .sessionsCriticalText
        case .standard: brand.surfacePrimaryText
        }
    }
}

/// A divider between rows of a settings card, inset past a leading icon.
public struct AccountRowDivider: View {
    var inset: CGFloat

    public init(inset: CGFloat = 52) { self.inset = inset }

    public var body: some View {
        Divider().padding(.leading, inset)
    }
}

/// The "…" that opens a row's actions menu, with the 44-point target the
/// platform asks for. The menu itself carries the row-specific label
/// ("Actions for Visa •••• 4242").
struct AccountRowMenuLabel: View {
    var body: some View {
        Image(systemName: "ellipsis")
            .foregroundStyle(Color.sessionsSubduedText)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}

/// A tappable row that pushes another settings page.
struct AccountLinkRow: View {
    let title: String
    let subtitle: String?
    let systemImage: String

    @Environment(\.brandTheme) private var brand

    init(_ title: String, subtitle: String? = nil, systemImage: String) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
    }

    var body: some View {
        HStack(spacing: SessionsSpacing.md) {
            Image(systemName: systemImage)
                .frame(width: 24)
                .foregroundStyle(brand.accentTextColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(SessionsTypography.rowTitle)
                    .foregroundStyle(brand.surfacePrimaryText)
                if let subtitle {
                    Text(subtitle)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: SessionsSpacing.sm)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.sessionsSubduedText)
        }
        .padding(SessionsSpacing.md)
        .contentShape(Rectangle())
    }
}

/// Skeleton rows inside one card, standing in for a list still loading:
/// the rows' own title and subtitle line boxes.
struct AccountSkeletonList: View {
    var rows = 3

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { index in
                VStack(alignment: .leading, spacing: 2) {
                    SkeletonText(characters: 18, font: SessionsTypography.rowTitle)
                    SkeletonText(characters: 26, font: SessionsTypography.caption)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(SessionsSpacing.md)
                if index < rows - 1 { Divider() }
            }
        }
        .sessionsCardSurface(padding: 0)
        .accessibilityElement(children: .ignore)
    }
}

/// The empty state inside a list: the shared compact empty state.
struct AccountEmptyState: View {
    let systemImage: String
    let heading: String
    let subheading: String?

    var body: some View {
        SessionsEmptyState(heading, message: subheading, systemImage: systemImage, compact: true) { EmptyView() }
    }
}

/// The error state for a page whose query failed before anything loaded.
struct AccountErrorState: View {
    let retry: @MainActor () -> Void

    var body: some View {
        SessionsErrorState(retry: retry)
    }
}

enum AccountDates {
    /// "Today · 3:45 PM", "Yesterday · 9:02 AM", or a medium date and time.
    static func relativeDateTime(_ date: Date, now: Date = .now) -> String {
        let calendar = Calendar.current
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDateInToday(date) { return "\(L10n.string("common.dates.today", table: .account)) · \(time)" }
        if calendar.isDateInYesterday(date) { return "\(L10n.string("common.dates.yesterday", table: .account)) · \(time)" }
        return "\(date.formatted(date: .abbreviated, time: .omitted)) · \(time)"
    }

    /// "Today", "Yesterday", or a medium date.
    static func relativeDate(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return L10n.string("common.dates.today", table: .account) }
        if calendar.isDateInYesterday(date) { return L10n.string("common.dates.yesterday", table: .account) }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}

extension String {
    var accountNilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

extension View {
    /// An inline navigation title on iOS; the platform default elsewhere.
    func accountInlineTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    func accountPhoneField() -> some View {
        #if os(iOS)
        keyboardType(.phonePad).textContentType(.telephoneNumber)
        #else
        self
        #endif
    }

    func accountEmailField() -> some View {
        #if os(iOS)
        keyboardType(.emailAddress).textContentType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
        #else
        self
        #endif
    }

    func accountNoAutocapitalization() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.never)
        #else
        self
        #endif
    }
}

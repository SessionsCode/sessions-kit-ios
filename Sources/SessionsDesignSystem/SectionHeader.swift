import SwiftUI

public struct SectionHeader<Accessory: View>: View {
    private let title: String
    private let subtitle: String?
    private let accessory: Accessory

    public init(
        _ title: String,
        subtitle: String? = nil,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.title = title
        self.subtitle = subtitle
        self.accessory = accessory()
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                Text(title)
                    // The brand's own heading font where it has one loaded.
                    .brandHeadingFont(SessionsTypography.sectionTitle, style: .title3, weight: .semibold)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
            Spacer(minLength: SessionsSpacing.sm)
            accessory
        }
    }
}

public extension SectionHeader where Accessory == EmptyView {
    init(_ title: String, subtitle: String? = nil) {
        self.init(title, subtitle: subtitle) { EmptyView() }
    }
}

// MARK: - Self-hiding sections

public extension EnvironmentValues {
    /// The space a section that hides itself when it has nothing to show
    /// (balances due, my teams, waiting polls) puts under itself while it
    /// shows. A host that stacks such sections with `spacing: 0` sets this,
    /// so a hidden one leaves no gap; 0 (the default) leaves the host's own
    /// stack spacing to do it.
    @Entry var selfHidingSectionSpacing: CGFloat = 0
}

public extension View {
    /// See ``SwiftUI/EnvironmentValues/selfHidingSectionSpacing``.
    func selfHidingSectionSpacing(_ spacing: CGFloat) -> some View {
        environment(\.selfHidingSectionSpacing, spacing)
    }
}

/// Applies ``SwiftUI/EnvironmentValues/selfHidingSectionSpacing`` under a
/// section's shown content.
public struct SelfHidingSectionPadding: ViewModifier {
    @Environment(\.selfHidingSectionSpacing) private var spacing
    public init() {}
    public func body(content: Content) -> some View {
        content.padding(.bottom, spacing)
    }
}

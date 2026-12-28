import SwiftUI

/// The leading-time layout every schedule row shares: the start (and end)
/// time in a column beside the session's details.
///
/// The column grows with Dynamic Type — a fixed 68 pt column truncated
/// "12:00 PM" to "12:0…" as text got larger. At the accessibility sizes even a
/// grown column leaves the details a sliver of the row, so the time moves
/// above the details and both get the full width.
///
/// Trailing content (a price, counts, the chevron) stays outside this layout,
/// beside it, so it keeps its place at every size.
public struct ScheduleTimeLayout<Time: View, Details: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var timeColumnWidth: CGFloat = ScheduleTimeLayoutMetrics.timeColumnWidth

    private let alignment: VerticalAlignment
    private let time: Time
    private let details: Details

    public init(
        alignment: VerticalAlignment = .center,
        @ViewBuilder time: () -> Time,
        @ViewBuilder details: () -> Details
    ) {
        self.alignment = alignment
        self.time = time()
        self.details = details()
    }

    public var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                time
                details
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(alignment: alignment, spacing: SessionsSpacing.md) {
                time
                    .frame(width: timeColumnWidth, alignment: .leading)
                details
            }
        }
    }
}

/// The start and end time for ``ScheduleTimeLayout``'s column, held to one
/// line each: "12:00 PM" shrinks a little before it would wrap to "12:00 P /
/// M" in the column's width. Every app's schedule row draws this.
public struct ScheduleTimeColumn: View {
    private let start: Date
    private let end: Date?
    private let tint: Color?
    private let endColor: Color
    @Environment(\.timeZone) private var timeZone

    /// `endColor` is the end time's ink: subdued, or the primary text on a
    /// tinted row (a booked row's wash), where subdued grey drops under 4.5:1.
    public init(start: Date, end: Date?, tint: Color? = nil, endColor: Color = .sessionsSubduedText) {
        self.start = start
        self.end = end
        self.tint = tint
        self.endColor = endColor
    }

    public var body: some View {
        // In the app's language, as every other place a session's time is
        // written: "16 h 30" in French (``SessionsDateFormat``).
        VStack(alignment: .leading, spacing: 2) {
            Text(SessionsDateFormat.time(start, timeZone: timeZone))
                .font(.subheadline.weight(.bold))
                .foregroundStyle(tint ?? Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if let end {
                Text(SessionsDateFormat.time(end, timeZone: timeZone))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(endColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
    }
}

/// The divider between ``ScheduleTimeLayout`` rows. Beside the time column it
/// starts where the column ends; once the time sits above the details it runs
/// from the row's own leading padding.
public struct ScheduleRowDivider: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var timeColumnWidth: CGFloat = ScheduleTimeLayoutMetrics.timeColumnWidth

    private let rowPadding: CGFloat

    /// - Parameter rowPadding: the leading padding of the rows it separates.
    public init(rowPadding: CGFloat = SessionsSpacing.lg) {
        self.rowPadding = rowPadding
    }

    public var body: some View {
        Divider()
            .padding(.leading, dynamicTypeSize.isAccessibilitySize ? rowPadding : rowPadding + timeColumnWidth)
    }
}

/// Whether text at the current size should wrap rather than hold to one line.
/// Rows keep secondary lines (instructors, location) to one line normally;
/// at the accessibility sizes one line holds a word or two, so they wrap.
public extension DynamicTypeSize {
    var scheduleLineLimit: Int? { isAccessibilitySize ? nil : 1 }
}

enum ScheduleTimeLayoutMetrics {
    static let timeColumnWidth: CGFloat = 68
}

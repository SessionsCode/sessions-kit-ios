import SwiftUI
import SessionsDesignSystem
import SessionsVerticals

/// "Find us": the location's name and address, the block's description (or
/// the location's own), its weekly hours, a map when the operator asked for
/// one and the location has coordinates, and "Open in Maps" — drawn by the
/// same `PublicLocationCard` the locations block uses, as on the web.
struct LocationBlockView: View {
    let config: LocationBlockConfig
    let actions: HomeBlockActions
    var phone: String? = nil

    nonisolated static func hasContent(_ config: LocationBlockConfig?) -> Bool {
        guard let config else { return false }
        return config.location != nil
            || (config.blurb ?? config.location?.description).nonBlank != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            HomeBlockHeading(title: config.title.nonBlank ?? L10n.string("location.title"))
            PublicLocationCard(
                name: config.location?.name,
                address: config.location?.address,
                latitude: config.location?.latitude,
                longitude: config.location?.longitude,
                description: config.blurb ?? config.location?.description,
                hours: WeeklyHoursFormat.lines(
                    (config.location?.hours ?? []).weeklyHoursDays,
                    closedLabel: L10n.string("location.closed")
                ),
                showMap: config.showMap,
                phone: phone,
                onOpenURL: actions.onOpenURL
            )
        }
        .padding(.horizontal, SessionsSpacing.lg)
    }
}

extension [WeeklyHoursDay] {
    /// The wire days in the shape the shared formatter reads.
    var weeklyHoursDays: [WeeklyHoursFormat.Day] {
        map { day in (day: day.day.rawValue, ranges: day.ranges.map { (open: $0.open, close: $0.close) }) }
    }
}

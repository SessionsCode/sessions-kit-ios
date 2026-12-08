import SwiftUI
import SessionsDesignSystem

/// Client-side schedule filters mirroring the web schedule's filter menu:
/// location, activity type, and staff. Empty sets mean "no filter".
public struct ScheduleFilters: Equatable, Sendable {
    public var locations: Set<String> = []
    public var activities: Set<String> = []
    public var staff: Set<String> = []

    public init() {}

    public var isActive: Bool { !locations.isEmpty || !activities.isEmpty || !staff.isEmpty }

    public var count: Int { locations.count + activities.count + staff.count }

    /// Whether `row` passes the filters. The location facet keys on names;
    /// on per-location pages the header's place switcher filters by id
    /// instead (`PublicLocationPages.scheduleShows`), and the facet is hidden.
    public func matches(_ row: ScheduleSession) -> Bool {
        let locationOK = locations.isEmpty || (row.locationName.map(locations.contains) ?? false)
        let activityOK = activities.isEmpty || (row.activityName.map(activities.contains) ?? false)
        let staffOK = staff.isEmpty || row.instructorNames.contains(where: staff.contains)
        return locationOK && activityOK && staffOK
    }

    /// A staff filter option carrying enough to render an avatar.
    public struct StaffOption: Identifiable, Hashable, Sendable {
        public let name: String
        public let avatarURL: URL?
        public let thumbHash: String?
        public var id: String { name }

        public init(name: String, avatarURL: URL?, thumbHash: String?) {
            self.name = name
            self.avatarURL = avatarURL
            self.thumbHash = thumbHash
        }
    }

    /// Available options derived from the currently loaded sessions.
    public struct Options: Sendable {
        public let locations: [String]
        public let activities: [String]
        public let staff: [StaffOption]

        public init(locations: [String], activities: [String], staff: [StaffOption]) {
            self.locations = locations
            self.activities = activities
            self.staff = staff
        }

        /// The options `rows` offer. `includeLocations` is off on per-location
        /// pages, where the place switcher owns location.
        public init(rows: [ScheduleSession], includeLocations: Bool) {
            // Staff keyed by name, keeping the first photo seen.
            var staffByName: [String: StaffOption] = [:]
            for instructor in rows.flatMap(\.instructors) where staffByName[instructor.name] == nil {
                staffByName[instructor.name] = StaffOption(
                    name: instructor.name,
                    avatarURL: instructor.photoURL,
                    thumbHash: instructor.photoThumbHash
                )
            }
            self.init(
                locations: includeLocations ? Set(rows.compactMap(\.locationName)).sorted() : [],
                activities: Set(rows.compactMap(\.activityName)).sorted(),
                staff: staffByName.values.sorted { $0.name < $1.name }
            )
        }
    }
}

/// The schedule's filter sheet: activity, location and staff, each a list of
/// checkable rows.
public struct ScheduleFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand

    let options: ScheduleFilters.Options
    @Binding var filters: ScheduleFilters

    public init(options: ScheduleFilters.Options, filters: Binding<ScheduleFilters>) {
        self.options = options
        self._filters = filters
    }

    public var body: some View {
        NavigationStack {
            List {
                if !options.activities.isEmpty {
                    filterSection(
                        L10n.string("schedule.filter.activity", table: .schedule),
                        options: options.activities,
                        selection: \.activities
                    )
                }
                if !options.locations.isEmpty {
                    filterSection(
                        L10n.string("schedule.filter.location", table: .schedule),
                        options: options.locations,
                        selection: \.locations
                    )
                }
                if !options.staff.isEmpty {
                    Section(L10n.string("schedule.filter.staff", table: .schedule)) {
                        ForEach(options.staff) { staff in
                            Button {
                                toggle(staff.name, keyPath: \.staff)
                            } label: {
                                HStack(spacing: SessionsSpacing.md) {
                                    Avatar(name: staff.name, url: staff.avatarURL, thumbHash: staff.thumbHash, size: 28)
                                    Text(staff.name).foregroundStyle(.primary)
                                    Spacer()
                                    if filters.staff.contains(staff.name) {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(brand.accentTextColor)
                                            .fontWeight(.semibold)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle(L10n.string("schedule.filter.title", table: .schedule))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L10n.string("schedule.filter.clear", table: .schedule)) {
                        filters = ScheduleFilters()
                    }
                    .disabled(!filters.isActive)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.string("schedule.filter.done", table: .schedule)) { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private func filterSection(
        _ title: String,
        options: [String],
        selection keyPath: WritableKeyPath<ScheduleFilters, Set<String>>
    ) -> some View {
        Section(title) {
            ForEach(options, id: \.self) { option in
                Button {
                    toggle(option, keyPath: keyPath)
                } label: {
                    HStack {
                        Text(option).foregroundStyle(.primary)
                        Spacer()
                        if filters[keyPath: keyPath].contains(option) {
                            Image(systemName: "checkmark")
                                .foregroundStyle(brand.accentTextColor)
                                .fontWeight(.semibold)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func toggle(_ value: String, keyPath: WritableKeyPath<ScheduleFilters, Set<String>>) {
        if filters[keyPath: keyPath].contains(value) {
            filters[keyPath: keyPath].remove(value)
        } else {
            filters[keyPath: keyPath].insert(value)
        }
    }
}

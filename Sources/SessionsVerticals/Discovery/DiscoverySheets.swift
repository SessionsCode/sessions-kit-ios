import SwiftUI
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

// MARK: - Location

/// Where to rank the feed around: search for a place, or use the device's
/// location. The web's `LocationPicker` popover, as a sheet.
struct DiscoveryLocationSheet: View {
    let model: DiscoveryModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @State private var query = ""
    @State private var suggestions: [DiscoveryGeocodeSuggestion] = []
    @State private var searching = false
    @State private var failed = false
    @State private var detecting = false
    @State private var geolocationError = false
    @State private var locator: DiscoveryLocator?
    @FocusState private var fieldFocused: Bool

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: SessionsSpacing.sm) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(Color.sessionsSubduedText)
                            .accessibilityHidden(true)
                        TextField(model.locationSearchPlaceholder, text: $query)
                            .focused($fieldFocused)
                            #if os(iOS)
                            .textContentType(.addressCityAndState)
                            #endif
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .accessibilityLabel(L10n.string("discover.locationSearchLabel", table: .discovery))
                    }
                    Button(action: useLocation) {
                        HStack(spacing: SessionsSpacing.sm) {
                            if detecting {
                                ProgressView()
                                Text(L10n.string("discover.locationDetecting", table: .discovery))
                            } else {
                                Label(L10n.string("discover.locationUse", table: .discovery), systemImage: "location.fill")
                            }
                        }
                        .foregroundStyle(brand.accentTextColor)
                    }
                    .disabled(detecting)
                }

                Section {
                    if geolocationError {
                        Text(L10n.string("discover.locationDenied", table: .discovery))
                            .foregroundStyle(Color.sessionsCriticalText)
                    }
                    if searching, suggestions.isEmpty {
                        HStack(spacing: SessionsSpacing.sm) {
                            ProgressView()
                            Text(L10n.string("discover.locationSearchSearching", table: .discovery))
                                .foregroundStyle(Color.sessionsSubduedText)
                        }
                    } else if failed {
                        Text(L10n.string("checkout.error.generic"))
                            .foregroundStyle(Color.sessionsCriticalText)
                    } else if trimmed.count >= 3, suggestions.isEmpty {
                        Label(L10n.string("discover.locationSearchNoResults", table: .discovery), systemImage: "mappin.slash")
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                    ForEach(Array(suggestions.enumerated()), id: \.offset) { _, suggestion in
                        Button {
                            model.select(suggestion)
                            dismiss()
                        } label: {
                            Label {
                                Text(emphasized(suggestion.address ?? ""))
                                    .foregroundStyle(Color.primary)
                            } icon: {
                                Image(systemName: "mappin.and.ellipse")
                                    .foregroundStyle(Color.sessionsSubduedText)
                            }
                        }
                    }
                }
            }
            .sessionsAnimation(value: suggestions.count)
            .navigationTitle(L10n.string("discover.locationPromptAction", table: .discovery))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            // A pick that applies as it's made: the sheet's × top leading.
            .toolbar { SessionsCloseToolbarItem() }
            .task(id: trimmed) { await search(trimmed) }
            .onAppear { fieldFocused = true }
        }
        .presentationDetents([.medium, .large])
    }

    /// Under three characters nothing is asked; otherwise after a 300 ms
    /// pause, and a newer keystroke cancels the older search.
    private func search(_ term: String) async {
        guard term.count >= 3 else {
            suggestions = []
            searching = false
            failed = false
            return
        }
        searching = true
        do {
            try await Task.sleep(for: .milliseconds(300))
            let results = try await model.geocode(term)
            suggestions = results
            failed = false
        } catch {
            if error.isCancellation { return }
            suggestions = []
            failed = true
        }
        searching = false
    }

    private func useLocation() {
        geolocationError = false
        detecting = true
        Task {
            let locator = locator ?? DiscoveryLocator()
            self.locator = locator
            do {
                let fix = try await locator.locate()
                await model.adoptDetected(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude)
                detecting = false
                dismiss()
            } catch {
                detecting = false
                geolocationError = true
            }
        }
    }

    /// The address with the first case-insensitive match of what's typed in
    /// bold.
    private func emphasized(_ address: String) -> AttributedString {
        var text = AttributedString(address)
        if !trimmed.isEmpty, let range = text.range(of: trimmed, options: .caseInsensitive) {
            text[range].font = .body.weight(.semibold)
        }
        return text
    }
}

// MARK: - Filters

/// A filter chip: emoji and label, filled while selected.
struct DiscoveryToggleChip: View {
    let emoji: String
    let label: String
    let selected: Bool
    let action: () -> Void

    @Environment(\.brandTheme) private var brand

    var body: some View {
        Button(action: action) {
            HStack(spacing: SessionsSpacing.xs) {
                if !emoji.isEmpty { Text(emoji).accessibilityHidden(true) }
                Text(label)
            }
            .font(SessionsTypography.rowSubtitle.weight(.medium))
            .foregroundStyle(selected ? brand.accentOnColor : Color.primary)
            .padding(.horizontal, SessionsSpacing.md)
            .padding(.vertical, SessionsSpacing.sm)
            .background(selected ? AnyShapeStyle(brand.accentColor) : AnyShapeStyle(Color.sessionsSecondaryBackground), in: brand.radii.roundShape)
            .contentShape(brand.radii.roundShape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .sessionsAnimation(SessionsMotion.swap, value: selected)
    }
}

/// Filters: activity chips with a way into the whole catalog, and the
/// highlights some nearby business carries. Every change applies at once.
struct DiscoveryFiltersSheet: View {
    @Bindable var model: DiscoveryModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @State private var showingCatalog = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                    VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                        Text(L10n.string("discover.filterSportLabel", table: .discovery))
                            .font(SessionsTypography.sectionTitle)
                        FlowLayout(spacing: SessionsSpacing.sm) {
                            ForEach(model.inlineActivities, id: \.self) { type in
                                DiscoveryToggleChip(
                                    emoji: DiscoveryFormat.activityEmoji(type),
                                    label: DiscoveryFormat.activityLabel(type),
                                    selected: model.sports.contains(type)
                                ) { model.toggleSport(type) }
                            }
                            Button { showingCatalog = true } label: {
                                Label(L10n.string("discover.activitiesSeeAll", table: .discovery), systemImage: "square.grid.2x2")
                                    .font(SessionsTypography.rowSubtitle.weight(.medium))
                                    .foregroundStyle(brand.accentTextColor)
                                    .padding(.horizontal, SessionsSpacing.md)
                                    .padding(.vertical, SessionsSpacing.sm)
                                    .overlay {
                                        brand.radii.roundShape
                                            .stroke(brand.accentColor.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                                    }
                                    .contentShape(brand.radii.roundShape)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if !model.highlightOptions.isEmpty {
                        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                            Text(L10n.string("discover.filterHighlightsLabel", table: .discovery))
                                .font(SessionsTypography.sectionTitle)
                            FlowLayout(spacing: SessionsSpacing.sm) {
                                ForEach(model.highlightOptions, id: \.self) { value in
                                    DiscoveryToggleChip(
                                        emoji: DiscoveryFormat.highlightEmoji(value),
                                        label: DiscoveryFormat.highlightLabel(value),
                                        selected: model.highlights.contains(value)
                                    ) { model.toggleHighlight(value) }
                                }
                            }
                        }
                    }
                }
                .padding(SessionsSpacing.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle(L10n.string("discover.filtersTitle", table: .discovery))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            // Filters apply as they're picked: × top leading, Reset trailing.
            .toolbar {
                SessionsCloseToolbarItem()
                ToolbarItem(placement: .primaryAction) {
                    Button(L10n.string("discover.filtersReset", table: .discovery)) { model.resetFilters() }
                        .disabled(!model.filtersActive)
                }
            }
            .sheet(isPresented: $showingCatalog) {
                DiscoveryActivitiesSheet(model: model)
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Every activity type, to search and pick from: the web's activities
/// catalog sheet.
struct DiscoveryActivitiesSheet: View {
    enum ViewAs: String, Hashable { case chips, list }

    @Bindable var model: DiscoveryModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @State private var query = ""
    @State private var viewAs: ViewAs = .chips
    @State private var grouped = true

    private var matches: [(value: String, emoji: String, category: String)] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return DiscoveryCatalog.activityTypes }
        return DiscoveryCatalog.activityTypes.filter {
            DiscoveryFormat.activityLabel($0.value).range(of: term, options: .caseInsensitive) != nil
        }
    }

    private var sections: [(id: String, title: String?, items: [(value: String, emoji: String, category: String)])] {
        let items = matches
        guard grouped else { return items.isEmpty ? [] : [("all", nil, items)] }
        return DiscoveryCatalog.categories.compactMap { category in
            let inCategory = items.filter { $0.category == category }
            return inCategory.isEmpty ? nil : (category, DiscoveryFormat.categoryLabel(category), inCategory)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                    Text(L10n.string("discover.activitiesSheetSubtitle", table: .discovery))
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)

                    if !model.sports.isEmpty {
                        HStack {
                            Text(model.sports.count == 1
                                ? L10n.string("discover.activitiesSelectedCountOne", table: .discovery)
                                : L10n.format("discover.activitiesSelectedCountMany", table: .discovery, model.sports.count))
                                .font(SessionsTypography.rowSubtitle.weight(.semibold))
                            Spacer()
                            Button(L10n.string("discover.activitiesClearAll", table: .discovery)) { model.sports = [] }
                                .font(SessionsTypography.rowSubtitle.weight(.semibold))
                                .foregroundStyle(brand.accentTextColor)
                        }
                        .transition(.sessionsCollapse)
                    }

                    let sections = sections
                    if sections.isEmpty {
                        SessionsEmptyState(
                            L10n.string("discover.activitiesEmpty", table: .discovery),
                            systemImage: "magnifyingglass",
                            compact: true
                        )
                    }
                    ForEach(sections, id: \.id) { section in
                        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                            if let title = section.title {
                                Text(title)
                                    .font(SessionsTypography.rowTitleStrong)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            if viewAs == .chips {
                                FlowLayout(spacing: SessionsSpacing.sm) {
                                    ForEach(section.items, id: \.value) { item in
                                        DiscoveryToggleChip(
                                            emoji: item.emoji,
                                            label: DiscoveryFormat.activityLabel(item.value),
                                            selected: model.sports.contains(item.value)
                                        ) { model.toggleSport(item.value) }
                                    }
                                }
                            } else {
                                VStack(spacing: 0) {
                                    ForEach(section.items, id: \.value) { item in
                                        listRow(item)
                                        Divider()
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(SessionsSpacing.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .sessionsAnimation(value: model.sports.isEmpty)
            }
            .searchable(text: $query, placement: Self.searchPlacement, prompt: L10n.string("discover.activitiesSearchPlaceholder", table: .discovery))
            .navigationTitle(L10n.string("discover.activitiesSheetTitle", table: .discovery))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                // Stacked over Filters, it closes the way Filters does: × top
                // leading.
                SessionsCloseToolbarItem()
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Picker(L10n.string("discover.activitiesViewLabel", table: .discovery), selection: $viewAs) {
                            Text(L10n.string("discover.viewCompact", table: .discovery)).tag(ViewAs.chips)
                            Text(L10n.string("discover.viewList", table: .discovery)).tag(ViewAs.list)
                        }
                        Toggle(L10n.string("discover.activitiesGroupLabel", table: .discovery), isOn: $grouped)
                    } label: {
                        Label(L10n.string("discover.activitiesViewLabel", table: .discovery), systemImage: "line.3.horizontal.decrease")
                    }
                }
            }
        }
        .presentationDetents([.large])
    }

    #if os(iOS)
    private static let searchPlacement = SearchFieldPlacement.navigationBarDrawer(displayMode: .always)
    #else
    private static let searchPlacement = SearchFieldPlacement.automatic
    #endif

    private func listRow(_ item: (value: String, emoji: String, category: String)) -> some View {
        let selected = model.sports.contains(item.value)
        return Button { model.toggleSport(item.value) } label: {
            HStack(spacing: SessionsSpacing.md) {
                Text(item.emoji).accessibilityHidden(true)
                Text(DiscoveryFormat.activityLabel(item.value))
                    .foregroundStyle(Color.primary)
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(brand.accentTextColor)
                }
            }
            .padding(.vertical, SessionsSpacing.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

import RailCore
import RailPresentation
import SwiftUI

/// The filters narrow candidates only. Membership and preview stay on the parent trip rows.
struct JourneyGroupTripPicker<Results: View>: View {
    let trains: [Train]
    let groupID: String?
    @Binding var editing: Bool
    @FocusState.Binding var searchFocus: Bool
    @ViewBuilder let results: ([Train], Bool) -> Results

    private typealias Filter = JourneyGroupTripFilter
    @Environment(AppLocalization.self) private var localization
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var stationFocus: Bool
    @State private var filter = Filter()
    @State private var bounds = Filter.Bounds()
    @State private var savedBounds = Filter.Bounds()
    @State private var savedFilter = Filter()
    @State private var query = ""
    @State private var catalog: Catalog?
    @State private var membership = Membership()
    @State private var matches: [Train]?
    @State private var completed: Request?

    /// The same member slice feeds the list, filter catalog and result count.
    private final class Membership {
        private var source: Source?
        private var slice: [Train] = []

        func members(of input: Source) -> [Train] {
            guard let id = input.groupID else { return input.trains }
            if source != input {
                source = input
                slice = input.trains.filter { $0.belongs(to: id) }
            }
            return slice
        }
    }

    private struct Source: Equatable {
        let groupID: String?
        let trains: [Train]
        let naming: StationNamingGeneration

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.groupID == rhs.groupID && lhs.naming == rhs.naming && ArrayGeneration.same(lhs.trains, rhs.trains)
        }
    }

    private struct Request: Equatable {
        let source: Source
        let filter: Filter
        let query: String
        let editing: Bool
        var active: Bool { filter.activeCount > 0 || !query.isEmpty }
    }

    private struct Catalog {
        let source: Source
        let entries: [Filter.Entry]
        let companies: [String]
        let types: [String]
        let dates: [RecordedOptions]
        let times: [RecordedOptions]
    }

    private struct RecordedOptions: Identifiable {
        let id: String
        let values: [String]

        static func grouped(_ choices: [String], prefix: Int) -> [Self] {
            let sections = Dictionary(grouping: Set(choices)) { String($0.prefix(prefix)) }
            return sections.keys.sorted().map { Self(id: $0, values: sections[$0, default: []].sorted()) }
        }
    }

    private func text(_ key: String) -> String { localization.text("ios.journeyGroup." + key) }

    var body: some View {
        let applied = editing ? bounds.applying(to: filter) : savedBounds.applying(to: savedFilter)
        let request = Request(source: Source(groupID: groupID, trains: trains, naming: localization.stationNamingGeneration),
                              filter: applied ?? filter, query: query.trimmingCharacters(in: .whitespacesAndNewlines),
                              editing: editing)
        let waiting = request.active && completed != request
        let trips = request.active ? (matches ?? []) : membership.members(of: request.source)
        VStack(spacing: 0) {
            if editing {
                HStack {
                    Button(text("reset")) {
                        RailTrace.mark("Button")
                        filter = Filter()
                        bounds = .init()
                        query = ""
                    }
                    .buttonStyle(.railTertiary)
                    .disabled(!request.active && bounds == .init())
                    .accessibilityIdentifier("groupFilterReset")
                    Spacer()
                    Button {
                        RailTrace.mark("Button")
                        stationFocus = false
                        savedFilter = filter
                        savedBounds = bounds
                        editing = false
                    } label: {
                        HStack(spacing: RailSpacing.s8) {
                            Text(text("results"))
                            if applied == nil { Image(systemName: "exclamationmark.circle") }
                            else if waiting { ProgressView().controlSize(.small) }
                            else { Text(trips.count.formatted()).monospacedDigit() }
                        }
                    }
                    .buttonStyle(.railPrimary)
                    .disabled(applied == nil)
                    .accessibilityIdentifier("groupFilterResults")
                }
                .padding(.horizontal, WorkspaceMenuMetrics.horizontalInset)
                .frame(minHeight: RailSize.touch)
                if let catalog { controls(catalog) }
                else { ProgressView().padding(); Spacer() }
            } else {
                HStack(spacing: 0) {
                    JourneySearchField(query: $query, isFocused: $searchFocus)
                    Button {
                        RailTrace.mark("Button")
                        searchFocus = false
                        filter = savedFilter
                        bounds = savedBounds
                        editing = true
                    } label: {
                        HStack(spacing: RailSpacing.s4) {
                            Image(systemName: "line.3.horizontal.decrease")
                            Text(text("filters"))
                            if request.filter.activeCount > 0 {
                                Text(request.filter.activeCount.formatted()).monospacedDigit()
                            }
                        }
                        .font(.subheadline.weight(.medium))
                        .fixedSize()
                        .frame(minHeight: RailSize.touch)
                    }
                    .buttonStyle(.railSecondary)
                    .accessibilityLabel(text("filters"))
                    .accessibilityValue(request.filter.activeCount.formatted())
                    .accessibilityIdentifier("groupFilters")
                    .padding(.trailing, RailSpacing.s8)
                }
                if waiting && (matches == nil || completed?.source != request.source || completed?.filter != request.filter || completed?.query != request.query) {
                    ProgressView().padding()
                    Spacer()
                } else {
                    results(trips, request.active)
                }
            }
        }
        .railAnimation(RailMotion.enter, value: editing, reduceMotion: reduceMotion)
        .task(id: request) { await update(request) }
    }

    private func update(_ request: Request) async {
        guard request.active || request.editing else {
            matches = nil
            completed = request
            return
        }
        let members = membership.members(of: request.source)
        if catalog?.source != request.source {
            var entries: [Filter.Entry] = []
            for (index, train) in members.enumerated() {
                if index.isMultiple(of: 32) {
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                }
                let region = Region.resolved(train)
                let aliases = [localization.originName(of: train), localization.destinationName(of: train)]
                    + localization.stationNameAliases(train.origin, code: train.originStationCode, region: region)
                    + localization.stationNameAliases(train.destination, code: train.destinationStationCode, region: region)
                let companies = JourneyBranding.operatorLabels(of: train).map(JourneyBranding.companyText)
                entries.append(.init(train: train, companies: companies, endpointAliases: aliases))
            }
            let days = entries.map(\.day).filter { $0 != Dates.undated }
            let times = entries.compactMap(\.minute).map { TripNoteTime.text(minutes: $0) }
            catalog = Catalog(source: request.source, entries: entries,
                              companies: Set(entries.flatMap(\.companies)).sorted(),
                              types: Set(entries.map(\.type)).subtracting([""]).sorted(),
                              dates: RecordedOptions.grouped(days, prefix: 7),
                              times: RecordedOptions.grouped(times, prefix: 2))
        }
        guard !Task.isCancelled, let catalog else { return }
        if let completed, completed.source == request.source,
           completed.filter == request.filter, completed.query == request.query {
            self.completed = request
            return
        }
        if request.active {
            if completed?.query != request.query || completed?.filter.station != request.filter.station {
                try? await Task.sleep(for: .milliseconds(150))
            }
            guard !Task.isCancelled else { return }
            let entries = catalog.entries
            let filtered = await Task.detached(priority: .userInitiated) { [filter = request.filter, query = request.query] in
                let ids = filter.matchingIDs(in: entries, query: query)
                return members.filter { ids.contains($0.id) }
            }.value
            guard !Task.isCancelled else { return }
            matches = filtered
        } else {
            matches = nil
        }
        completed = request
    }

    private func controls(_ catalog: Catalog) -> some View {
        ScrollView {
            VStack(spacing: RailSpacing.s8) {
                VStack(alignment: .leading, spacing: RailSpacing.s12) {
                    rangeRow("days", symbol: "calendar", options: catalog.dates,
                             first: $bounds.firstDay, last: $bounds.lastDay, date: true)
                    if !bounds.validDays { feedback("invalidDays") }
                    else { Text(text("dayHint")).font(.footnote).foregroundStyle(.secondary) }
                    Divider()
                    rangeRow("clock", symbol: "clock", options: catalog.times,
                             first: $bounds.fromTime, last: $bounds.untilTime, date: false)
                    if !bounds.validTimes { feedback("invalidTimes") }
                    else if let window = bounds.applying(to: filter)?.departure, window.end < window.start {
                        Text(text("overnight")).font(.footnote).foregroundStyle(.secondary)
                    }
                    Divider()
                }
                .padding(.horizontal, WorkspaceMenuMetrics.horizontalInset)
                JourneySearchField(query: $filter.station, isFocused: $stationFocus,
                                   prompt: Text(text("endpoint")), fieldID: "groupFilterStation")
                VStack(spacing: RailSpacing.s4) {
                    choice("company", options: catalog.companies, value: $filter.company)
                    choice("type", options: catalog.types, value: $filter.trainType)
                }
                .padding(.horizontal, WorkspaceMenuMetrics.horizontalInset)
            }
            .padding(.vertical, RailSpacing.s12)
            #if !os(iOS) || targetEnvironment(macCatalyst)
            .padding(.bottom, BottomChromeMetrics.compactTabBand)
            #endif
        }
        .scrollDismissesKeyboard(.interactively)
        .font(.subheadline)
    }

    private func feedback(_ key: String) -> some View {
        Label(text(key), systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.red)
    }

    private func rangeRow(_ key: String, symbol: String, options: [RecordedOptions],
                          first: Binding<String>, last: Binding<String>, date: Bool) -> some View {
        VStack(alignment: .leading, spacing: RailSpacing.s4) {
            HStack {
                Label(text(key), systemImage: symbol).font(.subheadline.weight(.semibold))
                Spacer()
                Button(text("reset")) {
                    RailTrace.mark("Button")
                    first.wrappedValue = ""
                    last.wrappedValue = ""
                }
                .buttonStyle(.railTertiary)
                .accessibilityLabel(text("reset") + " " + text(key))
                .disabled(first.wrappedValue.isEmpty && last.wrappedValue.isEmpty)
            }
            HStack(spacing: RailSpacing.s8) {
                boundField(text("from"), value: first, date: date, options: options,
                           id: date ? "groupFilterFirstDay" : "groupFilterStartTime")
                boundField(text("until"), value: last, date: date, options: options,
                           id: date ? "groupFilterLastDay" : "groupFilterEndTime")
            }
        }
    }

    /// Typed bounds can fall between recorded departures. Menus only contain actual values.
    private func boundField(_ title: String, value: Binding<String>, date: Bool,
                            options: [RecordedOptions], id: String) -> some View {
        let label = text(date ? "days" : "clock") + " · " + title
        return VStack(alignment: .leading, spacing: RailSpacing.s4) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            HStack(spacing: 0) {
                TextField(date ? "YYYY-MM-DD" : "HH:mm", text: (value).railTraced("TextField"))
                    .keyboardType(.numbersAndPunctuation)
                    .autocorrectionDisabled()
                    .textFieldStyle(.plain)
                    .font(.subheadline.monospacedDigit())
                    .padding(.leading, RailSpacing.s8)
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: RailSize.touch)
                    .accessibilityLabel(label)
                    .accessibilityIdentifier(id)
                    .onSubmit {
                        RailTrace.mark("onSubmit")
                        if let canonical = Filter.Bounds.formatted(value.wrappedValue, date: date) {
                            value.wrappedValue = canonical
                        }
                    }
                Menu {
                    Button(text("any")) { RailTrace.mark("Button"); value.wrappedValue = "" }
                    ForEach(options) { section in
                        if options.count == 1 {
                            optionRows(section, value: value)
                        } else {
                            Menu(date ? section.id : section.id + ":00") {
                                optionRows(section, value: value)
                            }.railTraceTap("Menu")
                        }
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .frame(width: RailSize.touch, height: RailSize.touch)
                        .contentShape(Rectangle())
                }.railTraceTap("Menu")
                .menuStyle(.button)
                .jtmPlainAction()
                .accessibilityLabel(label)
                .accessibilityIdentifier(id + "Menu")
                .disabled(options.isEmpty)
            }
            .background(RailPalette.field,
                        in: RoundedRectangle(cornerRadius: RailRadius.control, style: .continuous))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func optionRows(_ section: RecordedOptions, value: Binding<String>) -> some View {
        ForEach(section.values, id: \.self) { item in
            Button { RailTrace.mark("Button"); value.wrappedValue = item } label: {
                if value.wrappedValue == item { Label(item, systemImage: "checkmark") }
                else { Text(verbatim: item) }
            }
        }
    }

    private func choice(_ key: String, options: [String], value: Binding<String?>) -> some View {
        HStack {
            Text(text(key)).fixedSize(horizontal: true, vertical: false)
            Spacer()
            Picker(text(key), selection: (value).railTraced("Picker")) {
                Text(text("any")).tag(String?.none)
                ForEach(options, id: \.self) { option in Text(verbatim: option).tag(Optional(option)) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .disabled(options.isEmpty)
            .accessibilityIdentifier("groupFilter-" + key)
        }
        .frame(minHeight: RailSize.touch)
    }
}

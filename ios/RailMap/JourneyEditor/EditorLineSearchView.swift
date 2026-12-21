import RailCore
import RailPresentation
import SwiftUI

struct EditorLineSearchView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppLocalization.self) private var localization
    let region: Region
    let lineNames: [String]
    let operatorNames: [String]
    let selectedLineIDs: Set<String>
    let stationCodes: [String]
    let onCommit: (_ lineIDs: [String], _ lineNames: [String], _ operatorNames: [String]) -> Void
    @State private var query = ""
    @State private var isSearching = false
    @State private var catalog: EditorCatalog?
    @State private var regionLines: [CatalogLine] = []
    @State private var operatorNameByID: [String: String] = [:]
    @State private var selectedIDs: Set<String> = []
    @State private var unresolvedNames: [String] = []
    @State private var didInitialize = false
    @State private var didCommit = false
    @State private var userEdited = false
    @State private var loadError: String?
    @State private var snapshot = SearchSnapshot()
    /// The shared engine's index for this region; nil until built.
    @State private var searchIndex: SearchIndex?
    /// Set when the shared index failed to build; the simple name filter stays in use.
    @State private var indexError: String?
    @State private var candidates: [CatalogLine] = []
    @State private var stationLineIDs: Set<String>?
    @State private var searchTask: Task<Void, Never>?
    @State private var languageTask: Task<Void, Never>?

    private struct OperatorLineGroup: Identifiable, Sendable {
        var id: String
        var name: String
        var lines: [CatalogLine]
    }

    private struct SearchSnapshot {
        var selectedLines: [CatalogLine] = []
        var conflictingSelectedLines: [CatalogLine] = []
        var matchGroups: [OperatorLineGroup] = []
        var hasMatches = false
    }

    private func refreshScope() {
        guard let catalog else { return }
        var resolvedStation = false
        var stationLineIDs = Set<String>()
        for code in Set(stationCodes) where !code.isEmpty {
            let key = StationKey(regionCode: region.code, sourceCode: code)
            guard catalog.station(key) != nil else { continue }
            resolvedStation = true
            stationLineIDs.formUnion(catalog.memberships(stationKey: key).map(\.lineID))
        }
        self.stationLineIDs = resolvedStation ? stationLineIDs : nil
        candidates = resolvedStation ? regionLines.filter { stationLineIDs.contains($0.id) } : regionLines
        refreshSelection()
        refreshMatches()
    }

    private func refreshSelection() {
        let selected = selectedIDs.compactMap { catalog?.line(id: $0, regionCode: region.code) }
            .sorted { $0.name == $1.name ? $0.id < $1.id : $0.name < $1.name }
        snapshot.selectedLines = selected
        snapshot.conflictingSelectedLines = stationLineIDs.map { allowed in
            selected.filter { !allowed.contains($0.id) }
        } ?? []
    }

    private func refreshMatches(debounce: Bool = false) {
        searchTask?.cancel()
        guard catalog != nil else { return }
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let regionCode = region.code
        let allowed = stationLineIDs ?? []
        let fallback = localization.countryText("field.company", fallback: "Operator")
        searchTask = Task { [searchIndex, candidates, operatorNameByID] in
            if debounce && !needle.isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
            guard !Task.isCancelled else { return }
            let worker = Task.detached(priority: .userInitiated) { () -> [OperatorLineGroup] in
                let matches: [CatalogLine]
                if needle.isEmpty {
                    matches = candidates
                } else if let searchIndex {
                    let response = searchIndex.query(needle, scope: .lines,
                        context: SearchContext(regionCode: regionCode, lineIDs: allowed, limit: 100_000))
                    let ids = Set(response.results.lazy.filter { $0.entity.kind == .line }.map(\.entity.id))
                    matches = candidates.filter { ids.contains($0.id) }
                } else {
                    let prepared = SearchFold.PreparedQuery(needle)
                    matches = candidates.filter { line in
                        guard !Task.isCancelled else { return false }
                        let operators = line.operatorIDs.compactMap { operatorNameByID[$0] }
                        return prepared.matches(fields: [line.name] + line.aliases + operators)
                    }
                }
                guard !Task.isCancelled else { return [] }
                return Dictionary(grouping: matches) { $0.operatorIDs.first ?? "" }
                    .map { id, lines in
                        OperatorLineGroup(id: id, name: operatorNameByID[id].map(JourneyBranding.companyText)
                            ?? fallback, lines: lines)
                    }.sorted {
                        if $0.name != $1.name { return $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                        return $0.id < $1.id
                    }
            }
            let groups = await withTaskCancellationHandler {
                await worker.value
            } onCancel: { worker.cancel() }
            guard !Task.isCancelled else { return }
            snapshot.matchGroups = groups
            snapshot.hasMatches = !groups.isEmpty
        }
    }

    var body: some View {
        Group {
            if let loadError {
                Text(loadError).railText(.secondary).padding(RailSpacing.s16)
            } else if catalog == nil {
                ProgressView()
            } else {
                RailMenuList {
                    if !snapshot.selectedLines.isEmpty || !unresolvedNames.isEmpty {
                        Section(localization.text("ios.editor.selectedLines")) {
                            ForEach(snapshot.selectedLines, id: \.id) { line in
                                lineButton(line, tagged: false)
                            }
                            ForEach(unresolvedNames, id: \.self) { name in
                                Text(name)
                                    .foregroundStyle(.secondary)
                                    .frame(minHeight: RailSize.touch, alignment: .leading)
                            }
                        }
                    }
                    if !snapshot.conflictingSelectedLines.isEmpty {
                        Section {
                            ForEach(snapshot.conflictingSelectedLines, id: \.id) { line in
                                HStack(spacing: RailSpacing.s12) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(.orange) // status-color-ok: row glyph; the conflict is written in the row text
                                    VStack(alignment: .leading, spacing: RailSpacing.s2) {
                                        Text(displayName(line))
                                        if let operatorName = line.operatorIDs
                                            .compactMap({ operatorNameByID[$0] }).first
                                        {
                                            Text(JourneyBranding.companyText(operatorName)).railText(.tertiary)
                                        }
                                    }
                                }
                            }
                        } header: {
                            Text("\(localization.text("ios.editor.station")) ↔ \(localization.text("ios.editor.lineNames"))")
                        }
                    }
                    ForEach(snapshot.matchGroups) { group in
                        Section(group.name) {
                            ForEach(group.lines, id: \.id) { line in
                                lineButton(line, tagged: true)
                            }
                        }
                    }
                    if let indexError {
                        Section {
                            Text(indexError).railText(.secondary)
                        }
                    }
                    if !snapshot.hasMatches {
                        Section {
                            Text(localization.text("ios.editor.noLineMatches"))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .tripEntryForm()
        .navigationTitle(localization.text("ios.editor.searchLines"))
        .railInlineNavigation()
        .railPageSearch(text: $query, isPresented: $isSearching, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: Text(localization.text("ios.editor.lineSearchPrompt")))
        .task {
            let region = region
            do {
                let loaded = try await Task.detached(priority: .userInitiated) {
                    try loadCatalog(for: region)
                }.value
                guard !Task.isCancelled else { return }
                if !didInitialize {
                    let matched = CatalogLinePreferenceMapping.matching(
                        lineNames: lineNames, operatorNames: operatorNames,
                        regionCode: region.code, catalog: loaded)
                    let knownSelectedIDs = selectedLineIDs.filter {
                        loaded.line(id: $0, regionCode: region.code) != nil
                    }
                    selectedIDs = knownSelectedIDs.isEmpty ? Set(matched.lineIDs) : knownSelectedIDs
                    unresolvedNames = matched.unresolvedNames
                    didInitialize = true
                }
                operatorNameByID = loaded.operatorNames(in: region.code)
                regionLines = loaded.lines(in: region.code)
                catalog = loaded
                refreshScope()
                await loadSearchIndex()
                if !Task.isCancelled, !query.isEmpty { refreshMatches() }
            } catch {
                guard !Task.isCancelled else { return }
                loadError = error.localizedDescription
            }
        }
        .onChange(of: query) { _, _ in refreshMatches(debounce: true) }
        .onChange(of: stationCodes) { _, _ in refreshScope() }
        .onChange(of: localization.language) { _, _ in
            searchTask?.cancel()
            languageTask?.cancel()
            languageTask = Task {
                await loadSearchIndex()
                guard !Task.isCancelled else { return }
                refreshMatches()
            }
        }
        .onDisappear {
            searchTask?.cancel()
            languageTask?.cancel()
            commit()
        }
        .toolbar {
            RailEditingToolbar(
                confirmTitle: Text(localization.text("ios.done", fallback: "Done")),
                confirmID: "rideEditorLinesDone",
                onConfirm: {
                    commit()
                    dismiss()
                })
        }
    }

    /// The region's shared index, rebuilt only when the language's readings changed.
    private func loadSearchIndex() async {
        SharedSearchEngine.shared.prepare(
            regionCode: region.code, readings: localization.stationSearchNames(region: region))
        do {
            let index = try await SharedSearchEngine.shared.engine.index(regionCode: region.code)
            guard !Task.isCancelled else { return }
            searchIndex = index
            indexError = nil
        } catch {
            guard !Task.isCancelled else { return }
            searchIndex = nil
            indexError = error.localizedDescription
        }
    }

    private func displayName(_ line: CatalogLine) -> String {
        guard region == .jp, localization.language == .en else { return line.name }
        return JapaneseRailNames.shared?.line(id: line.id, name: line.name) ?? line.name
    }

    @ViewBuilder
    private func lineButton(_ line: CatalogLine, tagged: Bool) -> some View {
        let row = lineRow(line)
        if tagged {
            row.accessibilityIdentifier("rideEditorLine-\(line.id)")
        } else {
            row
        }
    }

    private func lineRow(_ line: CatalogLine) -> some View {
        let lineID = line.id
        let selected = selectedIDs.contains(lineID)
        let operatorName = line.operatorIDs.compactMap { operatorNameByID[$0] }.first { !$0.isEmpty }
        return Button {
            RailTrace.mark("Button")
            if selected { selectedIDs.remove(lineID) } else { selectedIDs.insert(lineID) }
            refreshSelection()
            userEdited = true
            isSearching = false
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: RailSpacing.s2) {
                    Text(displayName(line))
                    if let operatorName {
                        Text(JourneyBranding.companyText(operatorName)).railText(.tertiary)
                    }
                }
                Spacer()
                if selected { Image(systemName: "checkmark") }
            }
            .frame(minHeight: RailSize.touch)
        }
        .accessibilityValue(selected ? localization.text("ios.editor.lineSelected") : "")
    }

    private func commit() {
        // Opening the list and leaving it must not drop a stored name that
        // matched more than one line. Those names stay unresolved until the
        // reader actually toggles a row.
        guard !didCommit, didInitialize, userEdited, let catalog else { return }
        didCommit = true
        let preference = CatalogLinePreferenceMapping.preferences(
            lineIDs: Array(selectedIDs), regionCode: region.code, catalog: catalog)
        var lineNames = preference.lineNames
        for name in unresolvedNames where !lineNames.contains(name) {
            lineNames.append(name)
        }
        onCommit(selectedIDs.sorted(), lineNames, preference.operatorNames)
    }
}


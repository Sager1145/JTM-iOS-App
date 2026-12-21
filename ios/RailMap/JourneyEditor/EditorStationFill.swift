import RailCore
import RailPresentation
import SwiftUI

/// A dated, directional slice of a service. Optional calls are only
/// included when explicitly selected as endpoints or present in an exact train.
struct EditorCallingPattern: Identifiable, Sendable {
    typealias Pattern = TrainServicePatterns.Pattern
    let pattern: Pattern
    let calls: [Pattern.StationRef]
    let reversed: Bool
    let id: String

    static func slices(_ pattern: Pattern, from: String, to: String) -> [Self] {
        var calls = pattern.stopRefs
        let endpoints = pattern.optionalStopRefs.filter { $0.sourceCode == from || $0.sourceCode == to }
        if !endpoints.isEmpty, let order = pattern.variants?.order {
            let refs = Dictionary((calls + endpoints).map { ($0.sourceCode, $0) }, uniquingKeysWith: { a, _ in a })
            calls = order.compactMap { refs[$0] }
        }
        let path = calls.map(\.sourceCode)
        let forward = StationTraversal.rideRanges(in: path, from: from, to: to)
        let backward = StationTraversal.rideRanges(in: path, from: to, to: from)
        var options: [Self] = []
        for reversed in [false, true] {
            for range in reversed ? backward : forward {
                let slice = Array(calls[range])
                let suffix = forward.count + backward.count > 1 ? "-\(range.lowerBound)-\(range.upperBound)" : ""
                options.append(Self(pattern: pattern, calls: reversed ? Array(slice.reversed()) : slice,
                                    reversed: reversed, id: pattern.id + suffix))
            }
        }
        return options
    }
}

struct EditorStationFill: View, JourneyEditorLabelling {
    @Environment(AppLocalization.self) var localization
    @Bindable var model: TripDraftModel
    let original: Train

    var body: some View {
        Section {
            if model.timetableTrain != nil {
                Button {
                    RailTrace.mark("Button")
                    model.editAppliedStops(original: original)
                } label: {
                    Label(text("editCalls", fallback: "Edit these stops"), systemImage: "pencil")
                }
                .accessibilityIdentifier("newTripEditCalls")
            }
            if model.requiresService && model.region == .jp {
                NavigationLink {
                    CallingPatternChoices(model: model, original: original)
                } label: {
                    Label(text("fillCalls", fallback: "Fill scheduled stops"), systemImage: "tram.fill")
                }.railTraceTap("NavigationLink")
                .disabled(model.serviceGuidance.key != model.guidanceKey ||
                          (model.routeEdited && model.selectedCorridor == nil && model.timetableTrain == nil))
                .accessibilityIdentifier("newTripFillCalls")
            }
            Button {
                RailTrace.mark("Button")
                Task { await model.fillPasses(original: original) }
            } label: {
                HStack {
                    Label(text("fillPasses", fallback: "Fill pass-through stations"), systemImage: "arrow.right.to.line")
                    if model.fillingPasses { ProgressView() }
                }
            }
            .disabled(model.fillingPasses || model.repair.isRunning ||
                      (model.routeEdited && model.selectedCorridor == nil && model.timetableTrain == nil))
            .accessibilityIdentifier("newTripFillPasses")
            if let key = model.stationFillMessage {
                Text(localization.text("ios.newTrip." + key)).railText(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("newTripFillResult")
            }
        }
    }
}

private struct CallingPatternChoices: View, JourneyEditorLabelling {
    @Environment(AppLocalization.self) var localization
    @Environment(\.dismiss) private var dismiss
    let model: TripDraftModel
    let original: Train
    @State private var query = ""
    @State private var results: [EditorCallingPattern] = []
    @State private var loadedQuery: String?
    @State private var conflict = false

    var body: some View {
        RailMenuList {
            if conflict {
                RailStatusLabel(kind: .warning, text: localization.text("ios.newTrip.fillConflict"))
            }
            if loadedQuery != query {
                ProgressView()
            } else if results.isEmpty {
                Text(localization.text("ios.newTrip.noPattern"))
            } else {
                ForEach(results) { item in
                    Button {
                        RailTrace.mark("Button")
                        if model.fillCalls(item, original: original) { dismiss() } else { conflict = true }
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            let pattern = item.pattern
                            Text(pattern.name + "  " + (item.reversed
                                ? "\(pattern.destination) → \(pattern.origin)"
                                : "\(pattern.origin) → \(pattern.destination)"))
                                .font(.headline)
                            Text(pattern.lines.joined(separator: " → ")).foregroundStyle(.secondary)
                            Text(item.calls.map { localization.stationName($0.name, code: $0.sourceCode, region: .jp) }
                                .joined(separator: " → ")).font(.subheadline)
                            if pattern.completeness.stops != .complete || !pattern.optionalStopRefs.isEmpty {
                                Text(localization.text("ios.newTrip.partialPattern")).railText(.tertiary)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 6)
                        .contentShape(.rect)
                    }
                    .buttonStyle(RailRowPressStyle(cornerRadius: RailRadius.control))
                    .accessibilityIdentifier("newTripPattern-" + item.id)
                }
            }
        }
        .navigationTitle(text("fillCalls", fallback: "Fill scheduled stops"))
        .railInlineNavigation()
        .railPageSearch(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: Text(localization.text("ios.editor.timetableSearchPrompt")))
        .task(id: query) {
            let input = query
            conflict = false
            let options = model.serviceGuidance.patterns
            let rows = options.map { item in
                item.calls.map {
                    [$0.name, localization.stationName($0.name, code: $0.sourceCode, region: .jp)].joined(separator: " ")
                }
            }
            if !input.isEmpty { try? await Task.sleep(for: .milliseconds(150)) }
            guard !Task.isCancelled else { return }
            let found = await Task.detached(priority: .userInitiated) {
                let search = TimetableSearch(input)
                return zip(options, rows).compactMap { item, stops -> EditorCallingPattern? in
                    let p = item.pattern
                    let fields = [p.name, p.serviceId, p.label, p.company, p.origin, p.destination] + p.lines
                    return search.matches(fields: fields, stops: stops) ? item : nil
                }
            }.value
            guard !Task.isCancelled else { return }
            results = found
            loadedQuery = input
        }
    }
}

extension TripDraftModel {
    /// Hand the result to the ordinary station editor. Keep an authored
    /// number, optional details, actual times and the current ride status.
    func editableRide(original: Train) -> Train? {
        guard var result = currentResult(original: original) else { return nil }
        if let span = timetableRideSpan, span.count != result.stops.count {
            result.stops = Array(result.stops[span])
            result.routeSections = nil
            result.routeConfirmation = nil
        }
        applyPendingPlatforms(to: &result)
        applyActualTimes(to: &result)
        result.trainType = trainType
        return result
    }

    func installStops(_ result: Train) {
        stationOrderEvidence = selectedCorridor?.choice.stations.map(\.code)
            ?? result.stops.compactMap(\.n02StationCode)
        let name = limitedExpressName
        let number = trainNumber
        let ride = riddenOverride
        adoptCompletedRecord(result)
        limitedExpressName = name
        if !number.isEmpty || !name.isEmpty { trainNumber = number }
        riddenOverride = ride
        pendingDeparturePlatform = nil
        pendingArrivalPlatform = nil
        stationFillMessage = "stopsEditable"
        autofillFailed = false
        saveIssues = []
    }

    func editAppliedStops(original: Train) {
        guard let result = editableRide(original: original) else { return }
        installStops(result)
    }

    private var modelStationsCanChange: Bool {
        guard routeEdited, let corridor = selectedCorridor else { return true }
        return corridorConflicts(corridor).isEmpty
    }

    func fillCalls(_ pattern: EditorCallingPattern, original: Train) -> Bool {
        guard let from = origin, let to = destination,
              pattern.calls.first?.sourceCode == from.key.sourceCode,
              pattern.calls.last?.sourceCode == to.key.sourceCode else { return false }
        guard modelStationsCanChange, let snapshot = editableRide(original: original) else { return false }
        var result = snapshot
        // A freshly planned physical route has one visit per occurrence.
        // Promote those visits in place instead of resolving the station name
        // again (a registry complex can otherwise choose a different row).
        let stops: [Stop]
        if let corridor = selectedCorridor, timetableTrain == nil, !hasRecordRoute {
            let path = corridor.choice.stations.map(\.code)
            guard path.count == result.stops.count else { return false }
            var cursor = 0
            var kept: [Stop] = []
            let stopCodes = pattern.calls.map(\.sourceCode)
            guard StationTraversal.contains(vias.filter(\.passengerCall).map { $0.station.key.sourceCode },
                                            in: stopCodes) else { return false }
            for call in pattern.calls {
                guard let index = path.indices.dropFirst(cursor).first(where: { path[$0] == call.sourceCode }) else {
                    return false
                }
                var stop = result.stops[index]
                if index > 0 && index < path.count - 1 {
                    stop.stopType = "passenger_stop"
                    stop.routeEditing?.generatedBy = nil
                }
                kept.append(stop)
                cursor = index + 1
            }
            stops = kept
        } else {
            let prior = result.stops.filter { !RailwayRouteEditing.isUntouchedGenerated($0) }
            var cursor = 0
            var kept: [Stop] = []
            for ref in pattern.calls {
                if cursor < prior.count, prior[cursor].n02StationCode == ref.sourceCode {
                    kept.append(prior[cursor])
                    cursor += 1
                } else {
                    var stop = Stop(name: ref.name, n02StationCode: ref.sourceCode,
                                    stopType: "passenger_stop", rideSegment: isRidden)
                    RegistryStationSelection.fill(&stop, regionCode: region.code, sourceCode: ref.sourceCode, catalogName: ref.name)
                    stop.n02StationCode = ref.sourceCode
                    kept.append(stop)
                }
            }
            // A route template cannot erase the user's calls or passes.
            guard cursor == prior.count else { return false }
            stops = kept
        }
        guard stops.count >= 2 else { return false }
        if let corridor = selectedCorridor, timetableTrain == nil {
            guard StationTraversal.contains(stops.compactMap(\.n02StationCode),
                                            in: corridor.choice.stations.map(\.code)) else { return false }
        }
        let metadata = TrainServicePatterns.apply(pattern.pattern, to: result, reversed: pattern.reversed, ridden: isRidden)
        result.routePolicy = metadata.routePolicy
        result.routeSections = nil
        result.routeConfirmation = nil
        result.trainType = trainType
        result.number = resolvedTrainNumber
        result.company = companyName.isEmpty ? metadata.company : companyName
        result.stops = stops
        installStops(result)
        return true
    }

    func fillPasses(original: Train) async {
        guard !fillingPasses else { return }
        guard modelStationsCanChange, let base = editableRide(original: original), base.stops.count >= 2 else {
            stationFillMessage = "fillConflict"
            return
        }
        fillingPasses = true
        defer { fillingPasses = false }
        var result = base
        if let corridor = selectedCorridor, routeEdited, timetableTrain == nil {
            guard let proposal = LocalJourneyAutofill.proposal(
                train: base, choice: corridor.choice, span: 0...(base.stops.count - 1))
            else { stationFillMessage = "fillConflict"; return }
            result = proposal.train
        } else {
            let rows = await Task.detached(priority: .userInitiated) {
                RailPackStore.shared.timelineVisits(for: base, badges: nil)
            }.value
            guard !Task.isCancelled, editableRide(original: original) == base else { return }
            guard !rows.partial, !rows.visits.isEmpty, rows.visits.allSatisfy({ $0.alternatives.isEmpty }) else {
                stationFillMessage = "fillConflict"
                return
            }
            if rows.visits.count > base.stops.count {
                result.stops = rows.visits.map(\.stop)
                result.routeSections = nil
                result.routeConfirmation = nil
            }
        }
        installStops(result)
    }
}

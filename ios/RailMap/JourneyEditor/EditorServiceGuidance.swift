import Foundation
import RailCore

/// A service name alone can rank suggestions, but cannot identify a departure.
/// The dated pattern and the trip database supply different levels of evidence.
struct EditorServiceGuidance: Sendable {
    typealias Pattern = TrainServicePatterns.Pattern
    struct Option: Hashable, Sendable {
        let name: String
        let aliases: [String]
        let servesBoth: Bool
    }

    var key = ""
    var options: [Option] = []
    var patterns: [EditorCallingPattern] = []
    var warning: String?
    var lines: Set<String> = []
    var trip: TrainTimetableDatabase.Trip?
    var exact: TrainServicePatterns.ExactMatch?
    var ambiguous = false

    static func kind(_ pattern: Pattern) -> String {
        pattern.lines.contains { $0.contains("新幹線") } ? "highSpeed" : "limitedExpress"
    }

    private static let stopCodes = Dictionary(uniqueKeysWithValues: TrainServicePatterns.patterns.map {
        ($0.id, Set($0.stopRefs.map(\.sourceCode)).union($0.optionalStopRefs.map(\.sourceCode)))
    })

    static func lookup(key: String, kind: String, day: String?, name: String, number: Int?,
                       from: String?, to: String?, departure: Int?, arrival: Int?) -> Self {
        var result = Self(key: key)
        let dated = TrainServicePatterns.patterns.filter { base in
            day.map { base.applicability(on: $0) != .notApplicable } ?? true
        }
        let available = dated.filter { Self.kind($0) == kind }
        func servesBoth(_ pattern: Pattern) -> Bool {
            guard let from, let to else { return false }
            guard let codes = stopCodes[pattern.id] else { return false }
            return codes.contains(from) && codes.contains(to)
        }
        result.options = Dictionary(grouping: available, by: \.name).map { label, patterns in
            let aliases = Set(patterns.map(\.serviceId)).flatMap { id -> [String] in
                guard let service = TrainServiceBranding.servicesByID[id], service.region == "jp" else { return [id] }
                return service.names + [id]
            }
            return Option(name: label, aliases: Array(Set(aliases)).sorted(),
                          servesBoth: patterns.contains(where: servesBoth))
        }.sorted { a, b in
            a.servesBoth == b.servesBoth ? a.name < b.name : a.servesBoth
        }
        guard !name.isEmpty, let day, let from, let to, from != to else { return result }
        let aliases = result.options.filter { option in
            option.aliases.contains { $0.caseInsensitiveCompare(name) == .orderedSame }
        }
        let canonical = aliases.count == 1 ? aliases[0].name : name
        let known = TrainServicePatterns.baseRecords(named: canonical, in: dated)
        let matching = known.filter { Self.kind($0) == kind }
        if !known.isEmpty && matching.isEmpty {
            result.warning = "typeMismatch"
            return result
        }
        let serving = matching.filter(servesBoth)
        result.patterns = serving.flatMap { EditorCallingPattern.slices($0, from: from, to: to) }
        let relevant = serving.isEmpty ? matching : serving
        if !relevant.isEmpty, relevant.allSatisfy({ $0.completeness.lines == .complete }) {
            result.lines = Set(relevant.flatMap(\.lines).map(TrainServiceBranding.canonicalLineName))
        }
        if !matching.isEmpty && serving.isEmpty && matching.allSatisfy({ $0.completeness.stops == .complete }) {
            result.warning = "stationMismatch"
        }

        // Bundled limited-express occurrences can include only published calls.
        // Compare either clock when published, including the arrival day offset.
        if kind == "limitedExpress", let db = try? TrainTimetableDatabase.bundled(country: "jp"),
           let trips = try? db.trips(named: canonical, on: day) {
            let candidates = trips.filter { trip in
                guard trip.timetableCompleteness != .conflict, trip.serviceDate == day,
                      trip.serviceClass.contains("limited_express"),
                      trip.service.canonicalName == canonical ||
                        trip.service.englishName?.caseInsensitiveCompare(canonical) == .orderedSame else { return false }
                if let number, ![trip.publicNumber, trip.trainNumber].compactMap({ $0 }).contains(where: {
                    Int($0.trimmingCharacters(in: CharacterSet(charactersIn: "号 "))) == number
                }) { return false }
                let calls = trip.passengerStops
                guard let start = calls.firstIndex(where: { $0.station.currentSourceCode == from }),
                      let end = calls[(start + 1)...].first(where: { $0.station.currentSourceCode == to }),
                      calls[start].pickupAllowed, end.dropoffAllowed else { return false }
                if let departure, let seconds = calls[start].departureSeconds, departure != seconds / 60 { return false }
                if let arrival, let seconds = end.arrivalSeconds, arrival != seconds / 60 { return false }
                return true
            }
            result.ambiguous = candidates.count > 1
            if candidates.count == 1, let trip = candidates.first {
                result.warning = nil
                result.trip = trip
                return result
            }
            if result.ambiguous { return result }
        }
        guard let number, !matching.isEmpty else { return result }
        switch TrainServicePatterns.resolve(serviceName: canonical, number: number, day: day,
                                            boardingCode: from, alightingCode: to, in: matching) {
        case .exact(let match) where match.isChecked:
            let codes = match.stops.map(\.sourceCode)
            if let first = codes.firstIndex(of: from), codes.dropFirst(first + 1).contains(to) {
                result.exact = match
                result.warning = nil
            } else { result.warning = "stationMismatch" }
        case .notKnown(.ambiguous, _), .notKnown(.needsDayKind, _): result.ambiguous = true
        default: break
        }
        return result
    }
}

extension TripDraftModel {
    var dateChosen: Bool {
        !isNewTrip || touched.contains(.date) || filledBy[.date] != nil ||
            (hasRecordRoute && Dates.normalizeDateString(draft.date) != nil)
    }

    var typeChosen: Bool {
        !trainType.isEmpty && (!isNewTrip || hasRecordRoute || touched.contains(.trainType) || filledBy[.trainType] != nil)
    }

    var serviceClass: String {
        if trainType.contains("新幹線") { return "highSpeed" }
        if trainType.contains("特急") { return "limitedExpress" }
        return trainType
    }

    var requiresService: Bool {
        typeChosen && ["limitedExpress", "highSpeed"].contains(serviceClass)
    }

    var serviceText: String { limitedExpressName.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// A scanned ticket may already include a service prefix. Leave a
    /// reader-authored number alone when the name is changed separately.
    func detachServicePrefix() {
        guard isNewTrip, !serviceText.isEmpty, !touched.contains(.number),
              let parsed = TrainNumberParser.parse(trainNumber),
              parsed.name.caseInsensitiveCompare(serviceText) == .orderedSame else { return }
        trainNumber = parsed.number.map(String.init) ?? ""
    }

    var resolvedTrainNumber: String {
        let number = trainNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard requiresService, !serviceText.isEmpty, isNewTrip || touched.contains(.serviceName)
            || serviceText == seed.number else { return number }
        if number.isEmpty { return serviceText }
        if number.localizedCaseInsensitiveContains(serviceText) { return number }
        if let region = ticketRegion, Int(number) != nil {
            return TicketServiceType.displayNumber(serviceName: serviceText, serviceNumber: number, region: region) ?? number
        }
        return serviceText + " " + number
    }

    var needsServiceCheck: Bool { isNewTrip && region == .jp && requiresService && !serviceText.isEmpty }

    var guidanceKey: String {
        guard region == .jp, requiresService else { return "" }
        let date = dateChosen ? dayString(departure) : ""
        let start = scheduledClock(isDeparture: true) ?? ""
        let end = scheduledClock(isDeparture: false) ?? ""
        return [date, stationIdentity, serviceClass, serviceText, trainNumber, start, end, companyName]
            .joined(separator: "\u{1f}")
    }

    var mismatchIdentity: String { routeIdentity + "|" + (selectedCorridorID ?? "") }

    var mismatchMessage: String? {
        guard isNewTrip, region == .jp, typeChosen, timetableTrain == nil else { return nil }
        if needsServiceCheck, serviceGuidance.key == guidanceKey {
            if let warning = serviceGuidance.warning { return warning }
            let expected = serviceGuidance.lines
            if !expected.isEmpty {
                let selected = [originLine, destinationLine].compactMap { $0 }
                if selected.contains(where: { expected.isDisjoint(with: ([$0.name] + $0.aliases).map(TrainServiceBranding.canonicalLineName)) }) {
                    return "lineMismatch"
                }
                if let corridor = selectedCorridor {
                    let names = corridor.choice.lineIDs.compactMap { databaseLineName(for: $0) }
                    if !names.isEmpty, expected.isDisjoint(with: names.map(TrainServiceBranding.canonicalLineName)) {
                        return "lineMismatch"
                    }
                    if !serviceGuidance.patterns.isEmpty, !matchesService(corridor) { return "lineMismatch" }
                }
            }
        }
        if serviceClass != "highSpeed", [originLine, destinationLine].compactMap({ $0 })
            .contains(where: { $0.name.contains("新幹線") }) { return "lineMismatch" }
        return nil
    }

    /// Prefer the service's actual calling order to raw distance. A through
    /// working may reverse at a station the shortest path never visits.
    func matchesService(_ corridor: TripRoutePlanner.Corridor) -> Bool {
        guard needsServiceCheck, serviceGuidance.key == guidanceKey,
              !serviceGuidance.patterns.isEmpty else { return false }
        let codes = corridor.choice.stations.map(\.code)
        if codes.first == origin?.key.sourceCode, codes.last == destination?.key.sourceCode {
            return serviceGuidance.patterns.contains { pattern in
                StationTraversal.contains(pattern.calls.map(\.sourceCode), in: codes)
            }
        }
        // A via may be a pass-through station absent from the call list.
        let names = corridor.choice.lineIDs.compactMap { databaseLineName(for: $0) }
        return !names.isEmpty && !serviceGuidance.lines.isEmpty &&
            serviceGuidance.lines.isSuperset(of: names.map(TrainServiceBranding.canonicalLineName))
    }

    func updateGuidance() async {
        let key = guidanceKey
        if automaticMatch != nil, automaticMatch != key {
            // A later user edit must survive withdrawing an automatic match.
            headerBeforeTimetable = nil
            clearTimetable()
        }
        guard !key.isEmpty else { serviceGuidance = .init(); return }
        let kind = serviceClass
        let day = dateChosen ? dayString(departure) : nil
        let name = TrainNumberParser.parse(serviceText)?.name ?? serviceText
        let number = TrainNumberParser.parse(resolvedTrainNumber)?.number
        let from = origin?.key.sourceCode
        let to = destination?.key.sourceCode
        let start = scheduledIsSet(isDeparture: true) ? clockMinutes(departure) : nil
        let end = scheduledIsSet(isDeparture: false)
            ? clockMinutes(arrival) + 1440 * extraDays(from: departure, to: arrival) : nil
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let result = await Task.detached(priority: .userInitiated) {
            EditorServiceGuidance.lookup(key: key, kind: kind, day: day, name: name, number: number,
                                         from: from, to: to, departure: start, arrival: end)
        }.value
        guard !Task.isCancelled, key == guidanceKey else { return }
        serviceGuidance = result
        if plannedIdentity == routeIdentity, routeEdited, !sections.isEmpty { rejoin() }
        guard isNewTrip, !hasRecordRoute, requiredInput == nil, timetableTrain == nil,
              dismissedMatch != key, mismatchMessage == nil,
              vias.isEmpty, originLine == nil, destinationLine == nil, companyName.isEmpty,
              sectionChoices.isEmpty, !allowUnverifiedConnections else { return }
        if let trip = result.trip {
            applyTimetableTrip(trip, automatic: true)
        } else if let match = result.exact {
            var applied = TrainServicePatterns.apply(match.base, to: timetableBase, ridden: isRidden)
            applied.stops = match.stops.map {
                Stop(name: $0.name, n02StationCode: $0.sourceCode, stopType: "passenger_stop", rideSegment: isRidden)
            }
            applied.number = resolvedTrainNumber
            acceptTimetable(applied, automatic: true)
        }
        if timetableTrain != nil { automaticMatch = key }
    }
}

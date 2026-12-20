import RailApplication
import RailCore
import RailPresentation
import SwiftUI

/// Applying a timetable, a service pattern or a completion to the draft,
/// and the record a timetable makes.
extension TripDraftModel {
    var serviceBinding: Binding<String> {
        Binding(get: { self.limitedExpressName }, set: { value in
            guard self.limitedExpressName != value else { return }
            if self.isNewTrip, self.timetableTrain != nil {
                let type = self.trainType
                self.clearTimetable()
                self.trainType = type
                self.markTouched(.trainType)
            }
            self.detachServicePrefix()
            self.markTouched(.serviceName)
            self.limitedExpressName = value
            self.saveIssues = []
        })
    }

    func serviceSuggestions() async -> [String] {
        let options = requiresService ? serviceGuidance.options : []
        let query = options.isEmpty ? limitedExpressName : serviceText
        let code = region.code
        return await Task.detached(priority: .userInitiated) {
            if !options.isEmpty {
                return options.filter { option in
                    query.isEmpty || option.name.localizedCaseInsensitiveContains(query)
                        || option.aliases.contains { $0.localizedCaseInsensitiveContains(query) }
                }.map(\.name)
            }
            let names = TrainServiceBranding.namesByRegion[code] ?? []
            return query.isEmpty ? names : names.filter { $0.localizedCaseInsensitiveContains(query) }
        }.value
    }

    var timetableBase: Train {
        var base = draft
        base.region = region.code
        base.date = dayString(departure)
        base.stops = [origin, destination].enumerated().compactMap { index, station in
            guard let station else { return nil }
            return endpointStop(
                station, stationID: index == 0 ? originStationID : destinationStationID,
                stopType: index == 0 ? "origin" : "destination", ridden: false)
        }
        base.origin = origin?.name ?? ""
        base.destination = destination?.name ?? ""
        return base
    }

    /// Derived on every render (two stops, cheap) so the lookup can never run
    /// against an older copy of the Time section.
    var timetableQuery: Train {
        // Quick match only looks up once the endpoints carry departure and
        // arrival clocks, so the query uses the Time section's values.
        // `registryEpoch` is read so a settle rebuilds this derived train.
        _ = registryEpoch
        var query = timetableBase
        if query.stops.count == 2 {
            writeHeaderClocks(into: &query, departureIndex: 0, arrivalIndex: 1, includingKnown: true)
        }
        return JourneyCompletion.resolvingUniqueStationNames(
            in: query, catalogs: catalog.map { [region.code: $0] } ?? [:])
    }

    /// The reader typed or picked a clock: it is theirs, and the day it falls on.
    func setClock(_ value: Date, isDeparture: Bool) {
        apply(isDeparture ? Patch(departure: value) : Patch(arrival: value), source: .reader)
    }

    /// Remove puts the header back as it was before the timetable filled it.
    /// Only the header's own fields go back; whatever the reader set
    /// elsewhere while the timetable was applied stays theirs.
    func removeTimetable() {
        dismissedMatch = guidanceKey
        if filledBy[.serviceName] == .timetable {
            limitedExpressName = ""
            filledBy[.serviceName] = nil
        }
        clearTimetable()
    }

    /// Restore only values still owned by the applied timetable.
    private func restoreHeaderBeforeTimetable() {
        guard let header = headerBeforeTimetable else { return }
        let kept = header.editedAfterApply
            .union(touched.subtracting(header.touched))
            .union(clearedClocks.subtracting(header.cleared))
        if !kept.contains(.trainType) { trainType = header.trainType }
        if !kept.contains(.departure), !kept.contains(.date) {
            departure = header.departure
            previousDeparture = header.previousDeparture
        }
        if !kept.contains(.arrival), !kept.contains(.arrivalDate) { arrival = header.arrival }
        let restored = Self.headerFields.subtracting(kept)
        touched = touched.subtracting(restored).union(header.touched.intersection(restored))
        clearedClocks = clearedClocks.subtracting(restored).union(header.cleared.intersection(restored))
        for field in restored { filledBy[field] = header.filledBy[field] }
    }

    /// The fields a timetable's header snapshot restores.
    static let headerFields: Set<Field> = [.departure, .arrival, .date, .arrivalDate, .trainType]

    /// A timetable no longer applies: the formation it filled goes with it.
    func clearTimetable() {
        automaticMatch = nil
        clearFormationFill()
        restoreHeaderBeforeTimetable()
        headerBeforeTimetable = nil
        appliedTimetableTripID = nil
        timetableTrain = nil
        timetableRideSpan = nil
        timetableTrainTypeChanged = false
        timetableFailed = false
        saveIssues = []
    }

    /// Scope browsing to a known single line. Do not infer a through
    /// service from coincident station names or from a partial line list.
    var timetableLineHint: String? {
        guard region == .jp, vias.isEmpty else { return nil }
        if let start = originLine, let end = destinationLine {
            return start.id == end.id ? start.name : nil
        }
        let lines = routeLineIDs
        if lines.count == 1, let line = lines.first, let name = databaseLineName(for: line) {
            return name
        }
        guard !routeEdited, let sections = draft.routeSections, !sections.isEmpty,
              sections.allSatisfy({ $0.lineNames?.count == 1 }) else { return nil }
        let names = Set(sections.compactMap { $0.lineNames?.first })
        return names.count == 1 ? names.first : nil
    }

    private func rejectsUnrelatedTimetable(_ lines: [String]) -> Bool {
        guard let hint = timetableLineHint, !lines.isEmpty else { return false }
        let candidates = [hint] + (originLine?.aliases ?? []) + (destinationLine?.aliases ?? [])
        let expected = Set(candidates.map(TrainServiceBranding.canonicalLineName))
        return expected.isDisjoint(with: lines.map(TrainServiceBranding.canonicalLineName))
    }

    /// `automatic` is a timetable a ticket scan found rather than one the
    /// reader picked: it then writes no field the reader set.
    func applyTimetableTrip(_ trip: TrainTimetableDatabase.Trip, automatic: Bool = false) {
        guard !rejectsUnrelatedTimetable(trip.lineSegments.map(\.lineName)) else {
            timetableFailed = true
            return
        }
        guard var drafted = JourneyDraftWork.timetableDraft(
            from: trip, appliedTo: timetableBase, ridden: riddenOverride ?? true) else {
            timetableFailed = true
            return
        }
        // The timetable's own clocks decide the default, by the same rule
        // that files the trip: one still ahead is not ridden yet.
        var timed = drafted.train
        timed.listByDate = nil
        if riddenOverride == nil, TripListRules.initialMembership(
            for: timed, clock: Region.resolved(timetableBase).clock, now: Date()) == .upcoming,
           let unridden = JourneyDraftWork.timetableDraft(
               from: trip, appliedTo: timetableBase, ridden: false) {
            drafted = unridden
        }
        if !automatic { automaticMatch = nil }
        if acceptTimetable(drafted.train, automatic: automatic) {
            if !(automatic && touched.contains(.serviceName)) {
                limitedExpressName = drafted.serviceName
                if !drafted.serviceName.isEmpty { filledBy[.serviceName] = .timetable }
            }
            appliedTimetableTripID = trip.id
            fillFormation(of: trip)
        }
    }

    func applyPattern(_ pattern: TrainServicePatterns.Pattern, reversed: Bool) {
        guard !rejectsUnrelatedTimetable(pattern.lines) else {
            timetableFailed = true
            return
        }
        var train = TrainServicePatterns.apply(pattern, to: timetableBase, reversed: reversed, ridden: isRidden)
        train.trainType = EditorServiceGuidance.kind(pattern)
        let accepted = acceptTimetable(train)
        #if DEBUG
        RailTrace.record("timetable.pattern", "accepted=\(accepted) reversed=\(reversed)")
        #endif
        if accepted {
            limitedExpressName = pattern.name
            filledBy[.serviceName] = .timetable
        }
    }

    @discardableResult
    func acceptTimetable(_ applied: Train, automatic: Bool = false) -> Bool {
        // A formation still being read for an earlier trip must not land here.
        appliedTimetableTripID = nil
        clearFormationFill()
        guard applied.stops.count >= 2 else {
            timetableFailed = true
            return false
        }
        var applied = applied
        var span = 0...(applied.stops.count - 1)
        if origin != nil || destination != nil {
            let codes = orderedWaypoints + applied.stops.compactMap(\.n02StationCode)
            let aliases: [String: String]
            do {
                aliases = try package.map { try loadJourneyStationAliases(for: codes, package: $0) } ?? [:]
            } catch {
                timetableFailed = true
                routeProofFailure = error.localizedDescription
                return false
            }
            func folded(_ code: String) -> String { aliases[code] ?? code }
            let path = applied.stops.map { folded($0.n02StationCode ?? "") }
            let from = origin.map { folded($0.key.sourceCode) }
            let to = destination.map { folded($0.key.sourceCode) }
            let via = vias.map { folded($0.station.key.sourceCode) }
            let ranges = StationTraversal.rideRanges(in: path, from: from, to: to, via: via)
            let matchingTimes = ranges.filter { range in
                let board = applied.stops[range.lowerBound].departure
                let alight = applied.stops[range.upperBound].arrival
                return (!scheduledIsSet(isDeparture: true) || board == nil || board == scheduledClock(isDeparture: true))
                    && (!scheduledIsSet(isDeparture: false) || alight == nil || alight == scheduledClock(isDeparture: false))
            }
            let choices = ranges.count == 1 ? ranges : matchingTimes
            guard choices.count == 1, let chosen = choices.first else {
                timetableFailed = true
                return false
            }
            if chosen != span {
                // Retain only aligned station pairs. Out-of-span service legs
                // must not survive in the saved trip or on the preview map.
                if let sections = applied.routeSections, sections.count == applied.stops.count - 1,
                   chosen.dropLast().allSatisfy({ i in
                       sections[i].fromN02StationCode == applied.stops[i].n02StationCode &&
                       sections[i].toN02StationCode == applied.stops[i + 1].n02StationCode
                   }) {
                    applied.routeSections = Array(sections[chosen.lowerBound..<chosen.upperBound])
                } else {
                    applied.routeSections = nil
                }
                applied.routeConfirmation = nil
                applied.stops = Array(applied.stops[chosen])
                span = 0...(applied.stops.count - 1)
                applied.stops[0].arrival = nil
                applied.stops[0].actualArrival = nil
                applied.stops[span.upperBound].departure = nil
                applied.stops[span.upperBound].actualDeparture = nil
            }
            applied.stops[0].stopType = "origin"
            applied.stops[span.upperBound].stopType = "destination"
            applied.origin = applied.stops[0].name
            applied.destination = applied.stops[span.upperBound].name
        }
        if origin == nil, let code = applied.stops.first?.n02StationCode,
           let station = catalog?.station(StationKey(regionCode: region.code, sourceCode: code)) {
            origin = station
            originLine = nil
            originStationID = applied.stops.first?.stationID
        }
        if destination == nil, let code = applied.stops.last?.n02StationCode,
           let station = catalog?.station(StationKey(regionCode: region.code, sourceCode: code)) {
            destination = station
            destinationLine = nil
            destinationStationID = applied.stops.last?.stationID
        }
        // A second timetable replaces the first. Start its snapshot from the
        // reader's latest header, without inheriting the first one's field owners.
        restoreHeaderBeforeTimetable()
        headerBeforeTimetable = HeaderSnapshot(
            trainType: trainType, departure: departure, arrival: arrival,
            previousDeparture: previousDeparture,
            touched: touched, filledBy: filledBy, cleared: clearedClocks)
        timetableTrain = applied
        timetableRideSpan = span
        timetableTrainTypeChanged = false
        timetableFailed = false
        saveIssues = []
        let type = applied.trainType ?? ""
        let publishedType: String? =
            Self.serviceTypes.contains(type) ? type
            : type.contains("新幹線") ? "highSpeed"
            : type.contains("特急") ? "limitedExpress"
            : type.contains("急行") ? "express"
            : type.contains("快速") ? "rapid" : type.contains("普通") ? "local" : nil
        if let publishedType, !(automatic && touched.contains(.trainType)) {
            trainType = publishedType
            filledBy[.trainType] = .timetable
        }
        let day = applied.date ?? dayString(departure)
        var appliedDeparture: Date?
        var appliedArrival: Date?
        if let time = applied.stops[span.lowerBound].departure,
           let date = timetableDate(day, time: time) {
            appliedDeparture = date
        }
        if let time = applied.stops[span.upperBound].arrival,
           let date = timetableDate(day, time: time) {
            appliedArrival = date
        }
        // The timetable's clocks are not the reader's: nothing becomes touched.
        // A timetable a ticket found leaves a clock the reader set alone.
        if automatic, touched.contains(.departure) || clearedClocks.contains(.departure) { appliedDeparture = nil }
        if automatic, touched.contains(.arrival) || clearedClocks.contains(.arrival) { appliedArrival = nil }
        apply(Patch(departure: appliedDeparture, arrival: appliedArrival), source: .timetable)
        // A timetable the reader chose gives the side a clock again.
        if appliedDeparture != nil { clearedClocks.remove(.departure) }
        if appliedArrival != nil { clearedClocks.remove(.arrival) }
        // A clock the ticket printed stays the ticket's: it is a real time
        // even if this timetable is later removed.
        if appliedDeparture != nil, filledBy[.departure] != .ticket { filledBy[.departure] = .timetable }
        if appliedArrival != nil, filledBy[.arrival] != .ticket { filledBy[.arrival] = .timetable }
        if let appliedDeparture, appliedArrival != nil {
            previousDeparture = appliedDeparture
        }
        return true
    }

    func timetableDate(_ day: String, time: String) -> Date? {
        region.clock.instant(serviceDate: day, clock: time)
    }

    func timetableTimes(_ timetable: Train) -> String {
        let span = timetableRideSpan ?? 0...(timetable.stops.count - 1)
        return [timetable.stops[span.lowerBound].departure, timetable.stops[span.upperBound].arrival]
            .compactMap { $0 }.map(JourneyTimeText.compact).joined(separator: " → ")
    }

    func timetableResult(_ timetable: Train, original train: Train) -> Train {
        var result = timetable
        carryDetails(from: draft, into: &result, original: train)
        result.region = region.code
        let serviceDate = result.date ?? dayString(departure)
        result.date = serviceDate
        if timetableTrainTypeChanged || touched.contains(.trainType) { result.trainType = trainType }
        let span = timetableRideSpan ?? 0...(result.stops.count - 1)
        for index in result.stops.indices {
            result.stops[index].rideSegment = span.contains(index) && isRidden
        }
        let pickerDeparture = clock(
            departure, extraDays: extraDays(from: serviceDate, to: departure))
        if clearedClocks.contains(.departure) {
            result.stops[span.lowerBound].departure = nil
        } else if timeIsSet(.departure), result.stops[span.lowerBound].departure != pickerDeparture {
            result.stops[span.lowerBound].departure = pickerDeparture
        }
        let pickerArrival = clock(
            arrival, extraDays: extraDays(from: serviceDate, to: arrival))
        if clearedClocks.contains(.arrival) {
            result.stops[span.upperBound].arrival = nil
        } else if timeIsSet(.arrival), result.stops[span.upperBound].arrival != pickerArrival {
            result.stops[span.upperBound].arrival = pickerArrival
        }
        // The header shows a saved journey's own number and operator. Only a
        // value the reader changed outranks the timetable's.
        if !companyName.isEmpty, companyName != seed.company {
            commitCompany(companyName, on: &result)
        }
        let typed = trainNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : resolvedTrainNumber
        let number = typed == seed.number.trimmingCharacters(in: .whitespacesAndNewlines) ? "" : typed
        result.number = [number, result.number, limitedExpressName,
                         result.routeSections?.first?.lineNames?.first ?? originLine?.name ?? ""]
            .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? ""
        result.origin = result.stops[span.lowerBound].name
        result.destination = result.stops[span.upperBound].name
        return result
    }

    /// Fields only the details sections edit. A timetable replaces the route
    /// and the service, never these.
    func carryDetails(from source: Train, into result: inout Train, original train: Train) {
        result.id = source.id
        result.notes = source.notes
        result.journeyGroups = source.journeyGroups
        result.style = source.style
        result.visible = source.visible
        // The timetable sets these from the service. Keep the draft's only
        // when the reader typed them in this session.
        if source.numberEn != train.numberEn { result.numberEn = source.numberEn }
        if source.vehicleType != train.vehicleType { result.vehicleType = source.vehicleType }
        // Set, cars, livery and ticket are the reader's or filled into the
        // draft; the timetable's own record never carries them.
        result.rollingStock = source.rollingStock
        result.ticket = source.ticket
        if source.direction != train.direction { result.direction = source.direction }
    }
}

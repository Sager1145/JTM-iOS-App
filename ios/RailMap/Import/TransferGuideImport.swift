import Foundation
import Observation
import RailCore
import RailPresentation
import SwiftUI

// =========================================================================
//  TransferGuideImport.swift — one attempt at turning screenshots into
//  journeys, as a state machine the interface can render.
//
//  Deliberately shaped like ``ImportFlow``, and for the same reason: the
//  store owns the journeys, this owns one attempt at adding some, including
//  the attempts that are abandoned — which never reach the store at all.
//
//  The one decision this type makes that the parser cannot is the one the
//  reader is here for: whether these journeys HAPPENED or are going to. Both
//  produce the same stations, times and geometry; they differ in
//  `ride_segment`, which is what the mileage statistics count. A plan that
//  counted itself would report kilometres nobody has travelled.
// =========================================================================

@MainActor
@Observable
final class TransferGuideImport {

    typealias Recognizer = @Sendable (
        [Data], @escaping @Sendable (Int, Int) -> Void
    ) async throws -> TransferGuideOCR.Reading

    @ObservationIgnored private let recognize: Recognizer
    @ObservationIgnored private var settleRegistration: BundledRegistry.SettledRegistration?

    init(recognize: @escaping Recognizer = { pages, progress in
        try await TransferGuideOCR.read(pages, onProgress: progress)
    }) {
        self.recognize = recognize
        settleRegistration = BundledRegistry.SettledRegistration { [weak self] region in
            guard region.lowercased() == Region.jp.code else { return }
            Task { @MainActor in
                self?.rebuildAfterSettle()
            }
        }
    }

    /// Set when a rebuild ran while Japan's registry was still pending.
    private var builtWhilePending = false
    private var lastExistingIDs: Set<String> = []

    enum Phase {
        case waiting
        case reading(done: Int, total: Int)
        case read
        /// A catalog key and a record value, kept apart. The interface writes
        /// the sentence; `detail` is the megapixel count or the framework's own
        /// message, which is not a key and must never be sent to one.
        case failed(key: String, detail: String)
        /// What was committed. The sheet stays open on this rather than
        /// vanishing: three records arriving silently is indistinguishable
        /// from none arriving.
        case imported(count: Int, saveError: String?)
    }

    /// Everything the preview shows and the reader can change before
    /// committing. A value: cancelling the sheet is the whole undo.
    struct Draft {
        var route: TransferGuide.Route
        var reading: TransferGuideOCR.Reading
        /// The day the journey is on. Seeded from the screenshot where it
        /// printed one and from today where it did not, and editable either
        /// way — a screenshot has no year on it.
        var date: Date
        /// Whether the day came off the screenshot rather than the clock.
        var dateWasRead: Bool
        /// Which app took the screenshot. Worked out from the layout, not from
        /// the reader — there is one door, and it opens on both.
        var source: TransferGuide.Source
        /// The reader's answer to "did this happen?".
        var ridden: Bool
        /// Whether the reader has touched the Ridden/Planned picker. Until
        /// they do, the answer follows the date and the first departure.
        var riddenWasChosen = false
        /// One flag per ridable leg.
        var included: [Bool]
        /// The records as they stand, rebuilt whenever any of the above moves.
        var build: TransferGuide.BuildResult
        /// AI additions are keyed by leg so toggling inclusion cannot move them to another train.
        var completions: [Int: Train] = [:]
        /// Which record each leg became. Kept rather than re-derived from the
        /// endpoints: an out-and-back journey has two legs with the same two
        /// station names, and matching by name would hand the second one the
        /// first one's stations.
        var recordByLeg: [Int: Int] = [:]

        var legs: [TransferGuide.Leg] { route.ridableLegs }

        /// The list every record of this screenshot is filed under, decided
        /// once for the whole journey: from the first included leg's
        /// departure on Japan's clock, by the one rule the editor and the
        /// timetable use. A later leg is never judged on its own, so a leg
        /// cannot land in History while the journey it belongs to is ahead.
        func membership(now: Date) -> TripListMembership {
            let first = legs.indices
                .first { included.indices.contains($0) && included[$0] }
                .flatMap { legs[$0].calls.first?.departure }
            return TransferGuideImport.membership(
                date: date, firstDeparture: first, now: now)
        }
    }

    /// ``TripListRules/initialMembership(date:startClock:clock:now:)`` for a
    /// screenshot journey on `date` whose first departure reads `firstDeparture`.
    nonisolated static func membership(date: Date, firstDeparture: String?, now: Date) -> TripListMembership {
        TripListRules.initialMembership(
            date: RecordDate.text(from: date, in: clock), startClock: firstDeparture,
            clock: clock, now: now)
    }

    private(set) var phase: Phase = .waiting
    /// The file names, for the source row. Screenshots picked from the photo
    /// library have none, so this can be shorter than the page count.
    private(set) var pageNames: [String] = []
    private(set) var draft: Draft?
    private(set) var isCommitting = false
    private var pages: [Data] = []
    /// The current display network's entries — this is what every build used
    /// to use outright. Kept as entries rather than a built `StationIndex` so
    /// a dated build can widen it with the ADR 0011 overlay before grouping.
    private var baseEntries: [StationIndex.Entry] = []
    private var index = StationIndex([])
    private var task: Task<Void, Never>?
    private var readingID = UUID()
    /// The dated index last built, keyed by ISO day — so toggling back and
    /// forth between dates on the picker does not re-scan the overlay every
    /// time. One entry is all a single draft ever needs; this is not a
    /// cross-session cache.
    private var datedIndex: (isoDate: String, index: StationIndex)?

    var isRunning: Bool {
        if case .reading = phase { return true }
        return false
    }

    // MARK: - reading

    /// Reads the chosen screenshots and parses them into a draft.
    ///
    /// Cancels whatever was running: a reader who picks a second set of images
    /// while the first is still being recognised means the second set.
    @discardableResult
    func read(
        pages: [Data], names: [String], stations: [RailNetworkStore.DrawnStation],
        lines: [RailNetworkStore.DrawnLine], existingIDs: Set<String>
    ) -> Task<Void, Never> {
        task?.cancel()
        let readingID = UUID()
        self.readingID = readingID
        draft = nil
        self.pages = pages
        pageNames = names
        baseEntries = Self.entries(stations: stations, lines: lines)
        index = StationIndex(baseEntries)
        datedIndex = nil
        phase = .reading(done: 0, total: 1)

        // A strong capture, not a weak one. `[weak self]` would make `self` a
        // captured VARIABLE, which the progress closure — a `@Sendable` one
        // running off this actor — may not read. The cycle it creates lasts
        // exactly as long as the recognition does, and `cancel()` ends it.
        let operation = Task { [self] in
            do {
                let reading = try await recognize(pages) { done, total in
                    Task { @MainActor in
                        guard self.readingID == readingID, self.isRunning else { return }
                        self.phase = .reading(done: done, total: total)
                    }
                }
                try Task.checkCancellation()
                guard self.readingID == readingID else { return }
                await RegistryIdentityLookup.waitUntilSettled(region: Region.jp.code)
                try Task.checkCancellation()
                guard self.readingID == readingID else { return }
                self.parsed(reading, existingIDs: existingIDs)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, self.readingID == readingID else { return }
                let failure = error as? TransferGuideOCR.Failure
                self.phase = .failed(
                    key: Self.key(for: failure),
                    detail: failure == nil ? error.localizedDescription : Self.detail(failure))
            }
        }
        task = operation
        return operation
    }

    private static func key(for failure: TransferGuideOCR.Failure?) -> String {
        switch failure {
        case .undecodable: "ios.guide.failUndecodable"
        case .tooLarge: "ios.guide.failTooLarge"
        case .noText: "ios.guide.failNoText"
        case .unavailable: "ios.guide.failUnavailable"
        case nil: "ios.guide.failUndecodable"
        }
    }

    private static func detail(_ failure: TransferGuideOCR.Failure?) -> String {
        if case .tooLarge(let megapixels) = failure { return "\(megapixels) MP" }
        return ""
    }

    func cancel() {
        readingID = UUID()
        task?.cancel()
        task = nil
        if case .reading = phase {
            phase = .waiting
        }
    }

    private func parsed(_ reading: TransferGuideOCR.Reading, existingIDs: Set<String>) {
        let read = TransferGuide.read(reading.lines)
        let route = read.route
        let now = Date()
        let today = RecordDate.todayParts(in: Self.clock, at: now)
        var date = RecordDate.date(from: today, in: Self.clock)
        var wasRead = false
        if let month = route.header.month, let day = route.header.day,
            let text = TransferGuide.calendarDate(
                month: month, day: day, year: route.header.year, today: today),
            let parsed = RecordDate.date(from: text, in: Self.clock)
        {
            date = parsed
            wasRead = true
        }

        var draft = Draft(
            route: route,
            reading: reading,
            date: date,
            dateWasRead: wasRead,
            source: read.source,
            // Ridden is on exactly when the journey has already started, by
            // the same rule that files a new trip under History (see
            // ``membership(date:firstDeparture:now:)``). The reader can say
            // otherwise; this is only which answer the screen opens on.
            ridden: Self.membership(
                date: date, firstDeparture: route.ridableLegs.first?.calls.first?.departure,
                now: now) == .past,
            included: route.ridableLegs.map { _ in true },
            build: TransferGuide.BuildResult())
        rebuild(&draft, existingIDs: existingIDs)
        self.draft = draft
        phase = .read
    }

    /// A draft built while the registry was pending is parsed again after it settles.
    private func rebuildAfterSettle() {
        guard builtWhilePending, var draft, case .read = phase else { return }
        builtWhilePending = false
        rebuild(&draft, existingIDs: lastExistingIDs)
        self.draft = draft
    }

    // MARK: - the reader's changes

    func setDate(_ date: Date, existingIDs: Set<String>) {
        guard !isCommitting, var draft else { return }
        draft.date = date
        if !draft.riddenWasChosen { draft.ridden = draft.membership(now: Date()) == .past }
        draft.completions = [:]
        rebuild(&draft, existingIDs: existingIDs)
        self.draft = draft
    }

    func setRidden(_ ridden: Bool, existingIDs: Set<String>) {
        guard !isCommitting, var draft else { return }
        draft.ridden = ridden
        draft.riddenWasChosen = true
        rebuild(&draft, existingIDs: existingIDs)
        self.draft = draft
    }

    func setIncluded(_ included: Bool, at position: Int, existingIDs: Set<String>) {
        guard !isCommitting, var draft, draft.included.indices.contains(position) else { return }
        draft.included[position] = included
        rebuild(&draft, existingIDs: existingIDs)
        self.draft = draft
    }

    func applyCompletion(_ trains: [Train]) {
        guard !isCommitting, var draft, case .read = phase else { return }
        for (leg, index) in draft.recordByLeg where trains.indices.contains(index) {
            guard trains[index].id == draft.build.trains[index].id else { continue }
            draft.completions[leg] = trains[index]
            draft.build.trains[index] = trains[index]
        }
        self.draft = draft
    }

    /// Rebuilds every record from the draft.
    ///
    /// Whole rather than incremental on purpose: the record ids are numbered
    /// by position, the station chain is solved across the WHOLE journey, and
    /// dropping a leg in the middle changes both. Rebuilding four records is
    /// nothing; keeping two ways of producing them in step is not.
    private func rebuild(_ draft: inout Draft, existingIDs: Set<String>) {
        var route = draft.route
        var kept: [TransferGuide.Leg] = []
        var recordByLeg: [Int: Int] = [:]
        for (position, leg) in draft.legs.enumerated()
        where draft.included.indices.contains(position) && draft.included[position] {
            recordByLeg[position] = kept.count
            kept.append(leg)
        }
        route.legs = kept
        draft.recordByLeg = recordByLeg
        let isoDate = RecordDate.text(from: draft.date, in: Self.clock)
        draft.build = TransferGuide.build(
            route: route,
            options: TransferGuide.BuildOptions(
                date: isoDate,
                region: Region.jp.code,
                idPrefix: "yahoo",
                ridden: draft.ridden,
                existingIDs: existingIDs),
            stations: stationIndex(forISODate: isoDate))
        if case .pending = RegistryIdentityLookup.phase(forRegion: Region.jp.code) {
            builtWhilePending = true
            lastExistingIDs = existingIDs
        } else {
            builtWhilePending = false
        }
        func isEmpty(_ value: String?) -> Bool {
            (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        for (leg, recordIndex) in recordByLeg {
            guard let completed = draft.completions[leg],
                  draft.build.trains.indices.contains(recordIndex) else { continue }
            var train = draft.build.trains[recordIndex]
            if isEmpty(train.number) { train.number = completed.number }
            if isEmpty(train.numberEn) { train.numberEn = completed.numberEn }
            if isEmpty(train.trainType) { train.trainType = completed.trainType }
            if isEmpty(train.vehicleType) { train.vehicleType = completed.vehicleType }
            if isEmpty(train.company) {
                RegistryIdentityUpgrade.reassignCompany(completed.company, on: &train)
            }
            if isEmpty(train.direction) { train.direction = completed.direction }

            let completedLines = (completed.routePolicy?.preferredLineNames ?? [])
                .filter { isEmpty($0) == false }
            if (train.routePolicy?.preferredLineNames?.isEmpty ?? true), completedLines.isEmpty == false {
                if train.routePolicy != nil {
                    train.routePolicy?.preferredLineNames = completedLines
                } else {
                    var policy = TrainValidation.canonicalRoutePolicy(nil)
                    policy.preferredLineNames = completedLines
                    train.routePolicy = policy
                }
            }

            for stopIndex in train.stops.indices where completed.stops.indices.contains(stopIndex) {
                guard train.stops[stopIndex].name == completed.stops[stopIndex].name else { continue }
                if isEmpty(train.stops[stopIndex].arrival) {
                    train.stops[stopIndex].arrival = completed.stops[stopIndex].arrival
                }
                if isEmpty(train.stops[stopIndex].departure) {
                    train.stops[stopIndex].departure = completed.stops[stopIndex].departure
                }
                if train.stops[stopIndex].platformNumber == nil {
                    train.stops[stopIndex].platformNumber = completed.stops[stopIndex].platformNumber
                }
            }
            draft.build.trains[recordIndex] = train
        }
    }

    // MARK: - committing

    /// Adds the drafted records to the store and writes it to this device.
    ///
    /// Returns the ids that landed. The store may keep an id of its own where
    /// one collided, which is why this reports what was added rather than what
    /// was asked for.
    @discardableResult
    func commit(into itineraries: ItineraryStore, library: RideLibrary, destination: JourneyGroup? = nil) async -> [String] {
        guard case .read = phase, !isCommitting, let draft else { return [] }
        isCommitting = true
        defer { isCommitting = false }
        itineraries.attach(library)
        // One publication of every accepted screenshot record, then one save.
        // Every leg is filed together, under the list the journey as a whole
        // belongs to, rather than each leg by its own departure.
        // The reader's answer decides the list, so a trip they confirmed as
        // ridden is never filed under Upcoming (nor a planned one in History).
        let membership: TripListMembership = draft.ridden ? .past : .upcoming
        let commit = itineraries.add(draft.build.trains.map { train in
            var filed = train
            filed.listMembership = membership
            if let destination { filed.journeyGroups += [destination] }
            return filed
        })
        let error = await commit.save?.value.error
        phase = .imported(count: commit.outcome.count, saveError: error)
        return commit.outcome
    }

    /// Retrying a failed write saves the current working set without adding
    /// the screenshot's records again or overwriting intervening edits.
    func retrySave(into itineraries: ItineraryStore, library: RideLibrary) async {
        guard case .imported(let count, let saveError) = phase,
              saveError != nil, !isCommitting else { return }
        isCommitting = true
        defer { isCommitting = false }
        itineraries.attach(library)
        let error = await itineraries.saveWorkingSet().value.error
        phase = .imported(count: count, saveError: error)
    }

    // MARK: - the clock

    /// The clock this importer's journeys are dated on.
    ///
    /// Japan's, for the same reason ``index(stations:lines:)`` reads only
    /// Japan's stations: Yahoo! 乗換案内 plans Japanese journeys, so a
    /// screenshot of one is a Japanese journey, and the day it is on is the
    /// day it is on in Japan. Nothing here converts a time the screenshot
    /// printed — 22:47 at 品川 is 22:47, and rewriting it into the reader's
    /// own zone would be this app editing somebody else's timetable.
    nonisolated static let clock = RegionClock.japan

    // MARK: - the station table

    /// The base index, widened with ADR 0011 overlay stations open on
    /// `isoDate`. Cached per date: the picker can be nudged back and forth
    /// before the reader settles, and only the last one matters.
    private func stationIndex(forISODate isoDate: String?) -> StationIndex {
        guard let isoDate else { return index }
        if let cached = datedIndex, cached.isoDate == isoDate { return cached.index }
        let retired = RailHistoryStations.open(RiddenRouteStore.retiredStations(region: "jp"), on: isoDate)
        guard !retired.isEmpty else {
            datedIndex = (isoDate, index)
            return index
        }
        var entries = baseEntries
        for station in retired {
            entries.append(
                StationIndex.Entry(
                    code: station.id,
                    name: station.name,
                    coordinate: Coordinate(lon: station.longitude, lat: station.latitude),
                    line: StationIndex.LineRef(
                        name: station.lineName, operatorName: station.operatorName, colorHex: nil)))
        }
        let widened = StationIndex(entries)
        datedIndex = (isoDate, widened)
        return widened
    }

    /// The rail package as the resolver needs it.
    ///
    /// Japan only, and that is not a limitation being papered over: Yahoo!
    /// 乗換案内 plans Japanese journeys, so a screenshot of one is a Japanese
    /// journey. Offering the region picker the JSON importer has would be
    /// offering a choice with one right answer.
    private static func entries(
        stations: [RailNetworkStore.DrawnStation], lines: [RailNetworkStore.DrawnLine]
    ) -> [StationIndex.Entry] {
        var lineByID: [String: RailNetworkStore.DrawnLine] = [:]
        for line in lines where line.region == .jp { lineByID[line.id] = line }
        var entries: [StationIndex.Entry] = []
        entries.reserveCapacity(stations.count)
        for station in stations where station.region == .jp {
            let line = lineByID[station.lineID]
            entries.append(
                StationIndex.Entry(
                    code: station.stationCode,
                    name: station.name,
                    coordinate: station.coordinate,
                    line: StationIndex.LineRef(
                        name: line?.name ?? "",
                        operatorName: line?.operatorName,
                        colorHex: line?.colorHex)))
        }
        return entries
    }
}

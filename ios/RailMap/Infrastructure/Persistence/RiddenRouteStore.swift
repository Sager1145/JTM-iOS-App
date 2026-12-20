import CryptoKit
import Foundation
import MapKit
import Observation
import os
import RailCore
import RailPresentation

/// Pack-native route status and history-overlay facade over `UserTripTileStore`
/// and `RailPackStore`.
///
/// The legacy JSON `RouteGraph` / `RouteSolver` / `rail-sections*.json` /
/// `RouteCache` pipeline has been retired: `MetalRailHost` compiles every user
/// and sample trip via `PackTripSolver` into `UserTripTileStore.shared`, and
/// `MileageStatisticsStore` computes mileage/coverage directly from `TRPK v2.2`
/// + `UserTripTileStore.shared`.
@MainActor
@Observable
final class RiddenRouteStore {
    struct PhysicalGap: Hashable, Sendable {
        var segmentIndex: Int
        var isBoundary: Bool
        var isUnproven: Bool
    }
    typealias RouteOutcome = RailPresentation.RouteOutcome
    typealias SectionGap = RailPresentation.SectionGap

    struct DrawnSegment: Sendable {
        let segmentIndex: Int
        let partIndex: Int
        let from: String?
        let to: String?
        let sourceCoordinates: [Coordinate]
        let drawnCoordinates: [Coordinate]
        let coordinates: [Coordinate]
        let boundingRect: MKMapRect
        let historyIDs: [String]
        let validFrom: String?
        let validTo: String?
        let temporalKind: RouteGraph.TemporalKind
        let sourcePhysicalPathKeys: [String]?

        init(
            segmentIndex: Int, partIndex: Int = 0, from: String?, to: String?,
            coordinates: [Coordinate], sourceCoordinates: [Coordinate]? = nil,
            country: String,
            historyIDs: [String] = [],
            validFrom: String? = nil,
            validTo: String? = nil,
            temporalKind: RouteGraph.TemporalKind = .current,
            sourcePhysicalPathKeys: [String]? = nil
        ) {
            self.segmentIndex = segmentIndex
            self.partIndex = partIndex
            self.from = from
            self.to = to
            self.sourceCoordinates = sourceCoordinates ?? coordinates
            drawnCoordinates = coordinates
            self.coordinates = AppleMapDatum.display(coordinates, country: country)
            self.historyIDs = historyIDs
            self.validFrom = validFrom
            self.validTo = validTo
            self.temporalKind = temporalKind
            self.sourcePhysicalPathKeys = sourcePhysicalPathKeys
            var bounds = MKMapRect.null
            for coordinate in self.coordinates {
                let point = MKMapPoint(CLLocationCoordinate2D(latitude: coordinate.lat, longitude: coordinate.lon))
                bounds = bounds.union(MKMapRect(origin: point, size: MKMapSize(width: 0.001, height: 0.001)))
            }
            boundingRect = bounds
        }
    }

    struct PackInput: Sendable {
        let train: Train
        let country: String
        let fingerprint: String
        var trainID: String { train.id }

        /// Both the map and manual rebuilds prepare the exact same keys off the UI thread.
        @concurrent static func prepare(_ trains: [Train], inDisplayOrder: Bool) async -> [Self] {
            var inputs = [Self]()
            inputs.reserveCapacity(trains.count)
            for train in inDisplayOrder ? Dates.sortByDateAndDeparture(trains) : trains {
                guard !Task.isCancelled else { return [] }
                let scope = RouteScope(train)
                if !inDisplayOrder && (train.requiresRouteConfirmation || !scope.home.isEnabled) { continue }
                inputs.append(Self(train: train, country: scope.code))
            }
            return inputs
        }

        nonisolated init(train: Train, country: String) {
            self.train = train
            self.country = country
            fingerprint = UserTripTileStore.stableFingerprint(train: train, routeDigest: country)
        }
    }

    struct DrawnRide: Identifiable, Sendable {
        var packInput: PackInput? = nil
        let id: String
        let trainType: String?
        let country: String
        let colorHex: String
        let visible: Bool
        let segments: [DrawnSegment]
        let route: RouteOutcome
        let stops: [Stop]
        var markerPositions: [Int: Coordinate] = [:]
        var resourceWarnings: [String] = []
        var physicalGaps: [PhysicalGap] = []
        var unprovenSegmentIndices: Set<Int> {
            Set(physicalGaps.lazy.filter(\.isUnproven).map(\.segmentIndex))
        }
        var indicesAreAuthoritative = true
        var expectedSectionCount = 0
        var expectedSections: [RouteSection] = []
        var recordedRouteMapping: RecordedRouteMapping? = nil
        var sectionPartRanges: [Int: ClosedRange<Int>] = [:]

        func stopInterval(forSectionIndex index: Int) -> Int? {
            recordedRouteMapping?.stopInterval(forSectionIndex: index)
        }

        func recordedStopIndices(for segment: DrawnSegment) -> (from: Int?, to: Int?) {
            guard let parts = sectionPartRanges[segment.segmentIndex] else { return (nil, nil) }
            return (
                segment.partIndex == parts.lowerBound
                    ? recordedRouteMapping?.stopIndex(atSectionBoundary: segment.segmentIndex) : nil,
                segment.partIndex == parts.upperBound
                    ? recordedRouteMapping?.stopIndex(atSectionBoundary: segment.segmentIndex + 1) : nil)
        }

        let daySpan: Dates.DaySpan
        let geometryDigest: Int
        var strokes: [[Coordinate]] { segments.map(\.coordinates) }
        var vertexCount: Int { strokes.reduce(0) { $0 + $1.count } }
    }

    struct ReloadProgress: Equatable {
        var done: Int
        var total: Int
    }

    enum ReloadMode: Sendable {
        case repair
        case rebuild
    }

    private(set) var reloadsFinished = 0
    private(set) var reloadProgress: ReloadProgress? = nil
    @ObservationIgnored private weak var metalHost: MetalRailHostView?

    var isLoading: Bool { reloadProgress != nil }
    var requestedIsEmpty: Bool { metalHost?.readyForCompile != true }
    var routesSettled: Bool { !isLoading && metalHost?.tripsSettled == true }
    var canReloadAll: Bool { reloadProgress == nil }

    func attachMetalHost(_ host: MetalRailHostView) {
        metalHost = host
    }

    func status(
        forTrainID id: String, pendingConfirmationIDs: Set<String>
    ) -> RideRouteStatus {
        if pendingConfirmationIDs.contains(id) { return .pendingConfirmation }
        if let record = UserTripTileStore.shared.observedRecord(for: id) {
            switch record.kind {
            case .trip: return .resolved(sections: max(1, record.trip?.refs.count ?? 1))
            case .diagnostic: return .unavailable(expected: 1, reason: record.reason ?? "")
            case .tombstone: break
            }
        }
        return .resolving
    }

    @discardableResult
    func resolveAgain(_ train: Train) -> Bool {
        if let host = metalHost {
            Task { @MainActor in
                await host.recompileTrips(mode: .rebuild, trains: [train])
                self.reloadsFinished += 1
            }
            return true
        }
        let country = RouteScope(train).code
        Task.detached(priority: .userInitiated) {
            let input = PackInput(train: train, country: country)
            guard let entry = RailPackStore.shared.entry(for: country) else { return }
            let outcome = entry.compile(train: train, force: true)
            let fp = entry.packFingerprint(trainFingerprint: input.fingerprint)
            _ = try? UserTripTileStore.shared.appendBatch([
                entry.batchEntry(trainID: train.id, fingerprint: fp, outcome: outcome)
            ])
        }
        return true
    }

    func reloadAll(mode: ReloadMode = .repair, trains: [Train]) async {
        guard reloadProgress == nil, let host = metalHost, host.readyForCompile else { return }
        let generation = reloadsFinished
        reloadProgress = ReloadProgress(done: 0, total: max(1, trains.count))
        await host.recompileTrips(mode: mode, trains: trains) { [weak self] done, total in
            guard let self, reloadsFinished == generation else { return }
            reloadProgress = ReloadProgress(done: done, total: max(1, total))
        }
        guard generation == reloadsFinished else { return }
        reloadProgress = nil
        reloadsFinished &+= 1
    }

    func invalidateHostCaches(recompile: Bool = true) {
        metalHost?.invalidateCompiledCaches(recompile: recompile)
    }

    func cancelReloadAll() {
        guard isLoading else { return }
        metalHost?.cancelTripCompile()
        reloadProgress = nil
        reloadsFinished &+= 1
    }

    // MARK: - Pack cache management & history overlays

    @concurrent nonisolated static func discardSolvedRoutes() async {
        try? UserTripTileStore.shared.removeAll()
        RailPackStore.shared.purgeMemory()
        try? FileManager.default.removeItem(at: routeCacheFolder)
    }

    nonisolated static var cachesBase: URL {
        #if DEBUG
        if let override = cacheRootOverride.withLock({ $0 }) { return override }
        #endif
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL.temporaryDirectory
    }

    nonisolated static var routeCacheFolder: URL {
        cachesBase.appending(path: "RailMap/Routes", directoryHint: .isDirectory)
    }

    #if DEBUG
    private nonisolated static let cacheRootOverride = OSAllocatedUnfairLock<URL?>(initialState: nil)

    nonisolated static func setCacheRootForTesting(_ url: URL?) {
        cacheRootOverride.withLock { $0 = url }
    }

    var loadCounters: (cacheHits: Int, solved: Int) {
        (metalHost?.preloadCount ?? 0, metalHost?.solveCount ?? 0)
    }
    #endif

    // MARK: - Bundled rail-history overlay (station admission & retired station picker)

    private enum RailHistoryLoadState: Sendable {
        case absent
        case loaded(RailHistoryOverlay)
        case invalid(String)
    }

    private nonisolated static let overlayByURLCache = OSAllocatedUnfairLock(
        initialState: [URL: RailHistoryOverlay]())
    private nonisolated static let historyStateCache = OSAllocatedUnfairLock(
        initialState: [String: RailHistoryLoadState]())
    private nonisolated static let retiredStationsCache = OSAllocatedUnfairLock(
        initialState: [String: [RetiredStation]]())

    private nonisolated static func railHistoryURL(region: String) -> URL? {
        Bundle.main.url(
            forResource: Region.countrySuffixed("rail-history", country: region),
            withExtension: "json")
    }

    private nonisolated static func historyState(region: String) -> RailHistoryLoadState {
        if let cached = historyStateCache.withLock({ $0[region] }) { return cached }
        let state: RailHistoryLoadState
        if let url = railHistoryURL(region: region) {
            do {
                let overlay = try cachedHistoryOverlay(from: url)
                state = .loaded(overlay)
            } catch {
                state = .invalid(String(describing: error))
            }
        } else {
            state = .absent
        }
        historyStateCache.withLock { $0[region] = state }
        return state
    }

    nonisolated static func cachedHistoryOverlay(from url: URL) throws -> RailHistoryOverlay {
        if let cached = overlayByURLCache.withLock({ $0[url] }) { return cached }
        let overlay = try RailHistoryOverlay.load(from: url)
        overlayByURLCache.withLock { $0[url] = overlay }
        return overlay
    }

    nonisolated static func retiredStations(region: String) -> [RetiredStation] {
        if let cached = retiredStationsCache.withLock({ $0[region] }) { return cached }
        let stations: [RetiredStation]
        if case .loaded(let overlay) = historyState(region: region) {
            stations = RailHistoryStations.directory(overlay)
        } else {
            stations = []
        }
        retiredStationsCache.withLock { $0[region] = stations }
        return stations
    }
}

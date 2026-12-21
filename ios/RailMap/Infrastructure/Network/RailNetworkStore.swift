import Foundation
import MapKit
import RailCore
import RailPresentation
import SwiftUI

/// Lightweight route-badge header store.
///
/// The complete railway network renders on GPU via `MetalRailHost` directly
/// from precompiled `RLPK v7` `.railpack` files.
@MainActor
@Observable
final class RailNetworkStore {
    struct DrawnLine: Identifiable, Sendable {
        let id: String
        let contentID = UUID()
        let lineID: String
        let region: Region
        let name: String
        let nameRoma: String?
        let operatorName: String?
        let color: Color
        let colorDark: Color
        let colorHex: String
        let colorDarkHex: String
        let rank: Int
        let minZoom: Int
        let visibilityLengthKm: Double
        let lodMinZoom: Double
        let lane: Double
        let mapRect: MKMapRect
        let intervals: [[Coordinate]]
        let partSpans: [DisplayTemporalDecoration?]
        let intervalRects: [MKMapRect]
        var vertexCount: Int { intervals.reduce(0) { $0 + $1.count } }

        init(
            id: String, lineID: String, region: Region, name: String,
            nameRoma: String?, operatorName: String?, color: Color,
            colorDark: Color, colorHex: String, colorDarkHex: String,
            rank: Int, minZoom: Int, visibilityLengthKm: Double,
            lodMinZoom: Double, lane: Double, intervals: [[Coordinate]],
            partSpans: [DisplayTemporalDecoration?] = []
        ) {
            self.id = id
            self.lineID = lineID
            self.region = region
            self.name = name
            self.nameRoma = nameRoma
            self.operatorName = operatorName
            self.color = color
            self.colorDark = colorDark
            self.colorHex = colorHex
            self.colorDarkHex = colorDarkHex
            self.rank = rank
            self.minZoom = minZoom
            self.visibilityLengthKm = visibilityLengthKm
            self.lodMinZoom = lodMinZoom
            self.lane = lane
            self.intervals = intervals
            self.partSpans = partSpans
            let rects = intervals.map(Self.boundingRect(of:))
            self.intervalRects = rects
            self.mapRect = rects.reduce(MKMapRect.null) { $0.union($1) }
        }

        private static func boundingRect(of interval: [Coordinate]) -> MKMapRect {
            var rect = MKMapRect.null
            for point in interval {
                let mapPoint = MKMapPoint(
                    CLLocationCoordinate2D(latitude: point.lat, longitude: point.lon))
                rect = rect.union(MKMapRect(origin: mapPoint, size: MKMapSize(width: 0, height: 0)))
            }
            return rect
        }
    }

    struct DrawnStation: Identifiable, Sendable {
        let id: String
        let contentID = UUID()
        let region: Region
        let lineID: String
        let stationCode: String
        let name: String
        let nameRoma: String
        let coordinate: Coordinate
        let colorHex: String
        let minZoom: Int
        let lodMinZoom: Double
        let isTerminal: Bool
        let showsLabel: Bool
        let popup: StationDisplay.PopupModel
        let lane: Double
        let laneBearing: Double?
        var historyId: String? = nil
        var suspensionPeriodID: String? = nil
        var validFrom: String? = nil
        var validTo: String? = nil
        var temporalKind: RouteGraph.TemporalKind = .current
        var isOverlay: Bool = false

        var temporalDecoration: DisplayTemporalDecoration {
            DisplayTemporalDecoration(
                historyId: historyId, validFrom: validFrom, validTo: validTo,
                kind: temporalKind, isOverlayStation: isOverlay,
                suspensionPeriodID: suspensionPeriodID)
        }
    }

    struct RegionLoad: Identifiable, Sendable {
        var region: Region
        var lineCount: Int
        var stationCount: Int
        var elapsed: Duration
        var id: String { region.rawValue }
    }

    struct RegionFailure: Identifiable, Sendable {
        var region: Region
        var message: String
        var id: String { region.rawValue }
    }

    enum LoadState {
        case idle
        case loading(pending: [Region])
        case loaded(regions: [RegionLoad], failures: [RegionFailure], elapsed: Duration)
    }

    private enum LinePreviewError: LocalizedError {
        case unavailable(String)
        var errorDescription: String? {
            if case .unavailable(let id) = self { return "Line preview unavailable: \(id)" }
            return nil
        }
    }

    private(set) var state: LoadState = .idle
    private(set) var lines: [DrawnLine] = []
    private(set) var stations: [DrawnStation] = []
    private(set) var mapLines: [DrawnLine] = []
    private(set) var mapStations: [DrawnStation] = []
    private(set) var activeRegionCount = 0
    private(set) var requestedRegionCount = 0
    private(set) var activeNetworkBytes = 0
    private(set) var networkFailure: String?
    private(set) var networkExtent: MKCoordinateRegion?
    private(set) var badges = RouteBadgeIndex() {
        didSet { journeyLogos.removeAllObjects() }
    }
    @ObservationIgnored private let journeyLogos: NSCache<NSString, JourneyBranding.Logo> = {
        let cache = NSCache<NSString, JourneyBranding.Logo>()
        cache.countLimit = 512
        return cache
    }()

    func logo(for train: Train) -> JourneyBranding.Logo {
        let index = badges // observe the package even on a cache hit
        let generation = RegistryIdentityLookup.providerGeneration
        let key = train.id as NSString
        if let hit = journeyLogos.object(forKey: key), hit.generation == generation, hit.train == train {
            return hit
        }
        let logo = JourneyBranding.Logo(train: train, badges: index, generation: generation)
        journeyLogos.setObject(logo, forKey: key)
        return logo
    }

    @ObservationIgnored var visibleRectProvider: (() -> MKMapRect?)?

    private var badgesLoaded = false

    /// Loads only the lightweight line/operator badge headers (no geometry).
    func loadAll() {
        guard !badgesLoaded else { return }
        badgesLoaded = true
        #if DEBUG
        RailEvents.record(.network, "rail headers loading")
        #endif
        let regions = Region.enabledOrdered
        Task.detached(priority: .utility) {
            var merged = RouteBadgeIndex()
            for region in regions {
                guard let url = Bundle.main.url(forResource: region.packageResource, withExtension: "json"),
                      let data = try? Data(contentsOf: url, options: .mappedIfSafe),
                      let headers = try? JSONDecoder().decode(CompactPackage.Headers.self, from: data)
                else {
                    #if DEBUG
                    await RailEvents.record(.network, "rail headers unavailable", .warning)
                    #endif
                    continue
                }
                merged.merge(RouteBadgeIndex(region: region, headers: headers))
            }
            let built = merged
            await MainActor.run { [weak self] in
                self?.badges = built
                #if DEBUG
                RailEvents.record(.network, "rail headers published")
                #endif
            }
        }
    }

    func ensure(_: Region) {}
    func ensure(regionsIntersecting _: MKMapRect, cameraZoom _: Double) {}
    func ensure(lineIDs _: Set<String>, owner _: String, cameraZoom _: Double, fullDetail _: Bool = false) {}
    func release(owner _: String) {}
    func trimForMemoryPressure() { journeyLogos.removeAllObjects() }

    func linePreview(region: Region, lineID: String) async throws -> RailwayLinePreview {
        let country = region.code
        let package = try await DisplayNetworkCache.shared.package(country: country)
        try Task.checkCancellation()
        guard package.country.lowercased() == country,
              let line = package.lines.first(where: { $0.id == lineID }),
              let preview = try await RailwayLinePreview.make(line: line, country: country) else {
            throw LinePreviewError.unavailable(lineID)
        }
        try Task.checkCancellation()
        return preview
    }
}

import Foundation
import MapKit
import RailCore
import RailPresentation
import TransitCore

/// The mutually exclusive leaves stored in the bundled Japanese area grid.
enum JapanAreaLeaf: String, CaseIterable, Sendable, Hashable {
    case hokkaido, tohoku, kanto, hokuriku, koshin, tokai, kinki, chugoku, shikoku, kyushu, okinawa
}

/// A Japanese sub-region the statistics destination can present as a scope.
enum StatisticsArea: String, CaseIterable, Identifiable, Sendable, Hashable {
    case hokkaido, honshu, tohoku, kanto, hokuriku, koshin, tokai, kinki, chugoku, shikoku, kyushu, okinawa

    var id: String { rawValue }

    var leaves: Set<JapanAreaLeaf> {
        switch self {
        case .honshu: Self.honshuLeaves
        default: JapanAreaLeaf(rawValue: rawValue).map { [$0] } ?? []
        }
    }

    static let honshuAreas: [StatisticsArea] = [.tohoku, .kanto, .hokuriku, .koshin, .tokai, .kinki, .chugoku]

    private static let honshuLeaves = Set(honshuAreas.compactMap { JapanAreaLeaf(rawValue: $0.rawValue) })

    var localizationKey: String { "ios.area.\(rawValue)" }
    var fallbackName: String {
        switch self {
        case .hokkaido: "北海道 Hokkaido"
        case .honshu: "本州 Honshu"
        case .tohoku: "東北 Tohoku"
        case .kanto: "関東 Kanto"
        case .hokuriku: "北陸 Hokuriku"
        case .koshin: "甲信 Koshin"
        case .tokai: "東海 Tokai"
        case .kinki: "近畿 Kinki"
        case .chugoku: "中国 Chugoku"
        case .shikoku: "四国 Shikoku"
        case .kyushu: "九州 Kyushu"
        case .okinawa: "沖縄 Okinawa"
        }
    }
    var systemImage: String { "map" }
}

/// The map and Stats use the same compiled section references. A trip can
/// cross several areas, but contributes only once to an island total.
struct JapanAreaIndex: Sendable {
    private var ids: [JapanAreaLeaf: Set<String>] = [:]
    private var honshu: Set<String> = []

    mutating func insert(_ id: String, in leaves: Set<JapanAreaLeaf>) {
        for leaf in leaves { ids[leaf, default: []].insert(id) }
        if !leaves.isDisjoint(with: StatisticsArea.honshu.leaves) { honshu.insert(id) }
    }

    func members(in area: StatisticsArea) -> Set<String> {
        if area == .honshu { return honshu }
        guard let leaf = JapanAreaLeaf(rawValue: area.rawValue) else { return [] }
        return ids[leaf] ?? []
    }

    @concurrent static func build(trains: [Train]) async throws -> Self {
        guard !trains.isEmpty else { return Self() }
        let grid = JapanAreaGrid.shared
        guard grid.isAvailable, let entry = RailPackStore.shared.entry(for: "jp") else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var index = Self()
        for train in trains {
            try Task.checkCancellation()
            guard Region.resolved(train) == .jp, !train.requiresRouteConfirmation,
                  let trip = entry.compiledJourney(train) else { continue }
            index.insert(train.id, in: grid.leaves(of: trip, pack: entry.pack))
        }
        return index
    }
}

/// Immutable after decoding. Route classification runs off the main actor.
final class JapanAreaGrid: Sendable {
    static let shared = JapanAreaGrid()

    private struct Payload: Decodable, Sendable {
        var leaves: [String]
        var minLon: Double
        var minLat: Double
        var step: Double
        var cols: Int
        var rows: Int
        var rowsRLE: [[Int]]
        var extents: [String: [Double]]

        enum CodingKeys: String, CodingKey {
            case leaves, minLon, minLat, step, cols, rows, extents
            case rowsRLE = "rows_rle"
        }
    }

    private let payload: Payload?
    private let cells: [UInt8]

    private init(bundle: Bundle = .main) {
        guard let url = bundle.url(forResource: "jp-area-grid", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let payload = try? JSONDecoder().decode(Payload.self, from: data),
              payload.step.isFinite, payload.step > 0, payload.cols > 0, payload.rows > 0,
              payload.rows <= 16_000_000 / payload.cols
        else {
            self.payload = nil
            cells = []
            return
        }
        var decoded: [UInt8] = []
        decoded.reserveCapacity(payload.rows * payload.cols)
        for row in payload.rowsRLE.prefix(payload.rows) {
            var values: [UInt8] = []
            var index = 0
            while index + 1 < row.count, values.count < payload.cols {
                let length = min(payload.cols - values.count, max(0, row[index + 1]))
                values.append(contentsOf: repeatElement(UInt8(clamping: row[index]), count: length))
                index += 2
            }
            decoded.append(contentsOf: values.prefix(payload.cols))
            if values.count < payload.cols { decoded.append(contentsOf: repeatElement(0, count: payload.cols - values.count)) }
        }
        if decoded.count < payload.rows * payload.cols {
            decoded.append(contentsOf: repeatElement(0, count: payload.rows * payload.cols - decoded.count))
        }
        self.payload = payload
        cells = Array(decoded.prefix(payload.rows * payload.cols))
    }

    var isAvailable: Bool { payload != nil }

    func leaf(lat: Double, lon: Double) -> JapanAreaLeaf? {
        guard let payload else { return nil }
        let x = (lon - payload.minLon) / payload.step
        let y = (lat - payload.minLat) / payload.step
        // Check the floating-point bounds before converting to Int. NaN,
        // infinity and out-of-grid coordinates have no area.
        guard x >= 0, x < Double(payload.cols), y >= 0, y < Double(payload.rows) else { return nil }
        let column = Int(x), row = Int(y)
        let value = Int(cells[row * payload.cols + column])
        guard value > 0, value <= payload.leaves.count else { return nil }
        return JapanAreaLeaf(rawValue: payload.leaves[value - 1])
    }

    /// Follow only the ridden portion of each section. Bounds, straight
    /// lines over gaps and unproven connections cannot establish a visit.
    func leaves(of trip: CompiledTrip, pack: TripPack) -> Set<JapanAreaLeaf> {
        var result = Set<JapanAreaLeaf>()
        for ref in trip.refs {
            for point in pack.riddenPolyline(ref, lod: TripPack.lodCount) {
                let lon = point.x / Geo.worldMapPoints * 360 - 180
                if let area = leaf(lat: Geo.latitudeDegrees(mapY: point.y), lon: lon) { result.insert(area) }
            }
        }
        return result
    }

    func extent(of leaves: Set<JapanAreaLeaf>) -> MKCoordinateRegion? {
        guard let payload else { return nil }
        let boxes = leaves.compactMap { payload.extents[$0.rawValue] }.filter { $0.count == 4 }
        guard let first = boxes.first else { return nil }
        let minLon = boxes.dropFirst().reduce(first[0]) { min($0, $1[0]) }
        let minLat = boxes.dropFirst().reduce(first[1]) { min($0, $1[1]) }
        let maxLon = boxes.dropFirst().reduce(first[2]) { max($0, $1[2]) }
        let maxLat = boxes.dropFirst().reduce(first[3]) { max($0, $1[3]) }
        guard minLon >= -180, maxLon <= 180, minLat >= -90, maxLat <= 90,
              minLon < maxLon, minLat < maxLat else { return nil }
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2),
            span: MKCoordinateSpan(latitudeDelta: maxLat - minLat, longitudeDelta: maxLon - minLon))
    }
}

#if os(iOS) && !targetEnvironment(macCatalyst)
import MapKit
import RailCore
import TransitCore

/// Only note-bearing journeys and an active place pick need CPU geometry.
/// Metal continues to draw all trips from the original pack inputs.
enum NoteRideGeometry {
    @concurrent static func prepare(_ trains: [Train]) async -> [RiddenRouteStore.DrawnRide] {
        var result: [RiddenRouteStore.DrawnRide] = []
        for train in trains {
            guard !Task.isCancelled else { return [] }
            let country = Region.resolved(train).code
            guard !train.requiresRouteConfirmation,
                  let entry = RailPackStore.shared.entry(for: country),
                  let trip = entry.compiledJourney(train) else { continue }
            let input = RiddenRouteStore.PackInput(train: train, country: country)
            let shifted = AppleMapDatum.gcj02Countries.contains(country)
            var segments: [RiddenRouteStore.DrawnSegment] = []
            var endpoints: [Int: (Coordinate, Coordinate)] = [:]
            for (index, ref) in trip.refs.enumerated() {
                if Task.isCancelled { return [] }
                var points = entry.pack.riddenPolyline(ref, lod: 1).map { point in
                    let ll = MKMapPoint(x: point.x, y: point.y).coordinate
                    let position = Coordinate(lon: ll.longitude, lat: ll.latitude)
                    return shifted ? GCJ02.toWGS84(position) : position
                }
                if ref.startCm > ref.endCm { points.reverse() }
                guard points.count > 1 else { continue }
                let segment = RiddenRouteStore.DrawnSegment(
                    segmentIndex: index, from: nil, to: nil, coordinates: points, country: country)
                if let start = segment.coordinates.first, let end = segment.coordinates.last {
                    endpoints[index] = (start, end)
                }
                segments.append(segment)
            }
            guard !segments.isEmpty else { continue }
            let calls = train.stops.indices.filter { train.stops[$0].stopType != "pass_through" }
            var beads: [Int: Coordinate] = [:]
            if calls.count == trip.stops.count {
                for (index, stop) in zip(calls, trip.stops) {
                    beads[index] = endpoints[Int(stop.legOutRef)]?.0 ?? endpoints[Int(stop.legInRef)]?.1
                }
            }
            result.append(.init(
                packInput: input, id: train.id, trainType: train.trainType, country: country,
                colorHex: "", visible: train.visible != false, segments: segments, route: .resolved,
                stops: train.stops, markerPositions: beads, daySpan: Dates.daySpan(train),
                geometryDigest: input.fingerprint.hashValue))
        }
        return result
    }
}
#endif

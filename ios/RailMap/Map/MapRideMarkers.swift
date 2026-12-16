import Foundation
import RailCore

/// Lightweight stop-position lookup on a `DrawnRide` (used by `TripNoteGeometry`).
enum MapRideMarkers {
    static func stopPositions(of ride: RiddenRouteStore.DrawnRide) -> [Int: Coordinate] {
        var result = ride.markerPositions
        let stops = ride.stops
        guard !stops.isEmpty else { return [:] }
        let unproven = ride.unprovenSegmentIndices
        for segment in ride.segments.sorted(by: { $0.segmentIndex < $1.segmentIndex }) {
            guard let first = segment.coordinates.first,
                  let last = segment.coordinates.last else { continue }
            let endpoints = ride.recordedStopIndices(for: segment)
            if let index = endpoints.from, stops.indices.contains(index),
               agrees(ride, segment, start: true, stop: stops[index]), result[index] == nil {
                result[index] = first
            }
            if !unproven.contains(segment.segmentIndex),
               let index = endpoints.to, stops.indices.contains(index),
               agrees(ride, segment, start: false, stop: stops[index]), result[index] == nil {
                result[index] = last
            }
        }
        return result
    }

    private static func agrees(
        _ ride: RiddenRouteStore.DrawnRide, _ segment: RiddenRouteStore.DrawnSegment,
        start: Bool, stop: Stop
    ) -> Bool {
        let name = start ? segment.from : segment.to
        let section = ride.expectedSections.indices.contains(segment.segmentIndex)
            ? ride.expectedSections[segment.segmentIndex] : nil
        let code = start ? section?.fromN02StationCode : section?.toN02StationCode
        guard (name?.isEmpty == false) || (code?.isEmpty == false) else { return true }
        if !ride.indicesAreAuthoritative, let name, !name.isEmpty,
           !RecordedRouteMapping.sameStation(code: nil, name: name, otherCode: nil, otherName: stop.name) {
            return false
        }
        return RecordedRouteMapping.sameStation(
            code: code, name: name, otherCode: stop.n02StationCode, otherName: stop.name)
    }
}

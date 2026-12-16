import MapKit

/// One edited stop, keyed by the editor's occurrence id rather than its place.
final class DraftStopAnnotation: NSObject, MKAnnotation {
    let occurrenceID: UUID
    dynamic var coordinate: CLLocationCoordinate2D
    let index: Int
    let name: String
    let stopType: String
    let timeText: String
    let stopTypeLabel: String
    let timeLabel: String
    let stackPosition: Int

    init(
        occurrenceID: UUID, coordinate: CLLocationCoordinate2D, index: Int,
        name: String, stopType: String, timeText: String,
        stopTypeLabel: String, timeLabel: String, stackPosition: Int = 0
    ) {
        self.occurrenceID = occurrenceID
        self.coordinate = coordinate
        self.index = index
        self.name = name
        self.stopType = stopType
        self.timeText = timeText
        self.stopTypeLabel = stopTypeLabel
        self.timeLabel = timeLabel
        self.stackPosition = stackPosition
    }
}

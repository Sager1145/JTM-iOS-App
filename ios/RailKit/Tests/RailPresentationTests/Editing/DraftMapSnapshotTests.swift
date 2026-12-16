import Foundation
import RailPresentation
import Testing

struct DraftMapSnapshotTests {
    private func pin(
        _ id: UUID,
        name: String = "Tokyo",
        timeText: String = "09:00",
        dayOffset: Int = 0,
        latitude: Double? = 35.6812,
        longitude: Double? = 139.7671
    ) -> DraftStopPin {
        DraftStopPin(
            occurrenceID: id,
            name: name,
            stopType: "stop",
            timeText: timeText,
            dayOffset: dayOffset,
            latitude: latitude,
            longitude: longitude)
    }

    @Test("Two visits at the same coordinates stay two pins")
    func sameCoordinatesDifferentOccurrencesBothRemain() {
        let first = UUID()
        let second = UUID()
        let pins = [
            pin(first, name: "Tokyo"),
            pin(second, name: "Tokyo"),
        ]
        let snap = DraftMapSnapshot(revision: 1, pins: pins)
        #expect(snap.pins.map(\.occurrenceID) == [first, second])
        #expect(snap.pins[0].latitude == snap.pins[1].latitude)
        #expect(snap.pins[0].longitude == snap.pins[1].longitude)
    }

    @Test("Reordering keeps every occurrence id")
    func reorderDoesNotDropIDs() {
        let first = UUID()
        let second = UUID()
        let alpha = pin(first, name: "A")
        let beta = pin(second, name: "B")
        let new = DraftMapSnapshot(revision: 2, pins: [beta, alpha])
        #expect(new.pins.map(\.occurrenceID) == [second, first])
    }

    @Test("A pin with no coordinate and no clock text is kept as given")
    func nilCoordinatePinIsKept() {
        let id = UUID()
        let unplaced = pin(id, timeText: "", latitude: nil, longitude: nil)
        let snap = DraftMapSnapshot(revision: 3, pins: [unplaced])
        #expect(snap.pins == [unplaced])
        #expect(snap.pins[0].timeText.isEmpty)
    }
}

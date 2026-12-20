import Foundation
import Testing
import TransitCore
@testable import RailMap

struct TripStationLabelsTests {
    private let visible = CGRect(x: 12, y: 64, width: 320, height: 340)

    private func camera(_ z: Double) -> CameraState {
        CameraState(center: Vec2(130_000_000, 106_000_000),
                    mapPointsPerPoint: 1_048_576 / pow(2, z),
                    viewportPt: Vec2(390, 844), contentScale: 3)
    }

    private func checkBoxes(_ result: LabelLayoutResult) {
        for (i, item) in result.stations.enumerated() {
            #expect(item.textStyle.font.size >= 12)
            for corner in item.box.corners {
                #expect(corner.x >= visible.minX && corner.x <= visible.maxX)
                #expect(corner.y >= visible.minY && corner.y <= visible.maxY)
            }
            for other in result.stations.dropFirst(i + 1) {
                #expect(!item.box.intersects(other.box))
            }
        }
    }

    @Test func terminalsStaySeparateAtEveryZoomAndOnTheWayBack() {
        let candidates = (0..<50).map { i in
            TripStationLabels.Candidate(station: i, text: "Station \(i)",
                point: Vec2(130_000_000 + Double(i) * 100, 106_000_000 - Double(i) * 50),
                role: i < 2 ? .endpoint : i < 25 ? .stop : .pass, lines: i % 12, firstZoom: 10)
        }
        let source = TripStationLabels(candidates: candidates, selected: true, measurer: FixedAdvanceMeasurer())
        for z in stride(from: 1.0, through: 22, by: 0.5) {
            let labels = source.layout(camera: camera(z), dark: false, visibleRect: visible)
            #expect(Set(labels.stations.prefix(2).map(\.station)) == [0, 1])
            checkBoxes(labels)
            let projected = TripStationLabels.reproject(labels, camera: camera(z - 1), visibleRect: visible)
            #expect(projected.stations.count >= 2)
            checkBoxes(projected)
        }
    }

    @Test func denseCallsPreferHubsBeforeEvenLargerPassThroughs() {
        let p = camera(12).map(Vec2(170, 180))
        let candidates = (0..<50).map { i in
            TripStationLabels.Candidate(station: i, text: "Call \(i)", point: p,
                role: i < 25 ? .stop : .pass, lines: i, firstZoom: 8)
        }
        let source = TripStationLabels(candidates: candidates, selected: false, measurer: FixedAdvanceMeasurer())
        let result = source.layout(camera: camera(12), dark: true, visibleRect: visible)
        #expect(result.stations.first?.station == 24)
        #expect(result.stations.allSatisfy { $0.station < 25 })
        checkBoxes(result)
    }
}

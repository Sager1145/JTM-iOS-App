import Testing
import TransitCore

struct PhoneStationLabelTests {
    @Test func overviewUsesGraphBeforeIconWindowAndKeepsDesktopGates() throws {
        let camera = CameraState(center: .zero, mapPointsPerPoint: 1, viewportPt: Vec2(390, 844), contentScale: 3)
        let line = GraphLine(id: "r", name: "Route", nameEn: "", badge: nil, system: 0,
                             rgba: RGBA8(r: 0, g: 0, b: 0, a: 255), group53: -1, attr10: nil,
                             attr57: nil, routeType: 100, minZoom: 6)
        let records = (0..<48).map { (i: Int) -> StationRecord in
            let point = Vec2(Double(i % 3 - 1) * 105, Double(i / 3 - 8) * 47)
            return StationRecord(id: "s\(i)", transitId: nil, name: "Station \(i)", nameEn: "",
                          point: point,
                          node: nil, lines: [0], parent: nil, children: [], attributes: [:],
                          minZoomRank: i == 22 ? 8 : 14, maxZoomRank: 0, specialFlag: false, labelSuppressed: false)
        }
        let graph = try RailGraph(lines: [line], nodes: [], links: [], stations: records, tileZoom: 8)
        let layout = LabelLayout()
        func labels(_ z: Double, phone: Bool) -> [StationLabelPlacement] {
            layout.layout(camera: camera, zoom: StyleZoom(z: z), lines: [], markers: [], graph: graph,
                          labelStyle: { _ in nil }, textStyles: .none, tileLanguage: "en",
                          profile: HostLabelProfile(stationDotsOnly: true, phoneStationLabels: phone),
                          measurer: FixedAdvanceMeasurer()).stations
        }
        for z in [4.0, 6, 7.99, 8, 9, 10.99, 11, 12.99] {
            #expect(labels(z, phone: false).isEmpty)
            let phone = labels(z, phone: true)
            #expect(phone.first?.station == 22)
            #expect(phone.count <= (z < 8 ? 7 : z < 11 ? 14 : 28))
            for (index, station) in phone.enumerated() {
                #expect(station.textStyle.font.size >= 12)
                for other in phone.prefix(index) {
                    #expect(!station.box.bounds.intersects(other.box.bounds))
                }
            }
        }
        #expect(labels(13, phone: true).isEmpty)
    }
}

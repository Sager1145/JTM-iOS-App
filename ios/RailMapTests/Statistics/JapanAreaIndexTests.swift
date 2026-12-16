import Testing
@testable import RailMap

struct JapanAreaIndexTests {
    @Test func crossRegionTripsCountOncePerArea() {
        var index = JapanAreaIndex()
        index.insert("through", in: [.kanto, .tokai, .kyushu])
        index.insert("local", in: [.kanto])
        index.insert("island", in: [.hokkaido])
        index.insert("unresolved", in: [])
        #expect(index.members(in: .honshu) == ["through", "local"])
        #expect(index.members(in: .kanto) == ["through", "local"])
        #expect(index.members(in: .tokai) == ["through"])
        #expect(index.members(in: .kyushu) == ["through"])
        #expect(index.members(in: .hokkaido) == ["island"])
        #expect(index.members(in: .okinawa).isEmpty)
    }

    @Test func gridRejectsInvalidCoordinatesBeforeIntegerConversion() throws {
        let grid = JapanAreaGrid.shared
        try #require(grid.isAvailable)
        #expect(grid.leaf(lat: 35.6812, lon: 139.7671) == .kanto)
        #expect(grid.leaf(lat: 43.0686, lon: 141.3507) == .hokkaido)
        for invalid in [Double.nan, .infinity, -.infinity, .greatestFiniteMagnitude] {
            #expect(grid.leaf(lat: invalid, lon: 139.7671) == nil)
            #expect(grid.leaf(lat: 35.6812, lon: invalid) == nil)
        }
        for area in StatisticsArea.allCases {
            #expect(grid.extent(of: area.leaves) != nil)
        }
    }
}

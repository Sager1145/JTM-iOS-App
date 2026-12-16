import RailCore
import Testing
@testable import RailPresentation

struct JourneyGroupTripFilterTests {
    private func entry(_ id: String, day: String? = "2026-01-01", time: String? = "25:15",
                       type: String = "Rapid") -> JourneyGroupTripFilter.Entry {
        var train = Train(id: id, date: day, number: "312M", origin: "東京", destination: "大阪",
                          stops: [Stop(name: "東京", departure: time), Stop(name: "Nagoya"),
                                  Stop(name: "Kyoto", stopType: "pass"), Stop(name: "大阪")], region: "jp")
        train.trainType = type
        return .init(train: train, companies: ["East", "West"], endpointAliases: ["Tokyo", "Osaka"])
    }

    @Test func endpointSearchExcludesIntermediateStopsAndTrainNumbers() {
        let entries = [entry("a")]
        var filter = JourneyGroupTripFilter()
        for station in ["東京", "Tokyo", "大阪", "osaka"] {
            filter.station = station
            #expect(filter.matchingIDs(in: entries, query: "312M") == ["a"])
        }
        for station in ["Nagoya", "Kyoto", "312M"] {
            filter.station = station
            #expect(filter.matchingIDs(in: entries).isEmpty)
        }
        filter.station = ""
        #expect(filter.matchingIDs(in: entries, query: "Nagoya").isEmpty)
    }

    @Test func filtersIntersectAndReset() {
        let entries = [entry("a"), entry("b", day: "2026-01-02"), entry("c", type: "Local"),
                       entry("d", day: nil), entry("e", time: nil)]
        var filter = JourneyGroupTripFilter()
        filter.company = "West"
        filter.trainType = "Rapid"
        filter.serviceDays = "2026-01-01"..."2026-01-01"
        filter.departure = .init(start: 75, end: 75)
        #expect(filter.matchingIDs(in: entries) == ["a"])
        filter.company = "East"
        #expect(filter.matchingIDs(in: entries) == ["a"])
        filter.company = "Other"
        #expect(filter.matchingIDs(in: entries).isEmpty)
        filter = .init()
        #expect(filter.matchingIDs(in: entries).count == entries.count)
    }

    @Test func editableDateAndTimeBounds() throws {
        var fields = JourneyGroupTripFilter.Bounds()
        #expect(JourneyGroupTripFilter.Bounds.formatted("20260101", date: true) == "2026-01-01")
        #expect(JourneyGroupTripFilter.Bounds.formatted("815", date: false) == "08:15")
        fields.firstDay = "20260101"
        let day = try #require(fields.applying(to: .init()))
        #expect(day.serviceDays == "2026-01-01"..."2026-01-01")
        fields.lastDay = "2026/01/02"
        fields.fromTime = "2200"
        fields.untilTime = "2:00"
        let range = try #require(fields.applying(to: day))
        #expect(range.serviceDays == "2026-01-01"..."2026-01-02")
        #expect(range.departure == .init(start: 1320, end: 120))
        fields.lastDay = "2025-12-31"
        #expect(!fields.validDays)
        fields.firstDay = "2025-02-29"
        #expect(fields.applying(to: .init()) == nil)
        fields = .init()
        fields.fromTime = "24:00"
        #expect(!fields.validTimes)
        fields.fromTime = "9:15"
        #expect(fields.applying(to: range)?.departure == .init(start: 555, end: 1439))
        #expect(JourneyGroupTripFilter.Bounds().applying(to: range) == .init())
    }

    @Test func inclusiveOvernightClockWindow() {
        let entries = [entry("a", time: "22:00"), entry("b", time: "26:00"),
                       entry("c", time: "21:59"), entry("d", time: "02:01"), entry("e", time: "24:30")]
        var filter = JourneyGroupTripFilter()
        filter.departure = .init(start: 22 * 60, end: 120)
        #expect(filter.matchingIDs(in: entries) == ["a", "b", "e"])
    }
}

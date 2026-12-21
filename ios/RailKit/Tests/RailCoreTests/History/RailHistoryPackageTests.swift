import Foundation
import Testing

@_spi(Testing) @testable import RailCore

struct RailHistoryPackageTests {
    /// Generate a boundary assertion from every shipped temporal feature and
    /// retirement rule. This catches a newly added event whose switch day is
    /// off by one without adding a hand-written route for each fragment.
    @Test func allHistoryIntervalsUseHalfOpenBoundaries() throws {
        let overlay = try RailHistoryOverlay.load(from: PortFixtures.repositoryRoot().appending(path: "app/data/rail-history.json"))
        var intervals = overlay.sections.map {
            ($0.properties.validFrom, $0.properties.validTo)
        }
        intervals += overlay.stations.map {
            ($0.properties["valid_from"]?.jsString, $0.properties["valid_to"]?.jsString)
        }
        intervals += overlay.retirements.map { ($0.validFrom, $0.validTo) }
        #expect(intervals.count >= 900)

        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)!
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        for (from, to) in intervals {
            if let from {
                let date = try #require(formatter.date(from: from))
                let before = try #require(formatter.calendar.date(byAdding: .day, value: -1, to: date))
                #expect(!RouteGraph.RailValidity.isValid(
                    validFrom: from, validTo: to, on: formatter.string(from: before)))
                #expect(RouteGraph.RailValidity.isValid(
                    validFrom: from, validTo: to, on: from))
            }
            if let to {
                let date = try #require(formatter.date(from: to))
                let before = try #require(formatter.calendar.date(byAdding: .day, value: -1, to: date))
                #expect(RouteGraph.RailValidity.isValid(
                    validFrom: from, validTo: to, on: formatter.string(from: before)))
                #expect(!RouteGraph.RailValidity.isValid(
                    validFrom: from, validTo: to, on: to))
            }
        }
    }
}

import Foundation
import Testing
@testable import RailCore

struct RailIntervalCodeTests {
    @Test func allPackageIntervalsHaveUniqueCodes() throws {
        let package = try PortFixtures.package(country: "jp")
        let codes = package.lines.flatMap { RailIntervalCodes.intervals(for: $0).map(\.code) }
        #expect(codes.count == package.lines.reduce(0) { $0 + $1.segments.count })
        #expect(Set(codes).count == codes.count)
    }

    @Test func timetableNexCarriesPhysicalIntervalsThroughProjection() throws {
        let database = try TrainTimetableDatabase.bundled(bundle: .module)
        let query = try database.trip(id: "jr-east.narita-express.1.2001m.exact-2026-09-30", on: "2026-09-30")
        let trip = try #require(query)
        let draft = Train(id: "nex-projection", date: nil, number: "", origin: "", destination: "", stops: [])
        let projected = try #require(trip.publishedStopsDraft(to: draft))
        let tunnel = try #require(projected.routeSections?.first {
            $0.fromN02StationCode == "004095" && $0.toN02StationCode == "003766"
        })
        #expect(tunnel.lineIDs == ["jp-東日本旅客鉄道-総武線-3"])
        #expect(tunnel.sectionCodes == ["jp-東日本旅客鉄道-総武線-3@003872:004095",
                                       "jp-東日本旅客鉄道-総武線-3@003766:003872"])
        let decoded = try JSONDecoder().decode(Train.self, from: JSONEncoder().encode(projected))
        #expect(decoded.routeSections == projected.routeSections)
    }
}

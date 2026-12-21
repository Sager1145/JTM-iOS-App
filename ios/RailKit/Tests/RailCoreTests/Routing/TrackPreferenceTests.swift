import Foundation
import Testing
@testable import RailCore

/// A passenger can force the other track of a confirmed one-direction track
/// pair (日豊線 / 日豊線-p1 at 立石). It is a Swift-only section field: absent
/// data reads exactly as before, and a branch is never a track pair.
@Suite(.serialized)
struct TrackPreferenceTests {
    static let parentID = "jp-九州旅客鉄道-日豊線"
    static let pairedID = parentID + "-p1"

    // MARK: Coding

    @Test("Old JSON decodes with no preference and a nil preference is not encoded")
    func codingDefaults() throws {
        let old = Data(#"{"from":"A","to":"B","from_n02_station_code":null,"to_n02_station_code":null}"#.utf8)
        let section = try JSONDecoder().decode(RouteSection.self, from: old)
        #expect(section.trackPreference == nil)
        let encoded = String(decoding: try JSONEncoder().encode(section), as: UTF8.self)
        #expect(!encoded.contains("track_preference"))
    }

    @Test("A set preference round-trips; an unknown or mistyped value becomes nil")
    func codingValues() throws {
        var section = RouteSection(from: "A", to: "B")
        section.trackPreference = .down
        let data = try JSONEncoder().encode(section)
        #expect(String(decoding: data, as: UTF8.self).contains(#""track_preference":"down""#))
        #expect(try JSONDecoder().decode(RouteSection.self, from: data).trackPreference == .down)
        for bad in [#""sideways""#, "7", "null", "[]"] {
            let json = Data(#"{"from":"A","to":"B","track_preference":\#(bad)}"#.utf8)
            #expect(try JSONDecoder().decode(RouteSection.self, from: json).trackPreference == nil, "\(bad)")
        }
    }

    @Test("Import accepts up and down and rejects anything else; export keeps the field")
    func importAndExport() throws {
        for value in [TrackPreference.up, .down] {
            let json = try TrainValidation.JSON.parse(#"{"from":"A","to":"B","track_preference":"\#(value.rawValue)"}"#)
            let imported = try TrainValidation.normalizeImportedRouteSection(json)
            #expect(imported.trackPreference == value)
            var section = RouteSection(from: "A", to: "B", fromN02StationCode: "A", toN02StationCode: "B",
                                       lineNames: ["l"], operatorNames: ["o"])
            section.trackPreference = value
            let train = Train(id: "t", date: "2026-07-27", number: "T", origin: "A", destination: "B",
                routeSections: [section],
                stops: [Stop(name: "A", n02StationCode: "A", departure: "10:00", stopType: "origin"),
                        Stop(name: "B", n02StationCode: "B", arrival: "10:30", stopType: "destination")])
            #expect(TrainValidation.normalizeExportTrain(train).routeSections?.first?.trackPreference == value)
            #expect(try TrainValidation.normalizeImportedRouteSection(StoreOperations.json(imported)).trackPreference == value)
        }
        let bad = try TrainValidation.JSON.parse(#"{"from":"A","to":"B","track_preference":"left"}"#)
        #expect(throws: (any Error).self) { try TrainValidation.normalizeImportedRouteSection(bad) }
        let plain = try TrainValidation.JSON.parse(#"{"from":"A","to":"B"}"#)
        #expect(try TrainValidation.normalizeImportedRouteSection(plain).trackPreference == nil)
    }

    // MARK: Applicability

    private static func rows(_ package: CompactPackage) -> [CompactPackage.Line] { package.lines }

    @Test("The override is offered only where it can work")
    func overridablePairs() throws {
        let package = try PortFixtures.package(country: "jp")
        let catalog = PairedTracks.Catalog.bundled.validated(against: package)
        func code(_ name: String, row: String) throws -> String {
            try #require(package.lines.first { $0.id == row }?.stations.first { $0.name == name }?.id)
        }
        let nikkou = Self.parentID
        func section(_ from: String, _ to: String, row: String, ids: [String]? = nil, codes: [String]? = nil) throws -> RouteSection {
            RouteSection(from: from, to: to, fromN02StationCode: try code(from, row: row),
                         toN02StationCode: try code(to, row: row), lineIDs: ids, sectionCodes: codes)
        }
        #expect(!catalog.overridablePairs(for: try section("杵築", "中津", row: nikkou), rows: package.lines).isEmpty)
        #expect(!catalog.overridablePairs(for: try section("杵築", "中津", row: nikkou, ids: [Self.parentID, Self.pairedID]),
                                          rows: package.lines).isEmpty)
        #expect(catalog.overridablePairs(for: try section("杵築", "中津", row: nikkou, ids: [Self.parentID]),
                                         rows: package.lines).isEmpty, "line ids exclude the paired row")
        #expect(catalog.overridablePairs(for: try section("杵築", "中津", row: nikkou, codes: ["x"]),
                                         rows: package.lines).isEmpty, "authored interval codes")
        #expect(catalog.overridablePairs(for: try section("中津", "宇佐", row: nikkou), rows: package.lines).isEmpty,
                "outside the span")
        let tokaido = "jp-東海旅客鉄道-東海道線-2"
        #expect(!catalog.overridablePairs(for: try section("大垣", "関ヶ原", row: tokaido), rows: package.lines).isEmpty)
        #expect(catalog.overridablePairs(for: try section("大垣", "垂井", row: tokaido), rows: package.lines).isEmpty,
                "垂井 is strictly inside the span the down bypass skips")
        #expect(catalog.overridablePairs(for: try section("垂井", "関ヶ原", row: tokaido), rows: package.lines).isEmpty)
    }
}

import Foundation
import Testing
@testable import RailCore

struct RegionConnectivityTests {
    @Test("no two supported regions are connected")
    func supportedRegionsAreMutuallyUnconnected() {
        let regions = ["jp", "tw", "hk", "mo"]
        for a in regions {
            #expect(RegionConnectivity.isSupported(a))
            #expect(RegionConnectivity.areConnected(a, a))
            for b in regions where a != b {
                #expect(!RegionConnectivity.areConnected(a, b), "\(a)-\(b)")
            }
        }
    }

    @Test("kr and cn are unsupported and unconnected")
    func unsupportedRegions() {
        for region in ["kr", "cn"] {
            #expect(!RegionConnectivity.isSupported(region))
            #expect(!RegionConnectivity.supportedRegions.contains(region))
            #expect(RegionConnectivity.region(ofCode: region == "kr" ? "kr-official-busan" : "CN-12306-XJA") == nil)
        }
        #expect(!RegionConnectivity.areConnected("hk", "cn"))
        #expect(!RegionConnectivity.areConnected("cn", "cn"))
        #expect(RegionConnectivity.connectedRegions(of: "hk") == ["hk"])
    }

    @Test("the shipped connectivity data lists only supported regions and no links")
    func shippedDataListsOnlySupportedRegions() throws {
        let url = try #require(Bundle.module.url(forResource: "region-connectivity", withExtension: "json"))
        let doc = try JSONDecoder().decode(
            RegionConnectivity.Document.self, from: Data(contentsOf: url))
        #expect(Set(doc.regions.map(\.code)) == ["jp", "tw", "hk", "mo"])
        #expect(doc.regions.allSatisfy { $0.supported })
        #expect(doc.links.isEmpty)
    }

    @Test("firstUnconnectedPair finds a jp plus tw trip and ignores single-region trips")
    func firstPair() {
        let pair = RegionConnectivity.firstUnconnectedPair(
            stationIDs: ["st:jp:a", "st:jp:b", "st:tw:c", nil])
        #expect(pair?.0 == "jp")
        #expect(pair?.1 == "tw")
        #expect(RegionConnectivity.firstUnconnectedPair(stationIDs: ["st:hk:a", "st:hk:b"]) == nil)
        #expect(RegionConnectivity.region(ofStationID: "st:kr:x") == nil)
    }

    private func section(from: String, to: String) -> RouteSection {
        RouteSection(from: "O", to: "T", fromN02StationCode: "O", toN02StationCode: "T",
                     fromStationID: from, toStationID: to)
    }

    // MARK: store and data

    @Test("a tw trip survives encode and decode")
    func twTripRoundTrips() throws {
        var train = StoreOperations.createBlankTrain(country: "tw")
        train.region = "tw"
        train.number = "G1"
        let decoded = try JSONDecoder().decode(Train.self, from: JSONEncoder().encode(train))
        #expect(decoded.region == "tw")
        #expect(decoded.number == "G1")
    }

    @Test("an imported trip spanning unconnected regions is kept and reported, not rejected")
    func importFlagsCrossRegion() throws {
        var train = StoreOperations.createBlankTrain(country: "jp")
        train.number = "X1"
        train.routeSections = [section(from: "st:jp:o", to: "st:tw:t")]
        let json = StoreOperations.json(train)
        let pair = try #require(TrainValidation.crossRegionPair(json))
        #expect(pair.0 == "jp" && pair.1 == "tw")
        _ = try TrainValidation.normalizeImportedTrain(json)
        // Free-text keys are not inspected.
        var named = StoreOperations.createBlankTrain(country: "jp")
        named.origin = "st:tw:fake"
        #expect(TrainValidation.crossRegionPair(StoreOperations.json(named)) == nil)
    }

    @Test("an unsupported source code names no region and never merges")
    func sourceCodesDoNotMerge() {
        #expect(RegionConnectivity.region(ofCode: "CN-OSM-N1") == nil)
        #expect(RegionConnectivity.region(ofCode: "123456") == "jp")
        #expect(!RegionConnectivity.allConnected(["hk", "cn"]))
        #expect(RegionConnectivity.allConnected(["hk"]))
    }

    @Test("Hong Kong data carries no XRL or West Kowloon")
    func hkDataHasNoXrl() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // feature subfolder
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let files = ["app/data/rail-sections-hk.json", "app/data/stations-hk.json",
                     "app/public/rail/hk-2025.json"]
        for file in files {
            let text = try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8)
            for needle in ["cn-guangshengan-hsr", "XJA", "西九龍", "西九龙", "West Kowloon"] {
                #expect(!text.contains(needle), "\(file) contains \(needle)")
            }
        }
    }
}


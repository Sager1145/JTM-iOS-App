import Foundation
import Testing
@testable import RailCore

struct DirectionalAlignmentSelectionTests {
    struct Case: Sendable {
        let base: String
        let pair: String
        let forward: Bool
    }

    static let cases: [Case] = [
        .init(base: "jp-九州旅客鉄道-日豊線", pair: "p1", forward: false),
        .init(base: "jp-北海道旅客鉄道-函館線", pair: "p1", forward: true),
        .init(base: "jp-東日本旅客鉄道-上越線", pair: "p1", forward: false),
        .init(base: "jp-東日本旅客鉄道-上越線", pair: "p2", forward: false),
        .init(base: "jp-東日本旅客鉄道-奥羽線", pair: "p1", forward: false),
        .init(base: "jp-東日本旅客鉄道-東北線", pair: "p2", forward: false),
        .init(base: "jp-東海旅客鉄道-東海道線-2", pair: "p1", forward: true),
        .init(base: "jp-西日本旅客鉄道-北陸線", pair: "p1", forward: true),
    ]

    @Test("Hatsuhara's loop serves the up direction; the crossing straight serves down")
    func hokurikuLoopUsesUpDirection() throws {
        // JR West's own description identifies the loop and its grade-separated
        // crossing: https://www.westjr.co.jp/company/info/issue/bsignal/26_vol_207/area/
        let package = try PortFixtures.package(country: "jp")
        let baseID = "jp-西日本旅客鉄道-北陸線"
        let base = try #require(package.lines.first { $0.id == baseID })
        let loop = try #require(package.lines.first { $0.id == baseID + "-p1" })
        let first = try #require(loop.stations.first)
        let last = try #require(loop.stations.last)
        #expect(first.name == "敦賀" && last.name == "新疋田")
        #expect(loop.stationOrderDirection == "up")
        #expect(loop.alignmentDirection == "up")
        #expect(base.alignmentPairs.first { $0.with == loop.id }?.direction == "down")
        #expect(RailwayDirection.allowedDirections(for: loop, intervalIndex: 0) == [1])
        let up = RailwayRouteChoices.choices(package: package, originCode: first.id, destinationCode: last.id)
        let down = RailwayRouteChoices.choices(package: package, originCode: last.id, destinationCode: first.id)
        #expect(up.contains { $0.lineIDs.contains(loop.id) })
        #expect(!down.contains { $0.lineIDs.contains(loop.id) })
    }

    @Test("Matsubara tunnel carries only down trains: p1 allows 白沢→陣場, the parent 陣場→白沢")
    func ouMatsubaraTunnelDirection() throws {
        // https://ja.wikipedia.org/wiki/矢立峠 and OSM way 487965538.
        let package = try PortFixtures.package(country: "jp")
        let base = try #require(package.lines.first { $0.id == "jp-東日本旅客鉄道-奥羽線" })
        let pair = try #require(package.lines.first { $0.id == "jp-東日本旅客鉄道-奥羽線-p1" })
        #expect(pair.stations.map(\.name) == ["陣場", "白沢"])
        // Stored order is 陣場→白沢 (+1); 白沢→陣場 is -1.
        #expect(RailwayDirection.allowedDirections(for: pair, intervalIndex: 0) == [-1])
        let jin = try #require(base.stations.firstIndex { $0.name == "陣場" })
        let shira = try #require(base.stations.firstIndex { $0.name == "白沢" })
        #expect(jin < shira)
        #expect(RailwayDirection.allowedDirections(for: base, intervalIndex: jin) == [1])
        let jinCode = try #require(pair.stations.first).id
        let shiraCode = try #require(pair.stations.last).id
        let down = RailwayRouteChoices.choices(package: package, originCode: shiraCode, destinationCode: jinCode)
        let up = RailwayRouteChoices.choices(package: package, originCode: jinCode, destinationCode: shiraCode)
        #expect(down.contains { $0.lineIDs.contains(pair.id) })
        #expect(!up.contains { $0.lineIDs.contains(pair.id) })
        #expect(up.contains { $0.lineIDs.contains(base.id) })
        #expect(!down.contains { $0.lineIDs.contains(base.id) })
    }

    @Test("Kagoshima 植木–田原坂 is unassigned: both rows allow either direction in the span")
    func kagoshimaUnassigned() throws {
        let package = try PortFixtures.package(country: "jp")
        let base = try #require(package.lines.first { $0.id == "jp-九州旅客鉄道-鹿児島線" })
        let pair = try #require(package.lines.first { $0.id == "jp-九州旅客鉄道-鹿児島線-p1" })
        #expect(pair.alignmentDirection == "unassigned")
        #expect(base.alignmentPairs.first { $0.with == pair.id }?.direction == "unassigned")
        #expect(RailwayDirection.allowedDirections(for: pair, intervalIndex: 0) == [-1, 1])
        let start = try #require(base.stations.firstIndex { $0.id == pair.stations.first?.id })
        let end = try #require(base.stations.firstIndex { $0.id == pair.stations.last?.id })
        for index in min(start, end)..<max(start, end) {
            #expect(RailwayDirection.allowedDirections(for: base, intervalIndex: index) == [-1, 1])
        }
    }

    @Test("All eight sourced pairs follow official direction independently of stored station order",
          arguments: cases)
    func packageChoices(item: Case) throws {
        let package = try PortFixtures.package(country: "jp")
        let pairID = item.base + "-" + item.pair
        let pair = try #require(package.lines.first { $0.id == pairID })
        let first = try #require(pair.stations.first)
        let last = try #require(pair.stations.last)
        for forward in [true, false] {
            let choices = RailwayRouteChoices.choices(
                package: package, originCode: forward ? first.id : last.id,
                destinationCode: forward ? last.id : first.id)
            #expect(choices.contains { $0.lineIDs.contains(pairID) } == (forward == item.forward),
                    "\(pairID): stored forward=\(forward), permitted forward=\(item.forward)")
        }
    }

    @Test("Unknown physical directions remain bidirectional unless traversal is explicitly sourced")
    func unassignedDirections() throws {
        let package = try PortFixtures.package(country: "jp")
        let pairs = package.lines.filter { $0.alignmentOf != nil && $0.alignmentDirection == "unassigned" }
        #expect(pairs.count == 8)
        let northboundOsakiID = "jp-東日本旅客鉄道-大崎支線-p1"
        for pair in pairs {
            // Osaki's reviewed northbound track has a sourced reverse traversal,
            // independently of the unassigned physical up/down classification.
            // The other seven pairs have no traversal restriction.
            #expect(pair.permittedTraversal == (pair.id == northboundOsakiID ? "reverse" : nil))
            let first = try #require(pair.stations.first)
            let last = try #require(pair.stations.last)
            for (from, to, forward) in [(first, last, true), (last, first, false)] {
                let expected = pair.id != northboundOsakiID || !forward
                #expect(RailwayRouteChoices.choices(
                    package: package, originCode: from.id, destinationCode: to.id)
                    .contains { $0.lineIDs == [pair.id] } == expected,
                    "\(pair.id): stored forward=\(forward), expected available=\(expected)")
            }
        }
    }

    @Test("Port Liner loop branch follows the operator's single permitted traversal")
    func portLiner() throws {
        let package = try PortFixtures.package(country: "jp")
        let branchID = "jp-神戸新交通-ポートアイランド線-2"
        let forward = RailwayRouteChoices.choices(
            package: package, originCode: "007340", destinationCode: "007276")
        #expect(forward.contains { $0.lineIDs == [branchID] })
        let reverse = RailwayRouteChoices.choices(
            package: package, originCode: "007276", destinationCode: "007340")
        #expect(!reverse.contains { $0.lineIDs.contains(branchID) })
        #expect(reverse.contains { $0.stations.map(\.name) == ["中公園", "みなとじま", "市民広場"] })
    }
}

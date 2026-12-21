import Foundation
import Testing
@testable import RailCore

struct PhysicalRegistryTests {
    private let originalJunctionIDs: Set<String> = [
        "oshiage-tobu-hanzomon", "oshiage-keisei-asakusa",
        "shibuya-denentoshi-hanzomon", "shibuya-toyoko-fukutoshin",
        "chayamachi-uno-honshi-bisan", "kojima-honshi-bisan-operator-boundary",
        "shiojiri-chuo-shinonoi", "iwanuma-joban-tohoku",
        "utazu-honshi-bisan-yosan-eastern-bypass",
        "utazu-honshi-bisan-yosan-station-arm",
    ]

    @Test("Source level and track identifiers survive decoding into physical identity")
    func sourceTrackIdentityDecodes() throws {
        let json = #"{"type":"Feature","properties":{"line_name":"Rail","operator":"Operator","railway_class_code":"11","level":-1,"track_id":"tunnel"},"geometry":{"type":"LineString","coordinates":[[139,35],[139.02,35]]}}"#
        let section = try JSONDecoder().decode(RouteGraph.SectionFeature.self, from: Data(json.utf8))
        #expect(section.properties.trackIdentity == .init(operatorName: "Operator", lineName: "Rail", railwayClassCode: "11", level: "-1", trackID: "tunnel"))
    }

    @Test("The registry decodes osmConnector path, source and attach")
    func decodesConnector() throws {
        let json = """
        {"format":"jtm-physical-rail-junctions-v1","junctions":[{
          "id":"c","region":"jp","kind":"osmConnector",
          "from":{"identity":{"operatorName":"A","lineName":"West","railwayClassCode":"11"},"coordinate":[139,35]},
          "to":{"identity":{"operatorName":"B","lineName":"East","railwayClassCode":"11"},"coordinate":[139.01,35]},
          "path":[[139.001,35],[139.009,35]],
          "source":{"provider":"OpenStreetMap","license":"ODbL-1.0","ways":[42],"retrieved":"2026-10-04","cache":"Japan-Train-Map/outputs/osm-basemap-cache"},
          "attachMeters":{"from":20,"to":18},
          "evidence":["way 42"]
        }]}
        """
        let registry = try PhysicalRailJunctionRegistry(data: Data(json.utf8))
        let junction = try #require(registry.junctions(for: "jp").first)
        #expect(junction.kind == .osmConnector)
        #expect(junction.path == [Coordinate(lon: 139.001, lat: 35), Coordinate(lon: 139.009, lat: 35)])
        #expect(junction.evidence == ["way 42"])
        #expect(junction.source?.provider == "OpenStreetMap")
        #expect(junction.source?.license == "ODbL-1.0")
        #expect(junction.source?.ways == [42])
        #expect(junction.source?.cache == "Japan-Train-Map/outputs/osm-basemap-cache")
        #expect(junction.attachMeters == .init(from: 20, to: 18))
    }

    @Test("The registry decodes a terminus and rejects any other end")
    func decodesTerminus() throws {
        let registry = try PhysicalRailJunctionRegistry(data: Data(terminusJSON(end: "to").utf8))
        let junction = try #require(registry.junctions(for: "jp").first)
        #expect(junction.terminus == .init(
            end: .to, station: "東京", stationCode: "003766",
            coordinate: Coordinate(lon: 139.009, lat: 35)))
        #expect(throws: PhysicalRailJunctionRegistry.RegistryError.unsupportedTerminus) {
            try PhysicalRailJunctionRegistry(data: Data(terminusJSON(end: "from").utf8))
        }
    }

    private func terminusJSON(end: String) -> String {
        """
        {"format":"jtm-physical-rail-junctions-v1","junctions":[{
          "id":"t","region":"jp","kind":"osmTrack",
          "from":{"identity":{"operatorName":"A","lineName":"Tokaido","railwayClassCode":"11"},"coordinate":[139,35]},
          "to":{"identity":{"operatorName":"A","lineName":"Tokaido","railwayClassCode":"11"},"coordinate":[139.01,35]},
          "path":[[139.001,35],[139.009,35]],
          "attachMeters":{"from":0,"to":0},
          "terminus":{"end":"\(end)","station":"東京","stationCode":"003766","coordinate":[139.009,35]},
          "evidence":["way 1"]
        }]}
        """
    }

    @Test("An unsupported region row is rejected")
    func unsupportedRegionRejected() throws {
        let endpoint = #"{"identity":{"operatorName":"O","lineName":"L","railwayClassCode":"1"},"coordinate":[139,35]}"#
        let json = """
        {"format":"jtm-physical-rail-junctions-v1","junctions":[{"id":"x","region":"cn","from":\(endpoint),"to":\(endpoint),"evidence":[]}]}
        """
        #expect(throws: PhysicalRailJunctionRegistry.RegistryError.unsupportedRegion) {
            _ = try PhysicalRailJunctionRegistry(data: Data(json.utf8))
        }
    }

    @Test("Map evidence alone cannot certify a same-train connection")
    func sameTrainEvidence() {
        let mapOnly = ["https://www.openstreetmap.org/way/1", " Way 42 ", " "]
        #expect(!RouteGraph.PhysicalJunction.hasSameTrainEvidence(mapOnly))
        #expect(RouteGraph.PhysicalJunction.hasSameTrainEvidence(mapOnly + ["https://example.invalid/train"]))
    }

    @Test("The supported records in the source registry preserve reviewed junctions")
    func realRegistry() throws {
        let url = try PortFixtures.repositoryRoot().appending(path: "app/data/physical-rail-junctions.json")
        let registry = try PortFixtures.supportedJunctions(at: url)
        let all = registry.junctions(for: "jp")
        #expect(all.count == 274)
        #expect(all.filter { $0.kind == .zeroLength }.count == 247)
        #expect(all.filter { $0.kind == .shortLink }.count == 6)
        #expect(all.filter { $0.kind == .osmConnector }.count == 10)
        #expect(all.contains { $0.id == "matsuda-east-15" })
        #expect(all.contains { $0.id == "seibu-chichibu-connector" })
        let yokohama = try #require(all.first { $0.id == "yokohama-toyoko-minatomirai" })
        #expect(yokohama.kind == .zeroLength)
        #expect(yokohama.station == "横浜")
        #expect(yokohama.validFrom == "2004-02-01")
        let senseki = try #require(all.first { $0.id == "senseki-tohoku-connector" })
        #expect(senseki.validFrom == "2015-05-30")
        #expect(all.filter { $0.kind == .osmTrack }.count == 11)
        let added = all.filter { !originalJunctionIDs.contains($0.id) }
        #expect(added.count == 264)
        let tunnel = "kintetsu-keihanna-class21-class12-mid-tunnel"
        #expect(added.filter { $0.station == nil }.map(\.id) == [tunnel])
        #expect(Set(added.map(\.station)).count == 222)
    }
}

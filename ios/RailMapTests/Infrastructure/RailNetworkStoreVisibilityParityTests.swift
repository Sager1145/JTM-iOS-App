import Foundation
import Testing
import TransitCore
@testable import RailMap

/// RLPK defines one canonical line table shared across all detail levels.
struct RailNetworkStoreVisibilityParityTests {
    @Test func japaneseTilesUseCanonicalLineThresholdsAndStationWindows() throws {
        let url = try #require(Bundle.main.url(forResource: "japan", withExtension: "railpack"))
        let pack = try TilePack(url: url)
        #expect(!pack.lines.isEmpty)
        #expect(pack.lines.allSatisfy { $0.minZoom.isFinite })
        var stations = 0
        for level in pack.levels {
            let entries = pack.entries(zoom: level.zoom)
            #expect(entries.count == level.tileCount)
            for entry in entries {
                let graph = try #require(try pack.decode(entry.key)?.graph)
                guard graph.lines.count == pack.lines.count else {
                    Issue.record("Incomplete line table at \(entry.key)")
                    return
                }
                for link in graph.links {
                    for index in link.relations {
                        guard pack.lines.indices.contains(index),
                              graph.lines[index].id == pack.lines[index].id,
                              graph.lines[index].minZoom == pack.lines[index].minZoom else {
                            Issue.record("Wrong threshold or missing line \(index) at \(entry.key)")
                            return
                        }
                    }
                }
                for station in graph.stations {
                    let window = LabelWindow(minZoomRank: station.minZoomRank, maxZoomRank: station.maxZoomRank)
                    guard station.lines.allSatisfy(pack.lines.indices.contains),
                          window.zone(zL: window.minZ - 0.5) == .outside,
                          window.zone(zL: window.minZ - 0.1) == .band else {
                        Issue.record("Invalid line or station visibility window for \(station.id)")
                        return
                    }
                    stations += 1
                }
            }
        }
        #expect(stations > 0)
    }
}

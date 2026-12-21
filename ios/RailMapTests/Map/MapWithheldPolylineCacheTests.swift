import Foundation
import Testing
import TransitCore
@testable import RailMap

/// The Metal path caches decoded geometry by pack and tile, including zoom.
struct MapWithheldPolylineCacheTests {
    @Test func reuseAcrossFramesAndInvalidateDroppedGeometry() throws {
        let url = try #require(Bundle.main.url(forResource: "japan", withExtension: "railpack"))
        let pack = try TilePack(url: url)
        let store = PackTileStore(pack: pack)
        let zoom = try #require(pack.offered.last)
        let keys = pack.entries(zoom: zoom).filter { $0.pieces > 0 }.map(\.key)
        let a = try #require(keys.first)
        let b = try #require(keys.dropFirst().first)
        let first = try #require(try store.tile(a))
        let repeated = try #require(try store.tile(a))
        #expect(first === repeated)
        #expect(store.decoded.stats.hits == 1)
        let next = try #require(try store.tile(b))
        #expect(first !== next)
        let returning = try #require(try store.tile(a))
        #expect(first === returning)
        store.decoded.remove(a)
        let rebuilt = try #require(try store.tile(a))
        #expect(first !== rebuilt)
        #expect(rebuilt.graph.links.map(\.id) == first.graph.links.map(\.id))
        let other = try #require(try PackTileStore(pack: pack).tile(a))
        #expect(other !== rebuilt)
    }
}

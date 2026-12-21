import Foundation
import Testing
import TransitCore
@testable import RailMap

/// Metal residency belongs to the tile cache. Each frame pins its visible
/// tiles and lower-detail stand-ins, even if their union exceeds the budget.
struct RailNetworkStoreResidencyTests {
    @Test func viewportAndDependenciesSurviveUntilTheirLastPinIsReleased() throws {
        let url = try #require(Bundle.main.url(forResource: "japan", withExtension: "railpack"))
        let pack = try TilePack(url: url)
        let store = PackTileStore(pack: pack, budget: 1)
        let coarse = try #require(pack.offered.first)
        let fine = try #require(pack.offered.last)
        #expect(fine > coarse)
        let overview = try #require(pack.entries(zoom: coarse).first?.key)
        let detail = try #require(pack.entries(zoom: fine).first?.key)
        let other = try #require(pack.entries(zoom: fine).dropFirst().first?.key)
        let cache = store.decoded
        cache.pin([overview, detail])
        let first = try #require(try store.tile(overview))
        let second = try #require(try store.tile(detail))
        #expect(cache.stats.bytes > cache.budget)
        #expect(cache.peek(overview) === first)
        #expect(cache.peek(detail) === second)
        cache.pin([overview, other, overview])
        #expect(cache.peek(overview) === first)
        #expect(cache.peek(detail) == nil)
        #expect(cache.stats.pinned == 1)
        let third = try #require(try store.tile(other))
        cache.pin([other])
        #expect(cache.peek(overview) == nil)
        #expect(cache.peek(other) === third)
        cache.pin([])
        #expect(cache.stats.bytes == 0)
        #expect(cache.stats.count == 0)
        #expect(cache.stats.evictions == 3)
    }

    @Test func malformedOrMissingPacksNeverPopulateTheCache() {
        #expect(throws: (any Error).self) { try TilePack(data: Data()) }
        #expect(throws: (any Error).self) { try TilePack(data: Data(repeating: 0, count: 4096)) }
        #expect(RailPackStore.shared.entry(for: "nonexistent") == nil)
    }

    @Test func topologyIsBoundToItsRegion() throws {
        for (region, stem) in [("jp", "japan"), ("tw", "taiwan"), ("hk", "hk"), ("mo", "mo")] {
            let entry = try #require(RailPackStore.shared.entry(for: region))
            #expect(entry === RailPackStore.shared.entry(for: stem))
            let url = try #require(Bundle.main.url(forResource: stem, withExtension: "railpack"))
            let pack = try TilePack(url: url)
            #expect(pack.datumRegion == region)
            #expect(entry.pack.datumRegion == pack.datumRegion)
            #expect(!pack.lines.isEmpty)
        }
    }
}

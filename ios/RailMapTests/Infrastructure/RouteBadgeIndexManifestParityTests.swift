import Foundation
import RailCore
import Testing
@testable import RailMap

/// Launch reads only badge headers. Compare them with the full package and
/// verify the actual asynchronous publisher merges every enabled region.
@MainActor
struct RouteBadgeIndexManifestParityTests {
    @Test func launchBadgeIndexEqualsPackageScanForEveryRegion() async throws {
        let store = RailNetworkStore()
        store.loadAll()
        var expected = RouteBadgeIndex()
        let clock = ContinuousClock()
        for region in Region.enabledOrdered {
            let url = try #require(Bundle.main.url(
                forResource: region.packageResource, withExtension: "json"))
            let start = clock.now
            let headers = try CompactPackage.Headers.load(contentsOf: url)
            let split = clock.now
            let full = try CompactPackage.load(contentsOf: url).headers
            print("Badge \(region.code) headers \(split - start), full \(clock.now - split)")
            let sources = headers.lines.map(RouteBadgeIndex.Source.init(header:))
            #expect(!sources.isEmpty)
            #expect(sources == full.lines.map(RouteBadgeIndex.Source.init(header:)))
            let index = RouteBadgeIndex(region: region, headers: full)
            #expect(index == RouteBadgeIndex(region: region, headers: headers))
            expected.merge(index)
        }
        #expect(expected != RouteBadgeIndex())
        for _ in 0..<200 where store.badges != expected {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(store.badges == expected)
    }
}

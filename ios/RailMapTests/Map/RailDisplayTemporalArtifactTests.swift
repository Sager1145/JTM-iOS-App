import CryptoKit
import Foundation
import RailCore
import Testing
import TransitCore
@testable import RailMap

/// Historical geometry is embedded in TRPK. The cache must bind the
/// regional bytes and physical junction registry to the compiled result.
struct RailDisplayTemporalArtifactTests {
    @Test func packFingerprintBindsTheRegionalHistoryAndPhysicalRegistry() throws {
        var fingerprints = Set<String>()
        for region in Region.enabledOrdered {
            let entry = try #require(RailPackStore.shared.entry(for: region.code))
            let url = try #require(Bundle.main.url(forResource: entry.stem, withExtension: "trippack"))
            var hash = SHA256()
            hash.update(data: try Data(contentsOf: url, options: .mappedIfSafe))
            if region.code == "jp" || region.code == "tw" {
                let registry = try #require(Bundle.main.url(forResource: "physical-rail-junctions", withExtension: "json"))
                hash.update(data: try Data(contentsOf: registry))
            }
            #expect(entry.version == hash.finalize().description)
            #expect(entry.pack.packVersion >= 2)
            #expect(entry.pack.datumRegion == region.code)
            let key = entry.packFingerprint(trainFingerprint: "same-trip")
            #expect(key.hasSuffix("|\(entry.stem)|\(entry.version)|same-trip"))
            #expect(fingerprints.insert(key).inserted)
            let history = RailPackStore.shared.hasHistoricalEras(country: region.code)
            #expect(history == (entry.pack.nEraSecs > 0))
            if region.code == "jp" {
                #expect(history)
                #expect(entry.pack.nEraVerts >= entry.pack.nEraSecs * 2)
            }
            #expect(entry.pack.eraSlot(forHistoryIDs: ["unknown-history-id"]) == nil)
        }
    }

    @Test func rejectsInvalidVersionAndTruncatedHistoryBank() throws {
        let url = try #require(Bundle.main.url(forResource: "japan", withExtension: "trippack"))
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        var prefix = Data(data.prefix(256))
        do {
            _ = try TripPack(data: prefix)
            Issue.record("Truncated history pack accepted")
        } catch TripPackError.corrupt { }
        prefix.replaceSubrange(4..<8, with: [255, 255, 255, 255])
        do {
            _ = try TripPack(data: prefix)
            Issue.record("Unsupported history format accepted")
        } catch TripPackError.badHeader(let message) {
            #expect(message.contains("version"))
        }
    }
}

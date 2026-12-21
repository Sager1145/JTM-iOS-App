import RailCore
import Testing
import TransitCore
@testable import RailMap

/// TRPK stores an ordered interval chain per code, scoped to its regional
/// pack. Lookups must preserve every intermediate section and its direction.
struct RegressionGuardDisplayClosureBehaviourTests {
    @Test func intervalChainPreservesOrderedDependenciesAcrossAllPacks() throws {
        var multisection = 0
        for region in Region.enabledOrdered {
            let entry = try #require(RailPackStore.shared.entry(for: region.code))
            let pack = entry.pack
            let codes = pack.allIntervalChainCodes()
            #expect(!codes.isEmpty)
            #expect(pack.sectionChain(intervalCode: "unknown-interval").isEmpty)
            for code in codes {
                let original = pack.intervalChain(forCode: code)
                let actual = pack.sectionChain(intervalCode: code)
                if original.count > 1 { multisection += 1 }
                guard !original.isEmpty, original.count == actual.count else {
                    Issue.record("Missing section chain in \(region.code) for \(code)")
                    continue
                }
                for (raw, resolved) in zip(original, actual) {
                    if raw.slot != resolved.slot || raw.line != resolved.line ||
                        raw.startCm != resolved.startCm || raw.endCm != resolved.endCm ||
                        !pack.hasSection(Int(raw.slot)) {
                        Issue.record("Misordered or missing section \(raw.slot) in \(region.code) for \(code)")
                        break
                    }
                }
            }
        }
        #expect(multisection > 0)
    }
}

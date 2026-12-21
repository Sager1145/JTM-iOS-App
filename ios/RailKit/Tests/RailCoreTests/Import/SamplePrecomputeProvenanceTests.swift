import CryptoKit
import Foundation
import Testing

@_spi(Testing) @testable import RailCore

struct SamplePrecomputeProvenanceTests {
    @Test func leanSectionEndpointRestorationPreservesExplicitAndUnknownNames() {
        let train = Train(
            id: "lean", number: "", origin: "A", destination: "C",
            routeSections: [
                RouteSection(
                    from: "Explicit A", fromN02StationCode: "000001",
                    toN02StationCode: "000002"),
                RouteSection(
                    fromN02StationCode: "000002", toN02StationCode: "999999"),
            ],
            stops: [
                Stop(name: "A", n02StationCode: "000001"),
                Stop(name: "B", n02StationCode: "000002"),
                Stop(name: "C", n02StationCode: "000003"),
            ])

        let sections = TrainValidation.restoringRouteSectionEndpointNames(train).routeSections
        #expect(sections?[0].from == "Explicit A")
        #expect(sections?[0].to == "B")
        #expect(sections?[1].from == "B")
        #expect(sections?[1].to == nil)
    }
}

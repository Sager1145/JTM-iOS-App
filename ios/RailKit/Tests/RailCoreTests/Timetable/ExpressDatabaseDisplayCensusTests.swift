import Foundation
import Testing
@testable import RailCore

struct ExpressDatabaseDisplayCensusTests {
    static func reviewedJunctionBoundaryLabel(
        previous: String, first: String, date: String,
        junctions: [(validFrom: String?, validTo: String?)]
    ) -> String? {
        func covers(_ item: (validFrom: String?, validTo: String?)) -> Bool {
            let from = item.validFrom.flatMap { $0.isEmpty ? nil : $0 }
            let to = item.validTo.flatMap { $0.isEmpty ? nil : $0 }
            if let from, from > date { return false }
            if let to, date >= to { return false }
            return true
        }
        if junctions.contains(where: covers), previous != first {
            return "boundary-reviewed-junction-outside-proof"
        }
        if junctions.contains(where: { item in
            guard let from = item.validFrom, !from.isEmpty else { return false }
            return from > date
        }) {
            return "boundary-before-junction-validFrom"
        }
        if junctions.contains(where: { item in
            guard let to = item.validTo, !to.isEmpty else { return false }
            return date >= to
        }) {
            return "after-junction-validTo"
        }
        return nil
    }

    @Test("Reviewed junction labels honour validFrom and validTo")
    func reviewedJunctionValidityLabels() {
        let open = (validFrom: "2017-04-21", validTo: nil as String?)
        let expired = (validFrom: "2017-04-21", validTo: "2024-03-16" as String?)
        let future = (validFrom: "2027-01-01", validTo: nil as String?)
        #expect(Self.reviewedJunctionBoundaryLabel(
            previous: "a", first: "b", date: "2026-10-03", junctions: [open])
            == "boundary-reviewed-junction-outside-proof")
        #expect(Self.reviewedJunctionBoundaryLabel(
            previous: "a", first: "b", date: "2020-01-01", junctions: [expired])
            == "boundary-reviewed-junction-outside-proof")
        #expect(Self.reviewedJunctionBoundaryLabel(
            previous: "a", first: "b", date: "2026-10-03", junctions: [expired])
            == "after-junction-validTo")
        #expect(Self.reviewedJunctionBoundaryLabel(
            previous: "a", first: "b", date: "2026-10-03", junctions: [future])
            == "boundary-before-junction-validFrom")
        #expect(Self.reviewedJunctionBoundaryLabel(
            previous: "a", first: "a", date: "2026-10-03", junctions: [open]) == nil)
    }
}

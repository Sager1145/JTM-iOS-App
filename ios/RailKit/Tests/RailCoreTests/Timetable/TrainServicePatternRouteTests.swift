import Foundation
import Testing

@testable import RailCore

struct TrainServicePatternRouteTests {
    @Test func serviceEndPreservesRecordedSectionEndpoints() throws {
        let pattern = try #require(
            TrainServicePatterns.patterns.first { $0.id == "hachioji-tokyo-hachioji" })
        let end = try #require(pattern.validUntil)
        #expect(end == "2025-03-15")
        #expect(pattern.isValid(on: "2025-03-14"))
        #expect(pattern.applicability(on: end) == .notApplicable)
        #expect(!pattern.isValid(on: end))

        let applied = TrainServicePatterns.apply(
            pattern,
            to: Train(
                id: pattern.id, date: end, number: "",
                origin: "", destination: "", stops: []))
        let canonical = TrainValidation.normalizeExportTrain(applied, country: "jp")
        let sections = StoreOperations.rideRouteSections(for: canonical)
        #expect(sections.count == pattern.stopRefs.count - 1)
        #expect(sections.contains { $0.from == "新宿" && $0.to == "立川" })
    }

    @Test("Service display and durable stop identities survive the reviewed physical Yoyogi-Uehara boundary")
    func serviceDisplaySurvivesReviewedPhysicalBoundary() throws {
        let pattern = try #require(TrainServicePatterns.patterns.first {
            $0.id == "metro-hakone-kitasenju-hakoneyumoto"
        })
        let day = "2026-10-03"
        #expect(pattern.isValid(on: day))
        #expect(TrainServicePatterns.search(pattern.name).contains { $0.id == pattern.id })
        let applied = TrainServicePatterns.apply(pattern, to: Train(
            id: pattern.id, date: day, number: "", origin: "", destination: "", stops: []))
        #expect(TrainServiceBranding.service(for: applied)?.id == pattern.serviceId)
        #expect(Self.saveReopenFailure(of: applied, direction: "forward") == nil)
        let canonical = TrainValidation.normalizeExportTrain(applied, country: "jp")
        #expect(canonical.stops.map(\.n02StationCode) == pattern.stopRefs.map { Optional($0.sourceCode) })
        let sections = StoreOperations.rideRouteSections(for: canonical)
        #expect(sections.contains { $0.from == "表参道" && $0.to == "成城学園前" })
    }

    private static func saveReopenFailure(of applied: Train, direction: String) -> String? {
        guard !applied.stops.isEmpty else { return "\(direction): no stops" }
        var recorded = applied
        recorded.stops[0].departure = "07:15"
        if recorded.stops.count > 1 {
            recorded.stops[1].rideSegment = false
        }
        let expected = identity(recorded)
        do {
            let saved = try JSONEncoder().encode(TrainStore(trains: [recorded]))
            let reopened = try JSONDecoder().decode(TrainStore.self, from: saved).trains.first
            guard let reopened, identity(reopened) == expected, reopened.date == recorded.date else {
                return "\(direction): Codable round-trip changed the record"
            }
            let workspace = StoreOperations.Workspace(
                store: TrainStore(trains: [reopened]), country: "jp")
            let exported = StoreOperations.exportTrainStore(workspace)
            let durableDate = Dates.normalizeTrainDate(recorded)
            let disk = try JSONDecoder().decode(TrainStore.self, from: Data(exported.utf8)).trains.first
            guard let disk, identity(disk) == expected, disk.date == durableDate else {
                return "\(direction): canonical export changed the record"
            }
            let parsed = try TrainValidation.JSON.parse(exported)
            try TrainValidation.validateTrainStore(parsed)
            guard case .array(let rows)? = parsed["trains"], let row = rows.first else {
                return "\(direction): export had no train"
            }
            var session = ImportEngine.Session(country: "jp")
            _ = try session.appendImportedTrain(row)
            guard let imported = session.trains.first,
                  identity(imported) == expected else {
                return "\(direction): import changed stop identity"
            }
            guard imported.date == durableDate else {
                return "\(direction): import date \(imported.date ?? "nil") != \(durableDate)"
            }
            var cleared = imported
            cleared.routeSections = nil
            let rebuilt = StoreOperations.rideRouteSections(for: cleared)
            let original = StoreOperations.rideRouteSections(for: recorded)
            guard rebuilt.count == original.count else {
                return "\(direction): cold rebuild section count"
            }
            for (rebuiltSection, originalSection) in zip(rebuilt, original) {
                guard rebuiltSection.from == originalSection.from,
                      rebuiltSection.to == originalSection.to,
                      rebuiltSection.fromN02StationCode == originalSection.fromN02StationCode,
                      rebuiltSection.toN02StationCode == originalSection.toN02StationCode
                else { return "\(direction): cold rebuild dropped a station code" }
            }
            return nil
        } catch {
            return "\(direction): \(error)"
        }
    }

    private struct StopIdentity: Equatable {
        let name: String
        let code: String?
        let arrival: String?
        let departure: String?
        let stopType: String
        let ridden: Bool
    }

    private static func identity(_ train: Train) -> [StopIdentity] {
        train.stops.map {
            StopIdentity(
                name: $0.name, code: $0.n02StationCode, arrival: $0.arrival,
                departure: $0.departure, stopType: $0.stopType, ridden: $0.rideSegment)
        }
    }
}

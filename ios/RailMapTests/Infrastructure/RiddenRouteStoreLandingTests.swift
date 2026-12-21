import Foundation
@_spi(Testing) import RailCore
import Testing

@testable import RailMap

/// A single-journey resolve that lands while a load is running must survive
/// the load's later publishes: ride, status entry and completed input.
@MainActor
struct RiddenRouteStoreLandingTests {
    /// A Tokyo journey whose solve ends as a deterministic outcome with no drawn
    /// segments (an `.unavailable` ride); it is never written to the route cache.
    private func train(_ id: String) -> Train {
        Train(
            id: id, number: id, company: "JR東日本",
            origin: "東京", destination: "品川",
            routeSections: [
                RouteSection(
                    from: "東京", to: "品川",
                    fromN02StationCode: "003700", toN02StationCode: "116021"),
            ],
            stops: [
                Stop(
                    name: "東京", n02StationCode: "003700", departure: "06:00",
                    stopType: "origin", rideSegment: true),
                Stop(name: "品川", arrival: "07:00", stopType: "destination", rideSegment: true),
            ],
            region: "jp")
    }

    @Test func landedResolveSurvivesLaterLoadPublish() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = UserTripTileStore(url: url)
        let first = RiddenRouteStore.PackInput(train: train("first"), country: "jp")
        let second = RiddenRouteStore.PackInput(train: train("second"), country: "jp")
        let batch = [first, second].map {
            UserTripTileStore.BatchEntry(
                kind: .diagnostic, trainID: $0.trainID, fingerprint: $0.fingerprint,
                country: $0.country, trip: nil, reason: "unavailable")
        }
        // A single resolve completes after the batch took its snapshot.
        let initial = try store.load()
        #expect(initial.isEmpty)
        let landed = try store.append(
            kind: .diagnostic, trainID: first.trainID, fingerprint: first.fingerprint,
            country: first.country, reason: "unavailable")
        let writes = try store.appendBatch(batch, skipUnchanged: true)
        #expect(writes.map(\.trainID) == [second.trainID])
        #expect(store.record(for: first.trainID) == landed)
        let persisted = try UserTripTileStore(url: url).load()
        #expect(persisted.count == 2)
        #expect(persisted[first.trainID] == landed)
        #expect(persisted[second.trainID]?.fingerprint == second.fingerprint)
    }
}

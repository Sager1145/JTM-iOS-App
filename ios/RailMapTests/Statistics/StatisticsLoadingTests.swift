import RailCore
import Foundation
import Testing
@testable import RailMap

@MainActor
struct StatisticsLoadingTests {
    private let ride = Train(id: "test-stats", date: "2026-01-03", number: "1",
                             origin: "First", destination: "Last",
                             stops: [Stop(name: "First", rideSegment: true), Stop(name: "Last", rideSegment: true)], region: "jp")

    private func waitForResult(_ store: MileageStatisticsStore) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while ContinuousClock.now < deadline {
            if case .loaded = store.state { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("No statistics result after waiting for the active request")
    }

    @Test func cancelledLoadCanReopenSameRecords() async throws {
        let store = MileageStatisticsStore()
        await store.load(region: .jp, area: nil, trains: [ride], reload: 0)
        store.cancelAll()
        await store.load(region: .jp, area: nil, trains: [ride], reload: 0)
        try await waitForResult(store)
        #expect(store.view != nil)
        #expect(store.progress == nil)
    }

    @Test func cancelledWorkCannotPutProgressBack() async throws {
        let store = MileageStatisticsStore()
        await store.load(region: .jp, area: nil, trains: [ride], reload: 0)
        store.cancelAll()
        await Task.yield()
        #expect(store.progress == nil)
        if case .loading = store.state { Issue.record("Cancelled load still in progress") }
    }

    @Test func retryReplacesCurrentRequestAndEmptySelectionFinishes() async throws {
        let store = MileageStatisticsStore()
        await store.load(region: .jp, area: nil, trains: [ride], reload: 0)
        let original = store.requestRevision
        store.retryLoad()
        #expect(store.requestRevision != original)
        await store.load(region: .jp, area: nil, trains: [], reload: 0)
        try await waitForResult(store)
        #expect(store.progress == nil)
        #expect(store.view == nil)
    }

    @Test func restoringSameYearBeforeNextRender() async throws {
        let store = MileageStatisticsStore()
        await store.load(region: .jp, area: nil, trains: [ride], reload: 0)
        try await waitForResult(store)
        let original = store.requestRevision
        store.selectYear(2026)
        store.selectYear(nil)
        // The shell only schedules another load if its task identity changed.
        if store.requestRevision != original {
            await store.load(region: .jp, area: nil, trains: [ride], reload: 0)
        }
        try await waitForResult(store)
        #expect(store.view != nil)
        #expect(store.progress == nil)
    }
}

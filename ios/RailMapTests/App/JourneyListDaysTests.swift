import RailCore
import RailPresentation
import Testing
@testable import RailMap

@MainActor struct JourneyListDaysTests {
    @Test func upcomingDividersFollowHistoryDatesAndKeepEveryRide() {
        func ride(_ id: String, _ date: String?) -> Train {
            Train(id: id, date: date, number: id, origin: "A", destination: "B", stops: [])
        }
        let first = ride("1", "2026-12-31")
        let second = ride("2", "2026-12-31")
        let later = ride("3", "2027-01-01")
        let undated = ride("4", nil)
        let scope = WorkspaceDerived.Upcoming([undated, first, second, later])
        #expect(scope.days.map(\.date) == ["2026-12-31", "2027-01-01", Dates.undated])
        #expect(scope.days.map { $0.trains.count } == [2, 1, 1])
        #expect(scope.days.first?.trains == [first, second])
        #expect(Set(scope.days.flatMap(\.trains).map(\.id)) == scope.ids)
        #expect(WorkspaceDerived.Upcoming([]).days.isEmpty)
    }
}

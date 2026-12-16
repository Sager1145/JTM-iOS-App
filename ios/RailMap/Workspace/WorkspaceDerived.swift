import Foundation
import RailCore
import RailPresentation

/// Whether two arrays are the same immutable generation.
///
/// `Array` is copy-on-write, so a store mutation moves to another buffer while
/// an unchanged value handed through SwiftUI keeps this address. That makes
/// the address a complete answer to "is this the same data" — and an O(1) one,
/// which comparing 201 journeys field by field is not.
///
/// Safe against a recycled allocation because every caller here *retains* the
/// array it compares against: the previous buffer cannot be freed while the
/// cache holds it, so it cannot be handed back out to a different array.
enum ArrayGeneration {
    static func same<Element>(_ left: [Element], _ right: [Element]) -> Bool {
        guard left.count == right.count else { return false }
        guard !left.isEmpty else { return true }
        return left.withUnsafeBufferPointer { leftBuffer in
            right.withUnsafeBufferPointer { rightBuffer in
                UnsafeRawPointer(leftBuffer.baseAddress!)
                    == UnsafeRawPointer(rightBuffer.baseAddress!)
            }
        }
    }
}

/// The workspace's derived answers, computed once per input rather than once
/// per read.
///
/// ## The problem this exists for
///
/// `RailWorkspaceView` is one struct, and everything it shows is a computed
/// property on it. That is legible, and it means a single body evaluation asks
/// the same expensive question several times: on the search destination
/// `filteredDays` runs more than once over — once for the header's count and
/// once for the list — and `filteredDays` with a query is a locale-aware substring search
/// over every field of every journey. Measured over the national sample in
/// release (`ios/tools/bench`, Apple silicon): **4.9 ms per pass**, so a
/// frame spent answering one question more than once.
///
/// A body evaluation is not a rare event. A sheet drag is one per frame; so
/// was every published store update. `todayByRegion` builds four `Calendar`s
/// per call and is called twice by `launchRegion` alone.
///
/// ## Why a class, and why writing to it inside `body` is safe
///
/// Because it is *not* SwiftUI state. It is a plain reference type with no
/// `@Observable` and no `@Published`, held in `@State` so it survives the
/// struct being recreated. Nothing observes it, so filling a cache during a
/// body evaluation invalidates nothing and cannot loop — the rule this would
/// break is about mutating state SwiftUI is *watching*.
///
/// Every entry is a pure function of its key. That is the whole correctness
/// argument, and it is why the keys are generations of the inputs rather than
/// summaries of them: an answer is reused exactly when it would have been
/// recomputed identically.
@MainActor
final class WorkspaceDerived {

    // MARK: - the journey list

    private struct DaysKey {
        let days: [ItineraryStore.Loaded.Day]
        let date: String
        /// The header's region scope, or `nil` for 全部 — the second filter
        /// the list now applies, and one the days themselves cannot carry.
        let region: Region?
        let query: String
        /// The search reads station names the store does not carry — see
        /// ``AppLocalization/localizedStationNames(of:)`` — so the answer
        /// depends on the reader's language and on which readings tables have
        /// landed, neither of which is in `days`.
        let naming: StationNamingGeneration
    }

    /// Two slots, because one body evaluation asks two different questions:
    /// the list's own filter and — on the search destination — the unfiltered
    /// count behind it. A single slot would thrash between them and cache
    /// nothing at all.
    private var daysCache: [(key: DaysKey, value: [ItineraryStore.Loaded.Day])] = []

    /// `RailWorkspaceView.filteredDays`, memoised.
    func days(
        of loaded: ItineraryStore.Loaded, selectedDate: String, region: Region?,
        query: String, naming: StationNamingGeneration,
        compute: () -> [ItineraryStore.Loaded.Day]
    ) -> [ItineraryStore.Loaded.Day] {
        for entry in daysCache
        where entry.key.date == selectedDate && entry.key.region == region
            && entry.key.query == query
            && entry.key.naming == naming
            && ArrayGeneration.same(entry.key.days, loaded.days) {
            return entry.value
        }
        let value = compute()
        let key = DaysKey(
            days: loaded.days, date: selectedDate, region: region, query: query,
            naming: naming)
        daysCache.insert((key, value), at: 0)
        if daysCache.count > 2 { daysCache.removeLast(daysCache.count - 2) }
        return value
    }

    // MARK: - what day it is, on four clocks

    // `todayByRegion` used to be memoised here. It moved to ``RegionToday``,
    // which is reachable from every view that asks rather than only from this
    // workspace — and two caches would be two todays.

    // MARK: - what is upcoming

    /// The same, plus the two scopes the Upcoming destination's own header
    /// now applies — see `RailWorkspaceView.upcomingScope`.
    private struct UpcomingKey {
        let trains: [Train]
        let today: [Region: String]
        let region: Region?
        let date: String
    }

    private var upcomingKey: UpcomingKey?
    /// The map, date dividers and list share the same filtered rides. Group
    /// only on a cache miss, never on the minute tick for overdue markers.
    struct Upcoming {
        let trains: [Train]
        let ids: Set<String>
        let days: [JourneyDay]

        init(_ trains: [Train]) {
            self.trains = trains
            ids = Set(trains.map(\.id))
            let buckets = Dictionary(grouping: trains, by: Dates.trainDate)
            days = Dates.availableDates(trains).map { JourneyDay(date: $0, trains: buckets[$0] ?? []) }
        }
    }
    private var upcomingValue = Upcoming([])

    func upcoming(
        trains: [Train], today: [Region: String], region: Region?, date: String,
        compute: () -> [Train]
    ) -> Upcoming {
        if let upcomingKey, upcomingKey.today == today,
           upcomingKey.region == region, upcomingKey.date == date,
           ArrayGeneration.same(upcomingKey.trains, trains) {
            return upcomingValue
        }
        upcomingValue = Upcoming(compute())
        upcomingKey = UpcomingKey(
            trains: trains, today: today, region: region, date: date)
        return upcomingValue
    }

    // MARK: - the map's trip cap (MapTripCap)

    private var idsKey: [Train]?
    private var idsValue: Set<String> = []

    /// The ids of these trains, once per array generation.
    func ids(of trains: [Train]) -> Set<String> {
        if let idsKey, ArrayGeneration.same(idsKey, trains) { return idsValue }
        idsValue = Set(trains.map(\.id))
        idsKey = trains
        return idsValue
    }

    private var previewKey: (trains: [Train], scope: JourneyGroupPreview)?
    private var previewValue: [Train] = []

    func previewTrains(_ trains: [Train], scope: JourneyGroupPreview) -> [Train] {
        if let previewKey, previewKey.scope == scope, ArrayGeneration.same(previewKey.trains, trains) {
            return previewValue
        }
        previewValue = trains.filter(scope.includes)
        previewKey = (trains, scope)
        return previewValue
    }

    private var scopedTrainsKey: (trains: [Train], ids: Set<String>)?
    private var scopedTrainsValue: [Train] = []

    /// Memoised `trains.filter { ids.contains($0.id) }` so repeated SwiftUI
    /// `body` evaluations (e.g. sheet drags) return the exact same array buffer
    /// and hit `ArrayGeneration.same` O(1) in `RailWorkspaceView.metalTripTrains`.
    func trains(_ trains: [Train], scopedTo ids: Set<String>) -> [Train] {
        if let scopedTrainsKey,
           scopedTrainsKey.ids == ids,
           ArrayGeneration.same(scopedTrainsKey.trains, trains) {
            return scopedTrainsValue
        }
        scopedTrainsValue = trains.filter { ids.contains($0.id) }
        scopedTrainsKey = (trains, ids)
        return scopedTrainsValue
    }

    // MARK: - Upcoming / History partition (UI reorganization pass 3)

    private struct ListDaysKey {
        let days: [ItineraryStore.Loaded.Day]
        let ahead: Set<String>
        let wantsAhead: Bool
    }
    // Search, filtered list and header can have different inputs in one update.
    // Keep their day buffers stable so search does not restart as the list draws.
    private var listDaysCache: [(key: ListDaysKey, days: [ItineraryStore.Loaded.Day])] = []

    /// One list's days (Upcoming or History), held so the SAME array comes
    /// back until the store or the today line changes — the journey search
    /// compares its request's days by identity, and a fresh array on every
    /// body evaluation would restart the search on each one.
    func listDays(
        _ days: [ItineraryStore.Loaded.Day], ahead: Set<String>, wantsAhead: Bool
    ) -> [ItineraryStore.Loaded.Day] {
        if ahead.isEmpty { return wantsAhead ? [] : days }
        if let hit = listDaysCache.first(where: {
            $0.key.wantsAhead == wantsAhead && ArrayGeneration.same($0.key.days, days) && $0.key.ahead == ahead
        }) { return hit.days }
        let value = days.compactMap { day -> ItineraryStore.Loaded.Day? in
            var day = day
            day.trains = day.trains.filter { ahead.contains($0.id) == wantsAhead }
            return day.trains.isEmpty ? nil : day
        }
        let key = ListDaysKey(days: days, ahead: ahead, wantsAhead: wantsAhead)
        listDaysCache.insert((key, value), at: 0)
        if listDaysCache.count > 4 { listDaysCache.removeLast() }
        return value
    }

    private struct AheadKey {
        let trains: [Train]
        let today: [Region: String]
    }
    private var aheadKey: AheadKey?
    private var aheadValue: Set<String> = []

    /// The ids of every journey dated today or later on its own region's
    /// clock, whatever the filter: the line between the Upcoming and History
    /// tabs. Its own slot, so the filtered ``upcoming`` answer above is not
    /// evicted by the unfiltered one on every body evaluation.
    func aheadIDs(
        trains: [Train], today: [Region: String], compute: () -> Set<String>
    ) -> Set<String> {
        if let aheadKey, aheadKey.today == today, ArrayGeneration.same(aheadKey.trains, trains) {
            return aheadValue
        }
        aheadValue = compute()
        aheadKey = AheadKey(trains: trains, today: today)
        return aheadValue
    }

    // MARK: - the statistics scope

    private struct ScopeKey {
        let memberIDs: Set<String>?
        let areaKey: String
        let dates: StatisticsDateSelection
        let groupID: String?
        let year: Int?
        let trains: [Train]
        let region: Region?
        let date: String
    }

    private var scopeKey: ScopeKey?
    private var scopeValue: [Train] = []
    /// The same answer as a set of ids, which is what the map filter wants and
    /// what it used to rebuild on every frame of a sheet drag.
    private var scopeIDs: Set<String> = []

    /// The scope also drops journeys the record does not say were ridden, and
    /// that is not in the key because it does not need to be: it is a field of
    /// the records themselves, so `trains` moving is the only way it can
    /// change. See ``RailCore/RideLedger``.
    func statisticsScope(
        trains: [Train], region: Region?, date: String, year: Int? = nil, groupID: String? = nil,
        dates: StatisticsDateSelection = StatisticsDateSelection(), areaKey: String = "",
        memberIDs: Set<String>? = nil
    ) -> (trains: [Train], ids: Set<String>) {
        if let scopeKey, scopeKey.memberIDs == memberIDs, scopeKey.areaKey == areaKey, scopeKey.region == region, scopeKey.date == date, scopeKey.year == year,
           scopeKey.groupID == groupID, scopeKey.dates == dates,
           ArrayGeneration.same(scopeKey.trains, trains) {
            return (scopeValue, scopeIDs)
        }
        RailSignpost.ui.mark("derived.statsScope", trains.count)
        scopeValue = StatisticsMembership.slice(
            trains: trains, regionCode: region?.code, rule: Region.scopeRule,
            selection: .init(year: year, groupID: groupID, dates: dates),
            memberIDs: memberIDs, selectedDate: date).trains
        scopeIDs = Set(scopeValue.map(\.id))
        scopeKey = ScopeKey(memberIDs: memberIDs, areaKey: areaKey, dates: dates, groupID: groupID, year: year, trains: trains, region: region, date: date)
        return (scopeValue, scopeIDs)
    }

    // MARK: - the drawn rides

    private var rideKey: [RiddenRouteStore.DrawnRide]?
    private var rideIDsValue: Set<String> = []
    private var riddenCountriesValue: [String] = []

    /// `rideIDs` and `riddenCountries` — two passes over every drawn ride that
    /// were being made on every body evaluation for answers that change only
    /// when a route finishes solving.
    func rideSummary(
        _ rides: [RiddenRouteStore.DrawnRide]
    ) -> (ids: Set<String>, countries: [String]) {
        if let rideKey, ArrayGeneration.same(rideKey, rides) {
            return (rideIDsValue, riddenCountriesValue)
        }
        RailSignpost.ui.mark("derived.rideSummary", rides.count)
        var ids = Set<String>()
        var countries = Set<String>()
        ids.reserveCapacity(rides.count)
        for ride in rides {
            ids.insert(ride.id)
            countries.insert(ride.country)
        }
        rideIDsValue = ids
        riddenCountriesValue = countries.sorted()
        rideKey = rides
        return (rideIDsValue, riddenCountriesValue)
    }

    // MARK: - the map's ride scope

    private var scopedRidesKey: (rides: [RiddenRouteStore.DrawnRide], ids: Set<String>)?
    private var scopedRidesValue: [RiddenRouteStore.DrawnRide] = []

    /// The drawn rides, narrowed to a destination's scope.
    ///
    /// Held rather than filtered per read, and that is not only about the
    /// filter's own cost: `RailMapView` takes an O(1) path when the array it
    /// is handed still shares its buffer with the one the coordinator holds,
    /// and falls back to a signature comparison over every ride when it does
    /// not. A freshly filtered array never shares, so a destination that
    /// scopes the map would pay that comparison on every frame of a sheet
    /// drag — and the Upcoming destination, which scopes it, is the one the
    /// app opens on.
    ///
    /// One slot: a body evaluation asks at most one destination's question.
    func rides(
        _ rides: [RiddenRouteStore.DrawnRide], scopedTo ids: Set<String>
    ) -> [RiddenRouteStore.DrawnRide] {
        if let scopedRidesKey, scopedRidesKey.ids == ids,
           ArrayGeneration.same(scopedRidesKey.rides, rides) {
            return scopedRidesValue
        }
        scopedRidesValue = rides.filter { ids.contains($0.id) }
        scopedRidesKey = (rides, ids)
        return scopedRidesValue
    }

    // MARK: - the map's date scope

    private var dateScopeKey: (trains: [Train], date: String)?
    private var dateScopeIDs: Set<String> = []

    /// The ids of every journey that spans `date` — `map-date-filter`'s
    /// answer, which is a pass over every journey and was being made once
    /// per frame while the reader dragged the sheet.
    func trainIDs(spanning date: String, in trains: [Train]) -> Set<String> {
        if let dateScopeKey, dateScopeKey.date == date,
           ArrayGeneration.same(dateScopeKey.trains, trains) {
            return dateScopeIDs
        }
        dateScopeIDs = Set(
            trains.filter { Dates.trainSpans($0, date: date) }.map(\.id))
        dateScopeKey = (trains, date)
        return dateScopeIDs
    }

    // MARK: - which regions the store has anything in

    private var regionsKey: [Train]?
    private var regionsValue: [Region] = []

    /// The regions the reader actually has journeys in, in the catalog's own
    /// order — what the globe menu offers.
    ///
    /// Memoised for the reason everything here is: the menu's content is built
    /// on every body evaluation, not on the tap that opens it, and a sheet drag
    /// is one body evaluation per frame. Without this, dragging the panel
    /// scanned every journey once a frame to answer a question whose answer
    /// only moves when a record is added or deleted.
    func regions(in trains: [Train]) -> [Region] {
        if let regionsKey, ArrayGeneration.same(regionsKey, trains) { return regionsValue }
        var seen = Set<Region>()
        for train in trains { seen.insert(Region.resolved(train)) }
        regionsValue = Region.enabledOrdered.filter { seen.contains($0) }
        regionsKey = trains
        return regionsValue
    }

    // MARK: - the map's region scope

    private var regionScopeKey: (trains: [Train], region: Region)?
    private var regionScopeIDs: Set<String> = []

    /// The ids of every journey in one region — the same narrowing the list
    /// applies, so the map under All Journeys draws what that list holds
    /// (§4.2) rather than four networks under a one-region list.
    func trainIDs(inRegion region: Region, in trains: [Train]) -> Set<String> {
        if let regionScopeKey, regionScopeKey.region == region,
           ArrayGeneration.same(regionScopeKey.trains, trains) {
            return regionScopeIDs
        }
        regionScopeIDs = Set(
            trains.filter { Region.resolved($0) == region }.map(\.id))
        regionScopeKey = (trains, region)
        return regionScopeIDs
    }

    // MARK: - the passport's region + ridden scope

    private struct PassportScopeKey {
        let memberIDs: Set<String>?
        let scopeKey: String
        let dates: StatisticsDateSelection
        let groupID: String?
        let year: Int?
        let trains: [Train]
        let days: [ItineraryStore.Loaded.Day]
        let region: Region?
    }

    private var passportScopeKey: PassportScopeKey?
    private var passportScopeValue: (trains: [Train], days: [ItineraryStore.Loaded.Day], unconfirmed: Int) = ([], [], 0)

    /// The dashboard's region, year and confirmed-ride slice. The exact-day
    /// ticket is computed separately by `MileageStatisticsStore`.
    func passportScope(
        trains: [Train], days: [ItineraryStore.Loaded.Day], region: Region?, year: Int? = nil,
        groupID: String? = nil, dates: StatisticsDateSelection = StatisticsDateSelection(),
        scopeKey: String = "", memberIDs: Set<String>? = nil
    ) -> (trains: [Train], days: [ItineraryStore.Loaded.Day], unconfirmed: Int) {
        if let passportScopeKey, passportScopeKey.memberIDs == memberIDs, passportScopeKey.scopeKey == scopeKey,
           passportScopeKey.region == region, passportScopeKey.year == year,
           passportScopeKey.groupID == groupID, passportScopeKey.dates == dates,
           ArrayGeneration.same(passportScopeKey.trains, trains),
           ArrayGeneration.same(passportScopeKey.days, days) {
            return passportScopeValue
        }
        RailSignpost.ui.mark("derived.passportScope", trains.count)
        let slice = StatisticsMembership.slice(
            trains: trains, days: days.map { JourneyDay(date: $0.date, trains: $0.trains) },
            regionCode: region?.code, rule: Region.scopeRule,
            selection: .init(year: year, groupID: groupID, dates: dates), memberIDs: memberIDs)
        let value = (slice.trains, slice.days.map { ItineraryStore.Loaded.Day(date: $0.date, trains: $0.trains) }, slice.unconfirmed)
        passportScopeValue = value
        passportScopeKey = PassportScopeKey(memberIDs: memberIDs, scopeKey: scopeKey, dates: dates, groupID: groupID, year: year, trains: trains, days: days, region: region)
        return value
    }

    // MARK: - the days a region has records for

    private struct RegionDatesKey {
        let memberIDs: Set<String>?
        let scopeKey: String
        let year: Int?
        let trains: [Train]
        let days: [ItineraryStore.Loaded.Day]
        let region: Region?
    }

    private var regionDatesKey: RegionDatesKey?
    private var regionDatesValue: [String] = []

    /// `RailWorkspaceView.statisticsDates`, memoised — the calendar menu's own
    /// question, asked again on every body evaluation a sheet drag causes.
    func scopedDates(
        trains: [Train], days: [ItineraryStore.Loaded.Day], region: Region?, year: Int? = nil,
        scopeKey: String = "", memberIDs: Set<String>? = nil
    ) -> [String] {
        if let regionDatesKey, regionDatesKey.memberIDs == memberIDs, regionDatesKey.scopeKey == scopeKey,
           regionDatesKey.region == region, regionDatesKey.year == year,
           ArrayGeneration.same(regionDatesKey.trains, trains),
           ArrayGeneration.same(regionDatesKey.days, days) {
            return regionDatesValue
        }
        RailSignpost.ui.mark("derived.scopedDates", trains.count)
        regionDatesValue = StatisticsMembership.availableDates(
            trains: trains, regionCode: region?.code, rule: Region.scopeRule,
            year: year, memberIDs: memberIDs)
        regionDatesKey = RegionDatesKey(memberIDs: memberIDs, scopeKey: scopeKey, year: year, trains: trains, days: days, region: region)
        return regionDatesValue
    }

    private struct AvailableYearsKey {
        let trains: [Train]
        let regionCode: String?
        let groupID: String?
        let memberIDs: Set<String>?
        let currentYear: Int
        let selectedYear: Int?
    }

    private var availableYearsKey: AvailableYearsKey?
    private var availableYearsValue: [Int] = []

    /// `PassportWorkspaceView.availableYears`, memoised: it slices every train
    /// and was re-run on each body evaluation. Every input is in the key.
    func availableYears(
        trains: [Train], regionCode: String?, groupID: String?, memberIDs: Set<String>?,
        currentYear: Int, selectedYear: Int?
    ) -> [Int] {
        if let key = availableYearsKey, key.regionCode == regionCode, key.groupID == groupID,
           key.memberIDs == memberIDs, key.currentYear == currentYear,
           key.selectedYear == selectedYear, ArrayGeneration.same(key.trains, trains) {
            return availableYearsValue
        }
        RailSignpost.ui.mark("derived.availableYears", trains.count)
        availableYearsValue = StatisticsMembership.availableYears(
            trains: trains, regionCode: regionCode, rule: Region.scopeRule,
            groupID: groupID, memberIDs: memberIDs,
            currentYear: currentYear, selectedYear: selectedYear)
        availableYearsKey = AvailableYearsKey(
            trains: trains, regionCode: regionCode, groupID: groupID, memberIDs: memberIDs,
            currentYear: currentYear, selectedYear: selectedYear)
        return availableYearsValue
    }
}

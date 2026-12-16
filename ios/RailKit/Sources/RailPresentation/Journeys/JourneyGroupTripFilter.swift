import Foundation
import RailCore

/// A group picker works on recorded trips, independent of map visibility and membership.
public struct JourneyGroupTripFilter: Equatable, Sendable {
    public var company: String?
    public var trainType: String?
    public var station = ""
    public var serviceDays: ClosedRange<String>?
    public var departure: ClockWindow?

    public init() {}

    public struct ClockWindow: Equatable, Sendable {
        public var start: Int
        public var end: Int

        public init(start: Int = 0, end: Int = 1439) {
            self.start = start
            self.end = end
        }

        func includes(_ minute: Int) -> Bool {
            start <= end ? (start...end).contains(minute) : minute >= start || minute <= end
        }
    }

    /// Keep partial input out of the applied filter until the fields form valid bounds.
    public struct Bounds: Equatable, Sendable {
        public var firstDay = ""
        public var lastDay = ""
        public var fromTime = ""
        public var untilTime = ""

        public init() {}

        private static func day(_ raw: String) -> String? {
            guard case .valid(let year, _, _, let day) = EditorTime.parseDateInput(raw, defaultYear: 0),
                  year > 0 else { return nil }
            return day
        }

        private static func minute(_ raw: String) -> Int? {
            guard case .valid(_, let clock) = EditorTime.parseTime(raw), clock.dayOffset == 0 else { return nil }
            return clock.hour * 60 + clock.minute
        }

        public static func formatted(_ raw: String, date: Bool) -> String? {
            if date { return day(raw) }
            return minute(raw).map { TripNoteTime.text(minutes: $0) }
        }

        public var validDays: Bool {
            let start = Self.day(firstDay), end = Self.day(lastDay)
            if let start, let end { return start <= end }
            return (firstDay.isEmpty || start != nil) && (lastDay.isEmpty || end != nil)
        }

        public var validTimes: Bool {
            (fromTime.isEmpty || Self.minute(fromTime) != nil) && (untilTime.isEmpty || Self.minute(untilTime) != nil)
        }

        /// A single date means that service day. A missing clock bound runs to midnight.
        public func applying(to filter: JourneyGroupTripFilter) -> JourneyGroupTripFilter? {
            guard validDays, validTimes else { return nil }
            var result = filter
            let start = Self.day(firstDay), end = Self.day(lastDay)
            if let day = start ?? end {
                result.serviceDays = (start ?? day)...(end ?? day)
            } else {
                result.serviceDays = nil
            }
            result.departure = fromTime.isEmpty && untilTime.isEmpty ? nil :
                ClockWindow(start: Self.minute(fromTime) ?? 0, end: Self.minute(untilTime) ?? 1439)
            return result
        }
    }

    public var activeCount: Int {
        [company != nil, trainType != nil, !station.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
         serviceDays != nil, departure != nil].filter { $0 }.count
    }

    /// Resolve localized labels once per source generation. Never index intermediate stops.
    public struct Entry: Sendable {
        public let id: String
        public let companies: [String]
        public let type: String
        public let day: String
        public let minute: Int?
        let endpoints: [String]
        let otherFields: [String]

        private static func departureMinute(_ value: String?) -> Int? {
            guard case .valid(_, let clock) = EditorTime.parseTime(value) else { return nil }
            return clock.hour * 60 + clock.minute
        }

        public init(train: Train, companies: [String], endpointAliases: [String] = []) {
            id = train.id
            self.companies = companies.filter { !$0.isEmpty }
            type = (train.trainType ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            day = Dates.trainDate(train)
            let first = train.stops.first
            minute = Self.departureMinute(first?.departure) ?? Self.departureMinute(first?.arrival)
            endpoints = [train.origin, train.destination] + endpointAliases
            otherFields = [train.number, train.numberEn, train.company, train.direction, train.operatorID]
                .compactMap { $0 } + [type, id, day] + companies + (train.operatorIDs ?? [])
        }
    }

    public func matchingIDs(in entries: [Entry], query: String = "") -> Set<String> {
        let endpoint = SearchTextQuery(station)
        let general = SearchTextQuery(query)
        var ids = Set<String>()
        for entry in entries {
            if let company, !entry.companies.contains(company) { continue }
            if let trainType, trainType != entry.type { continue }
            if let serviceDays, !serviceDays.contains(entry.day) || entry.day == Dates.undated { continue }
            if let departure, entry.minute.map(departure.includes) != true { continue }
            if !endpoint.isEmpty && !endpoint.matchesAll(fields: entry.endpoints) { continue }
            if !general.isEmpty && !general.matchesAll(fields: entry.endpoints + entry.otherFields) { continue }
            ids.insert(entry.id)
        }
        return ids
    }
}

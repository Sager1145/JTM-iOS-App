import RailCore
import RailPresentation
import SwiftUI

/// Presentation only. Never substitute translated text into route identities.
enum ShareStationNames {
    case translated, original

    @MainActor func title(_ name: String, code: String?, region: Region?, using l: AppLocalization) -> String {
        guard self == .translated else { return name }
        let resolved = l.stationName(name, code: code, region: region)
        if !resolved.isEmpty && resolved != name { return resolved }
        // The Japanese map also carries unambiguous by-name translations for
        // stops without a matching journey reading.
        guard region == .jp, l.language != .ja, let catalog = JapaneseRailNames.shared else { return name }
        let fallback = l.language == .en ? catalog.stations[name] : catalog.localizedStations[l.language.rawValue]?[name]
        guard let fallback, !fallback.isEmpty else { return name }
        return fallback
    }
}

/// Resolve pass stations and line identities once, independently of the map snapshot.
struct ShareTimeline: Sendable {
    let visits: [TripTimelineVisit]
    let intervals: [[TripTimelineStyle.Line]]

    @concurrent static func prepare(_ train: Train, badges: RouteBadgeIndex?, dark: Bool) async -> Self {
        let store = RailPackStore.shared
        let sequence = store.riddenLines(for: train, badges: badges)
        let expanded = store.timelineVisits(for: train, badges: badges).visits
        return Self(train: train, sequence: sequence, expanded: expanded, badges: badges, dark: dark)
    }

    init(train: Train, sequence: RiddenLineSequence, expanded: [TripTimelineVisit] = [],
         badges: RouteBadgeIndex? = nil, dark: Bool = false) {
        let visits = expanded.isEmpty ? train.stops.enumerated().map {
            TripTimelineVisit(stop: $0.element, recordedIndex: $0.offset)
        } : expanded
        self.visits = visits
        intervals = TripTimelineStyle(train: train, region: Region.resolved(train).code, badges: badges,
                                      dark: dark).intervals(sequence, visits: visits)
    }
}

/// Turns a journey, the filtered list, or the statistics into the strings a
/// ``ShareCardView`` prints. Reads only values computed once elsewhere (the
/// statistics store's view and passport, including its per-journey distance
/// and time maps); it never walks routes or recomputes mileage.
@MainActor
struct ShareCardBuilder {
    let localization: AppLocalization
    let passport: PassportStatistics?
    /// Drawn-route length by journey, used where the statistics have no
    /// matched distance yet.
    var drawnKm: [String: Double] = [:]
    var stationNames: ShareStationNames = .translated

    private func km(_ train: Train) -> Double? {
        passport?.journeyKm[train.id] ?? drawnKm[train.id].flatMap { $0 > 0 ? $0 : nil }
    }

    private func minutes(_ train: Train) -> Double? {
        if let minutes = passport?.journeyMinutes[train.id] { return minutes }
        return train.rideMinutes.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }

    private var l: AppLocalization { localization }

    // MARK: journey

    func journey(_ train: Train, stops mode: ShareStopsMode, timeline: ShareTimeline? = nil,
                 showLineNames: Bool = true) -> ShareCardContent {
        // The same boarding and alighting stops as the card, detail and sort.
        let first = train.stops.boardingStopIndex.map { train.stops[$0] }
        let last = train.stops.alightingStopIndex.map { train.stops[$0] }
        let rows = stopRows(train, mode: mode, timeline: timeline ?? ShareTimeline(
            train: train, sequence: RiddenLineSequence(train: train)), showLineNames: showLineNames)
        let region = Region.resolved(train)
        let origin = rows.first?.title ?? stationNames.title(
            train.origin, code: train.originStationCode, region: region, using: l)
        let destination = rows.last?.title ?? stationNames.title(
            train.destination, code: train.destinationStationCode, region: region, using: l)
        // main: operator names through companyText (English operator names).
        let company = Self.known(train.company).map(JourneyBranding.companyText)
            ?? JourneyBranding.operatorLabels(of: train).joined(separator: " / ")
        let eyebrow = Self.known(company) ?? ""

        var facts: [ShareCardContent.Fact] = []
        if let km = km(train) {
            facts.append(.init(id: "km", value: StatisticsFormat.km(km) + " km",
                               label: l.text("ios.share.fact.distance", fallback: "Distance")))
        }
        if let minutes = minutes(train) {
            facts.append(.init(id: "time", value: StatisticsFormat.duration(minutes, l),
                               label: l.text("ios.share.fact.time", fallback: "On board")))
        }
        let start = train.stops.boardingStopIndex ?? 0
        let end = train.stops.alightingStopIndex ?? 0
        let calls = train.stops.indices.filter {
            $0 >= start && $0 <= end
                && train.stops[$0].callEvidence == .stop
        }.count
        facts.append(.init(id: "stops", value: calls.formatted(),
                           label: l.text("ios.share.fact.stops", fallback: "Stops")))

        var header = train
        header.number = Self.known(train.number) ?? ""
        header.trainType = Self.known(train.trainType)
        let title = Self.known(JourneyTitle.compact(header)) ?? "\(origin) → \(destination)"
        let stationText = rows.map { row in
            let names = row.station?.captions.map(\.name).joined(separator: " → ")
            return [row.leading, row.title, row.trailing, names].compactMap { $0 }
                .filter { !$0.isEmpty }.joined(separator: "  ")
        }
        let date = Self.known(train.date)
        let spoken = ([title, eyebrow, date ?? ""] + stationText
            + facts.map { "\($0.label) \($0.value)" })
            .filter { !$0.isEmpty }.joined(separator: "\n")
        return ShareCardContent(
            accentHex: train.displayColorHex,
            eyebrow: eyebrow.isEmpty ? l.text("ios.share.scope.journey") : eyebrow,
            // The compact title, not the record's full name: the route is
            // the hero just below, so a name that spells it would say it twice.
            title: title,
            subtitle: date.map { StatisticsFormat.spelledDate($0, localization: l) },
            body: .journey(
                origin: origin, departure: first.flatMap { Self.clock($0.actualDeparture, $0.departure) ?? Self.clock($0.actualArrival, $0.arrival) },
                destination: destination, arrival: last.flatMap { Self.clock($0.actualArrival, $0.arrival) ?? Self.clock($0.actualDeparture, $0.departure) }),
            facts: facts,
            rows: rows,
            rowsHeading: l.text(mode.localizationKey),
            spokenText: spoken)
    }

    private static func known(_ value: String?) -> String? {
        guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        switch text.lowercased() {
        case "", "-", "—", "?", "unknown", "unknown line", "不明", "路線不明", "未知", "未知线路", "未知路線": return nil
        default: return text
        }
    }

    private static func clock(_ actual: String?, _ scheduled: String?) -> String? {
        for raw in [actual, scheduled] {
            if let text = known(raw), Dates.parseTimeToMinutes(text) != nil {
                return JourneyTimeText.compact(text)
            }
        }
        return nil
    }

    private func stopRows(_ train: Train, mode: ShareStopsMode, timeline: ShareTimeline,
                          showLineNames: Bool) -> [ShareCardContent.Row] {
        let visits = timeline.visits
        let end = train.stops.alightingStopIndex ?? train.stops.boardingStopIndex
        guard let start = train.stops.boardingStopIndex,
              let first = visits.firstIndex(where: { $0.recordedIndex == start }),
              let last = visits.lastIndex(where: { $0.recordedIndex == end }),
              first <= last else { return [] }
        let visible = (first...last).filter { index in
            index == first || index == last || mode == .all
                || (mode == .key && visits[index].stop.callEvidence == .stop)
        }
        let overnight = Set(Dates.dayBreaks(train).compactMap { boundary in
            train.stops.indices.first { $0 > boundary.index && train.stops[$0].callEvidence == .stop }
        })
        let region = Region.resolved(train)
        var previousName: String?
        return visible.enumerated().map { position, index in
            let visit = visits[index], stop = visit.stop
            let terminal = index == first || index == last
            let next = index == last ? index : visible[position + 1]
            var segments = [Color]()
            var captions = [TripTimelineStyle.Line]()
            // Hidden stations still delimit real line changes. Keep the order
            // and draw a single multi-colour connector between visible dots.
            for interval in timeline.intervals[index..<next] {
                for line in interval {
                    let name = line.name.components(separatedBy: " · ").compactMap(Self.known).joined(separator: " · ")
                    guard !name.isEmpty else { continue }
                    if segments.last != line.color { segments.append(line.color) }
                    if showLineNames, name != previousName { captions.append((name, line.color)) }
                    previousName = name
                }
            }
            // A station connector indicates order, even without a known line name.
            if index != last && segments.isEmpty { segments = [JourneyBranding.color(of: train)] }
            let arrival = Self.clock(stop.actualArrival, stop.arrival)
            let departure = Self.clock(stop.actualDeparture, stop.departure)
            let time: String
            if let mark = stop.timelinePassMark { time = mark }
            else if index == first { time = departure ?? arrival ?? "" }
            else if index == last { time = arrival ?? departure ?? "" }
            else if let arrival, let departure, arrival != departure { time = arrival + "–" + departure }
            else { time = arrival ?? departure ?? "" }
            return ShareCardContent.Row(
                id: String(index), leading: time,
                title: stationNames.title(stop.name, code: stop.n02StationCode, region: region, using: l),
                trailing: stop.platformNumber.flatMap { $0 >= 0 ? l.platformText($0) : nil },
                emphasised: terminal,
                station: .init(evidence: stop.callEvidence,
                               overnight: visit.recordedIndex.map(overnight.contains) ?? false,
                               segments: segments, captions: captions, ridden: stop.rideSegment))
        }
    }

    // MARK: list

    private func listMinutes(_ train: Train) -> Double? {
        if let actual = minutes(train), actual > 0 { return actual }
        guard TripListRules.isUpcoming(train, today: train.journeyClock.today(at: .now)),
              let first = train.boardingStopIndex, let last = train.alightingStopIndex,
              first < last else { return nil }
        // A plan has no ridden stops yet. Use the statistics clock on a
        // temporary boarding range, leaving the stored ride flags untouched.
        var planned = train
        planned.stops[first].rideSegment = true
        planned.stops[last].rideSegment = true
        return planned.rideMinutes
    }


    /// A list selection counted once. The summary card and the ticket both
    /// format these figures, so editing the ticket's words or switching the
    /// card style never walks the journeys again.
    struct ListTotals {
        let rides: Int
        let stops: Int
        let distance: Double
        let duration: Double
        /// A plan remains upcoming until its last planned ride is filed.
        let upcoming: Bool
        /// The one region every journey belongs to, if there is one.
        let region: Region?
        let confirmsRoute: Bool
        let days: Int
        let operators: Int
        let firstDate: String?
        let lastDate: String?
        let issuedSpan: String?
        let accentHex: String?
    }

    func listTotals(_ trains: [Train]) -> ListTotals {
        let now = Date()
        let dates = trains.compactMap(\.date)
        let regions = Set(trains.map { RouteScope($0).code })
        return ListTotals(
            rides: trains.count,
            stops: trains.reduce(0) { $0 + $1.stops.count },
            distance: trains.compactMap { km($0) }.reduce(0, +),
            duration: trains.compactMap { listMinutes($0) }.reduce(0, +),
            upcoming: trains.contains { TripListRules.isUpcoming($0, today: $0.journeyClock.today(at: now)) },
            region: regions.count == 1 ? Region.enabledOrdered.first { regions.contains($0.code) } : nil,
            confirmsRoute: trains.contains(where: \.requiresRouteConfirmation),
            days: Set(dates).count,
            operators: Set(trains.compactMap(\.company)).count,
            firstDate: dates.min(),
            lastDate: dates.max(),
            issuedSpan: StatisticsFormat.issuedSpan(trains: trains, localization: l),
            accentHex: trains.first?.displayColorHex)
    }

    /// Use the statistics ticket with totals computed from this share selection.
    /// The active dashboard can be showing an unrelated year or group.
    func listTicket(_ trains: [Train], region selection: ShareRegion = .all,
                    terminals: JourneyPoster.Terminals? = nil,
                    customTitle: String = "", customScope: String = "") -> TicketFaceCard {
        listTicket(listTotals(trains), region: selection, terminals: terminals,
                   customTitle: customTitle, customScope: customScope)
    }

    func listTicket(_ totals: ListTotals, region selection: ShareRegion = .all,
                    terminals: JourneyPoster.Terminals? = nil,
                    customTitle: String = "", customScope: String = "") -> TicketFaceCard {
        let title = terminals == nil
            ? l.text(totals.upcoming ? "ios.tab.upcoming" : "ios.tab.history")
            : l.text("ios.journeyShare.stationTicketTitle")
        let distance = totals.distance
        let duration = totals.duration
        let region = totals.region
        func field(_ key: String, _ count: Int, _ unitKey: String? = nil) -> TicketField {
            let unit = unitKey.map { l.text($0) } ?? ""
            let value = count.formatted()
            return TicketField(label: l.text(key), value: value, unit: unit,
                               spoken: StatisticsFormat.ticketSpoken(value, unit), magnitude: Double(count))
        }
        let label = totals.confirmsRoute
            ? l.text("ios.routeGuide.confirmedDistance") : l.text("ios.ticket.label.distance")
        let heading = customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = customScope.trimmingCharacters(in: .whitespacesAndNewlines)
        let defaultScope = selection == .all
            ? StatisticsFormat.ticketScope(groups: [], groupID: nil, scopeName: nil, region: region, localization: l)
            : selection.title(l)
        let kmText = StatisticsFormat.km(distance)
        let time = StatisticsFormat.duration(duration, l)
        let displays: [TicketDisplay]
        var fields = [
            field("ios.ticket.label.rides", totals.rides, "ios.ticket.unit.rides"),
            field("ios.stops", totals.stops, "ios.ticket.unit.stops")
        ]
        if let terminals {
            displays = [
                .station(label: l.text("ios.ai.departure"), name: stationNames.title(
                    terminals.start, code: terminals.startCode, region: terminals.startRegion, using: l)),
                .station(label: l.text("ios.ai.arrival"), name: stationNames.title(
                    terminals.end, code: terminals.endCode, region: terminals.endRegion, using: l))
            ]
            fields += [
                TicketField(label: label, value: kmText, unit: "KM", spoken: "\(kmText) km", magnitude: distance),
                TicketField(label: l.text("ios.journeyShare.time"), value: time, spoken: time, magnitude: nil)
            ]
        } else {
            displays = [
                .figure(label: label, value: kmText, unit: "KM", spoken: "\(kmText) km", magnitude: distance),
                StatisticsFormat.ticketRideTime(duration, localization: l)
            ]
            fields += [
                field("ios.stats.days", totals.days),
                field("ios.stats.operatorsLabel", totals.operators, "ios.ticket.unit.operators")
            ]
        }
        return TicketFaceCard(
            kind: heading.isEmpty ? title : heading,
            scope: note.isEmpty ? defaultScope : note,
            displays: displays,
            fields: fields,
            span: totals.issuedSpan,
            issued: StatisticsFormat.ticketIssued(region: region, localization: l))
    }

    func list(_ totals: ListTotals, title: String) -> ShareCardContent {
        let span: String? = {
            guard let first = totals.firstDate, let last = totals.lastDate else { return nil }
            let a = StatisticsFormat.dayLabel(first, localization: l)
            let b = StatisticsFormat.dayLabel(last, localization: l)
            return a == b ? a : "\(a) – \(b)"
        }()
        let km = totals.distance
        let minutes = totals.duration
        var facts: [ShareCardContent.Fact] = [
            .init(id: "count", value: totals.rides.formatted(),
                  label: l.text("ios.share.fact.journeys", fallback: "Journeys")),
        ]
        if km > 0 {
            facts.append(.init(id: "km", value: StatisticsFormat.km(km) + " km",
                               label: l.text("ios.share.fact.distance", fallback: "Distance")))
        }
        if minutes > 0 {
            facts.append(.init(id: "time", value: StatisticsFormat.duration(minutes, l),
                               label: l.text("ios.share.fact.time", fallback: "On board")))
        }
        return ShareCardContent(
            accentHex: totals.accentHex,
            eyebrow: l.text("ios.share.scope.list"),
            title: title,
            subtitle: span,
            body: .list,
            facts: facts,
            rows: [],
            rowsHeading: nil,
            spokenText: ([title, span ?? ""] + facts.map { "\($0.label) \($0.value)" }).joined(separator: "\n"))
    }

    // MARK: statistics

    func statistics(
        store: MileageStatisticsStore, scopeTitle: String
    ) -> ShareCardContent? {
        guard let view = store.view else { return nil }
        let overall = view.overall
        let passport = self.passport
        let coverage = store.coverageReading(
            ridden: overall.networkKm, denominator: store.totalKm, localization: l)
        var facts: [ShareCardContent.Fact] = []
        if let passport, passport.totalMinutes > 0 {
            facts.append(.init(id: "time", value: StatisticsFormat.duration(passport.totalMinutes, l),
                               label: l.text("ios.share.fact.time", fallback: "On board")))
        }
        if let passport {
            facts.append(.init(id: "stations", value: passport.stations.count.formatted(),
                               label: l.text("ios.share.fact.stations", fallback: "Stations")))
            facts.append(.init(id: "operators", value: passport.operators.count.formatted(),
                               label: l.text("ios.share.fact.operators", fallback: "Operators")))
        }
        facts.append(.init(id: "coverage", value: coverage.bar,
                           label: l.text("ios.share.fact.coverage", fallback: "Network")))

        let months = passport?.months(in: store.selectedYear) ?? []
        let peak = Double(months.map(\.count).max() ?? 0)
        let monthBars = months.map { column in
            ShareCardContent.Bar(
                id: "m\(column.id)", label: "\(column.id)", value: column.count.formatted(),
                fraction: peak > 0 ? Double(column.count) / peak : 0)
        }
        let busiest = months.max { $0.count < $1.count }.flatMap { column -> String? in
            guard column.count > 0 else { return nil }
            return l.text("ios.share.busiest", params: [
                "month": .string(StatisticsFormat.monthName(column.id, localization: l)),
                "n": .number(Double(column.count)),
            ], fallback: "Busiest: \(StatisticsFormat.monthName(column.id, localization: l))")
        }
        let operatorPeak = passport?.operators.first?.km ?? 0
        let operatorBars = (passport?.operators.prefix(3) ?? []).map { tally in
            ShareCardContent.Bar(
                id: tally.id, label: StatisticsFormat.companyLabel(tally.name),
                value: StatisticsFormat.km(tally.km) + " km",
                fraction: operatorPeak > 0 ? tally.km / operatorPeak : 0)
        }
        let rides = passport?.journeys ?? 0
        let heroCaption = l.text("ios.share.heroCaption", params: ["n": .number(Double(rides))],
                                 fallback: "ridden on \(rides) journeys")
        return ShareCardContent(
            accentHex: nil,
            eyebrow: l.text("ios.share.scope.statistics"),
            title: scopeTitle,
            subtitle: nil,
            body: .statistics(
                hero: StatisticsFormat.km(overall.riddenAll), heroUnit: "km", heroCaption: heroCaption,
                months: monthBars, busiestMonth: busiest, operators: operatorBars),
            facts: facts,
            rows: [],
            rowsHeading: l.text("ios.share.rhythm", fallback: "Rides by month"),
            spokenText: ([scopeTitle, "\(StatisticsFormat.km(overall.riddenAll)) km", heroCaption]
                + facts.map { "\($0.label) \($0.value)" }).joined(separator: "\n"))
    }
}

import RailCore
import RailPresentation
import SwiftUI

/// A shared ticket and year filter above the active statistical report.
struct StatisticsDashboardContent: View {
    let years: [Int]
    @Environment(AppLocalization.self) private var localization
    /// Hidden regions and months leave Stats like the map and the lists.
    @Environment(TripHideFilter.self) private var tripHide: TripHideFilter?
    @Bindable var itineraries: ItineraryStore
    @Bindable var statistics: MileageStatisticsStore
    /// Which region's numbers these are.
    ///
    /// The map draws every region at once, but a statistic cannot: the
    /// categories differ (捷運 / 地下鐵, 高鐵 / 新幹線), and coverage is a
    /// fraction of one network's own length. So this screen keeps the region
    /// switch the rest of the app no longer has, and it is a `Binding` because
    /// the shell reloads `MileageStatisticsStore` when it moves.
    /// `nil` is 全部 — every network in one denominator.
    @Binding var region: Region?
    /// Explicit geometry-aware membership overrides the coarse region slice.
    var memberIDs: Set<String>? = nil
    /// The printed ticket scope for an area selection.
    var scopeName: String? = nil

    /// The workspace's shared memoisation cache — see ``WorkspaceDerived`` —
    /// so ``scoped(_:)`` computes its region + ridden slice once per (trains
    /// generation, region) rather than rebuilding a whole
    /// `ItineraryStore.Loaded` on every body evaluation.
    var derived: WorkspaceDerived

    /// Open one journey's record — §3.1's L4, which is a sheet.
    ///
    /// Not a selection. Passport has no journey panel to hand a selection to:
    /// §5.3 removed the 乘車記録 list from this screen because the log has a
    /// destination of its own, so tapping a journey here opens the record
    /// rather than silently changing what the map behind the panel draws.
    var selectGroup: (String?) -> Void
    var openJourney: (Train) -> Void
    /// A12: reveals the unconfirmed trips (History, ridden filter). `nil`
    /// leaves the note without the action.
    var showUnconfirmed: (() -> Void)?

    /// §13.2: work under about 400 ms must not flash progress UI at the
    /// reader. Held here rather than inside the summary because the summary is
    /// mounted and unmounted by this decision.
    @State private var progressVisible = false
    // Only the dashboard retains its last publication. Exports and the map always
    // use the live store, whose previous calculation is invalidated immediately.
    @State private var previousResult: PublishedResult?

    /// The year, month or weekday axis used by the journey rhythm chart.
    ///
    /// Month rather than year by default, and deliberately: a store covering
    /// one year has ONE year column and nothing to see, while every store has
    /// twelve months and a shape.
    @State private var rhythm: RhythmScale = .month

    /// Whether the two rankable lists are ordered by how often or by how far.
    /// Two properties rather than one, because the reference gives each list
    /// its own control and a reader comparing 里程 in one against 趟數 in the
    /// other is asking a question a shared toggle cannot hold.
    @State private var operatorMetric: RankMetric = .count
    @State private var routeMetric: RankMetric = .count

    /// `TOP_SEGMENT_CATEGORIES`. Not `view.categories`: the coverage rows carry
    /// a JR（含新幹線）row that is the UNION of two other rows, which is right
    /// for percentages and would merely duplicate sections here. Every row
    /// below is one EXCLUSIVE mode, which is why 在來線 reads as JR在來線.
    private struct TopSegmentSpec {
        /// `nil` = 全部鐵道, the unfiltered list.
        let mask: Int?
        let i18n: String
    }

    private static let topSegmentSections: [TopSegmentSpec] = [
        TopSegmentSpec(mask: nil, i18n: "stat.allrail"),
        TopSegmentSpec(mask: Statistics.maskHSR, i18n: "stat.hsr"),
        TopSegmentSpec(mask: Statistics.maskCONV, i18n: "stat.jrconv"),
        TopSegmentSpec(mask: Statistics.maskMETRO, i18n: "stat.metro"),
        TopSegmentSpec(mask: Statistics.maskPRIV, i18n: "stat.priv"),
        TopSegmentSpec(mask: Statistics.maskTRAM, i18n: "stat.tram"),
    ]


    private struct TopSegmentSection: Identifiable {
        let key: String
        let rows: [Statistics.TopRow]
        var id: String { key }
    }

    private struct CategoryDetail: Identifiable {
        let category: Statistics.Category
        let rows: [StatisticsLineCoverage.Row]
        var id: Int { category.mask }
    }

    /// The three axes 乘坐分佈 can be read on.
    enum RhythmScale: String, CaseIterable, Identifiable {
        case year, month, weekday
        var id: String { rawValue }
        var localizationKey: String { "ios.stats.scale.\(rawValue)" }
    }

    /// What a ranked list is ordered — and drawn — by.
    enum RankMetric: String, CaseIterable, Identifiable {
        case count, distance
        var id: String { rawValue }
        var localizationKey: String { "ios.stats.metric.\(rawValue)" }
    }

    /// One row of 距離紀錄's scale block: what the total is being compared to,
    /// and how far around it that is.
    ///
    /// Every figure is a real ratio against a real distance — the WGS-84
    /// equator the map's own kilometres are measured on, the Moon's mean
    /// distance, and the Sun's own circumference. §5.3 asks this screen to be
    /// more expressive than the editor while keeping the numbers accurate, and
    /// a souvenir figure that is not true is not a souvenir.
    private struct ScaleSpec {
        let i18n: String
        let systemImage: String
        let km: Double
    }

    private static let scaleSpecs: [ScaleSpec] = [
        ScaleSpec(i18n: "ios.stats.aroundEarth", systemImage: "globe.asia.australia", km: 40075.017),
        ScaleSpec(i18n: "ios.stats.toTheMoon", systemImage: "moon", km: 384_400),
        ScaleSpec(i18n: "ios.stats.aroundSun", systemImage: "sun.max", km: 4_375_517),
    ]

    private static let topSegmentLimit = 12

    private enum Report: String, CaseIterable {
        case overview, rankings, network
    }

    private enum Ranking: String, CaseIterable {
        case stations, routes, operators

        func rows(in passport: PassportStatistics) -> [PassportStatistics.Tally] {
            switch self {
            case .stations: passport.stations
            case .routes: passport.routes
            case .operators: passport.operators
            }
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var reportIndicator
    @State private var report = Report.overview
    @State private var ranking = Ranking.stations
    @State private var segmentKey = "stat.allrail"

    var body: some View {
        Group {
            if let all = itineraries.loaded.map(visibleStore) {
                let scope = scoped(all)
                let loaded = scope.loaded
                let current = publishedResult(loaded.trains)
                let result = current ?? loadingResult
                let updating = current == nil && result != nil
                VStack(alignment: .leading, spacing: 12) {
                    if let ticket = result {
                        TicketFaceCard(kind: ticket.kind, scope: ticket.scope,
                                       displays: ticket.displays, fields: ticket.fields,
                                       span: ticket.span, issued: ticket.issued)
                            .passportCard(.feature)
                            .accessibilityHidden(updating)
                            .accessibilityIdentifier("statisticsTicket")
                    } else if !loaded.trains.isEmpty, statistics.failureMessage == nil {
                        // Reserve the ticket while the first report is calculated.
                        // The progress indicator still waits for the normal delay.
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(.quaternary)
                            .frame(height: 132)
                            .accessibilityLabel(localization.text("ios.stats.calculating"))
                            .accessibilityIdentifier("statisticsPendingTicket")
                    }
                    if !loaded.trains.isEmpty, let daily = statistics.view?.daily {
                        dailyTicket(daily, trains: loaded.trains)
                    }
                    let groups = itineraries.orderedJourneyGroups
                    if !groups.isEmpty {
                        StatisticsScopeBar(
                            symbol: "folder", allLabel: localization.text("ios.journeyGroup.allTrips"),
                            options: groups.map { ($0.id, $0.name) },
                            selection: statistics.selectedJourneyGroupID,
                            accessibilityPrefix: "statisticsGroupBar", allID: "all",
                            select: selectGroup)
                        .accessibilityIdentifier("statisticsGroupBar")
                    }
                    StatisticsScopeBar(
                        symbol: "calendar", allLabel: localization.text("ios.stats.allTime"),
                        options: years.map { ($0, String($0)) }, selection: statistics.selectedYear,
                        accessibilityPrefix: "statisticsYear", allID: "allTime",
                        updating: updating
                            ? localization.text("ios.stats.calculating") : nil
                    ) { statistics.selectYear($0) }
                    .accessibilityIdentifier("statisticsYearBar")
                    if progressVisible {
                        StatisticsProgressView(store: statistics).transition(.opacity)
                    }
                    if let failure = statistics.failureMessage {
                        failureCard(failure)
                    }
                    if let result {
                        let stats = result.view
                        let passport = result.passport
                        if result.pending { pendingMileageNote }
                        reportPicker
                        ZStack(alignment: .topLeading) {
                            VStack(alignment: .leading, spacing: RailSpacing.s12) {
                                switch report {
                                case .overview:
                                    if let passport {
                                        overview(passport, year: result.year)
                                    } else {
                                        serviceReport(stats.overall, pending: result.allPending)
                                    }
                                case .rankings:
                                    if let passport {
                                        rankings(passport)
                                    } else if stats.overall.topSegments == nil {
                                        Text(localization.text("stats.empty")).foregroundStyle(.secondary)
                                    }
                                    topSegments(stats.overall)
                                case .network:
                                    coverage(stats)
                                    serviceReport(stats.overall, pending: result.allPending)
                                    lineDetails(stats)
                                }
                            }
                            .id(report)
                            .transition(RailMotion.disclosure(reduceMotion: reduceMotion))
                        }
                        .railAnimation(RailMotion.navigation, value: report, reduceMotion: reduceMotion)
                        .allowsHitTesting(!updating)
                        .accessibilityHidden(updating)
                    } else if loaded.trains.isEmpty {
                        emptyCard(unconfirmed: scope.unconfirmed)
                    }
                }
                .onChange(of: statistics.publishGeneration, initial: true) {
                    previousResult = current
                }
#if DEBUG
                .background(alignment: .topLeading) { statisticsDebug(loaded: loaded) }
#endif
            } else {
                ProgressView(localization.text("ios.stats.calculating"))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, RailSpacing.s32)
            }
        }
        #if DEBUG
        .onChange(of: report, initial: true) { _, mode in RailTrace.record("stats.report", mode.rawValue) }
        .onChange(of: ranking) { _, mode in RailTrace.record("stats.ranking", mode.rawValue) }
        .onChange(of: statistics.publishGeneration) { _, _ in RailTrace.mark("stats.published") }
        #endif
        .onChange(of: scopeName == nil || statistics.hasAreaIndex ? years : nil, initial: true) { _, available in
            guard let available else { return }
            if statistics.selectedJourneyGroupID != nil, let year = statistics.selectedYear,
               !available.contains(year) {
                statistics.selectYear(nil)
            }
        }
        .background {
            StatisticsProgressGate(store: statistics, progressVisible: $progressVisible)
                .allowsHitTesting(false)
        }
    }

    private var reportPicker: some View {
        HStack(spacing: 0) {
            ForEach(Report.allCases, id: \.self) { item in
                let active = report == item
                Button {
                    RailTrace.mark("Button")
                    report = item
                } label: {
                    Text(localization.text("ios.stats.\(item.rawValue)"))
                        .font(.body.weight(active ? .bold : .medium))
                        .contentTransition(reduceMotion ? .opacity : .interpolate)
                        .foregroundStyle(Color.primary.opacity(active ? 1 : 0.76))
                        .frame(maxWidth: .infinity, minHeight: RailSize.touch)
                        .overlay(alignment: .bottom) {
                            if active {
                                Capsule().fill(.tint).frame(height: RailSize.indicator)
                                    .railSelectionIndicator(in: reportIndicator, reduceMotion: reduceMotion)
                                    .padding(.horizontal, RailSpacing.s8)
                            }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(RailPressStyle())
                .accessibilityAddTraits(active ? [.isSelected] : [])
                .accessibilityIdentifier("statisticsReport-\(item.rawValue)")
            }
        }
        .background(alignment: .bottom) { Divider() }
        .railAnimation(RailMotion.selection, value: report, reduceMotion: reduceMotion)
        .sensoryFeedback(.selection, trigger: report)
    }

    private func heading(_ key: String) -> some View {
        Text(localization.text(key))
            .font(.title3.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private func note(_ key: String) -> some View {
        Text(localization.text(key))
            .font(.caption).foregroundStyle(Color.statsCaption)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func metric(_ name: String, _ value: String) -> some View {
        adaptiveRow(label: Text(name).font(.subheadline).foregroundStyle(Color.statsCaption),
                    value: Text(value).font(.subheadline.weight(.semibold)).monospacedDigit().statisticsNumber(value))
            .accessibilityElement(children: .combine)
    }

#if DEBUG
    private func statisticsDebug(loaded: ItineraryStore.Loaded) -> some View {
        let km = statistics.view.map {
            String(format: "%.1f", ((statistics.passport?.totalKm ?? $0.overall.services.km) * 10).rounded() / 10)
        } ?? "-1"
        return Text(" ")
            .foregroundStyle(.clear)
            .frame(width: 1, height: 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Statistics debug")
            .accessibilityValue(
                "journeys=\(loaded.trains.count);km=\(km);scope=\(ticketScope)")
            .accessibilityIdentifier("statisticsDebug")
            .accessibilityHidden(false)
    }
#endif

    private var pendingMileageNote: some View {
        Text(localization.text("ios.routeGuide.pendingMileageNote"))
            .railText(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The progress card. Reading ``MileageStatisticsStore/progress`` stays in
    /// this view and in ``StatisticsProgressGate``; the dashboard reads
    /// ``progressVisible`` instead, so a progress tick does not rebuild the cards.
    private struct StatisticsProgressView: View {
        var store: MileageStatisticsStore
        @Environment(AppLocalization.self) private var localization
        @State private var canRetry = false

        var body: some View {
            if let progress = store.progress {
                StatisticsProgressSummary(progress: progress)
                    .task(id: store.requestRevision) {
                        canRetry = false
                        do { try await Task.sleep(for: .seconds(8)) } catch { return }
                        canRetry = true
                    }
                if canRetry {
                    Button(localization.text("ios.journeyShare.retry")) { RailTrace.mark("Button"); store.retryLoad() }
                        .accessibilityIdentifier("statisticsRetry")
                }
            }
        }
    }

    /// Owns the show/hide delay. Reading `progress` here does not rebuild the
    /// statistic cards.
    private struct StatisticsProgressGate: View {
        var store: MileageStatisticsStore
        @Binding var progressVisible: Bool
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            Color.clear
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .task(id: store.progress == nil) {
                    // Both writes are animated, not just the arrival. The card leaving
                    // is the moment the five result cards take its place, and an
                    // unanimated departure is the one the reader actually sees as a
                    // jump — the arrival happens 400 ms into a wait nobody is watching
                    // closely.
                    //
                    // `withAnimation` rather than `.animation(_:value:)` on the card:
                    // the value that changes is this view's own state and the thing
                    // that must animate is a MOUNT, and a transition is inert unless
                    // the insertion happens inside an animated transaction. The same
                    // split `RideCard` makes for its detail body.
                    guard store.progress != nil else {
                        withAnimation(settle) { progressVisible = false }
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(400))
                    let visible = store.progress != nil
                    withAnimation(settle) { progressVisible = visible }
                }
        }

        private var settle: Animation {
            RailMotion.animation(RailMotion.replace, reduceMotion: reduceMotion)
        }
    }

    // MARK: - 本日乗車 — the day in scope, as a ticket of its own

    /// `#stats-daily`'s subtitle: how long, over how many trains.
    ///
    /// Spoken only now. The face states both figures in fields of their own,
    /// so this is what VoiceOver hears in place of reading a form aloud.
    private func dailySubtitle(_ daily: Statistics.DailyStats?) -> String {
        let time = daily.map { StatisticsFormat.duration($0.stats.rideMinutes, localization) }
            ?? StatisticsFormat.unset
        let trains = localization.text(
            "stat.trains",
            params: [
                "n": daily.map { Localization.Param.number(Double($0.trainCount)) }
                    ?? .string(StatisticsFormat.unset)
            ])
        return "\(localization.text("stat.time")) \(time) · \(trains)"
    }

    /// `#stats-daily`, issued as a second ticket under the record card rather
    /// than stamped inside it.
    ///
    /// The same stock, the same 組版, and its own 券種名 — which is the whole
    /// of the difference from the block this replaces. A day is not a footnote
    /// to the total above it; it is the same set of questions asked over one
    /// date, and the design's face answers a set of questions. Printing it
    /// into the middle of the record's own 券面 meant a second heading, a
    /// second date and a perforation on a card that already had a 券種名 at
    /// the top and an issuing line at the foot.
    ///
    /// Where the record card puts 集計範囲 in its corner, this one has the
    /// region too — a day in Japan and the same day counted worldwide are
    /// different figures, and the ticket says which it is holding.
    ///
    /// The web app renders this block whether or not a day is chosen, with
    /// `--` in every field, because in the browser the date bar that scopes it
    /// is a different region of the page. Here the scope control sits in the
    /// panel header — visible at every sheet stop, on this destination only —
    /// so "no day is in scope" is stated by the control that owns the scope,
    /// and no ticket is issued. A card of dashes would say the same thing a
    /// second time, in the one register §13.1 rules out.
    private func dailyTicket(_ daily: Statistics.DailyStats, trains: [Train]) -> some View {
        // The same mutually-exclusive ride groups the block carried, and the
        // same accumulating figure as its headline: the day is part of the
        // total on the card above, and a part measured on the other convention
        // is not a part of it.
        let groups = StatisticsFormat.serviceRows(daily.stats.services)
        let dayTrains = trains.filter { Dates.trainDate($0) == daily.date }
        let pending = dayTrains.contains(where: \.requiresRouteConfirmation)
        let allPending = !dayTrains.isEmpty && dayTrains.allSatisfy(\.requiresRouteConfirmation)
        let distance = allPending ? localization.text("ios.routeGuide.unknownDistance")
            : StatisticsFormat.km(daily.stats.services.km)
        let rides = daily.trainCount.formatted()
        let ridesUnit = localization.text("ios.ticket.unit.rides")
        return TicketFaceCard(
            kind: "本日乗車",
            scope: ticketScope,
            displays: [
                .figure(
                    label: pending ? localization.text("ios.routeGuide.confirmedDistance")
                        : localization.text("ios.ticket.label.distance"),
                    value: distance,
                    unit: allPending ? "" : "KM",
                    spoken: allPending ? distance : dailySpoken(daily),
                    magnitude: allPending ? nil : daily.stats.services.km),
                StatisticsFormat.ticketRideTime(daily.stats.rideMinutes, localization: localization),
            ],
            // 車種 in the three fields the four-cell block has left, which is
            // the one place these two faces differ in what they print: the
            // record card qualifies its distance with what the reader has
            // covered, and a single day is better qualified by what it was
            // spent on.
            fields: [
                TicketField(
                    label: localization.text("ios.ticket.label.rides"),
                    value: rides,
                    unit: ridesUnit,
                    spoken: StatisticsFormat.ticketSpoken(rides, ridesUnit), magnitude: Double(daily.trainCount))
            ]
                + groups.map { row in
                    let km = StatisticsFormat.km(row.group.km)
                    return TicketField(
                        label: localization.statsCategoryText(row.key),
                        value: allPending ? distance : km,
                        unit: allPending ? "" : "KM",
                        spoken: allPending ? distance : "\(km) km · \(serviceDetail(row.group))",
                        magnitude: allPending ? nil : row.group.km)
                },
            span: localization.text(
                "ios.ticket.spanDay", params: ["date": .string(TripDateLabel.label(daily.date, .compact, language: localization.language))]),
            issued: StatisticsFormat.ticketIssued(region: region, localization: localization)
        )
        .passportCard(.feature)
    }

    private func dailySpoken(_ daily: Statistics.DailyStats?) -> String {
        guard let daily else { return localization.text("ios.stats.unsetSpoken") }
        return "\(StatisticsFormat.km(daily.stats.services.km)) km · \(dailySubtitle(daily))"
    }


    /// 集計範囲 — the region the figures are counted over, for the corner of
    /// the face.
    ///
    /// The panel header carries this scope too, and an earlier revision of
    /// this card dropped its region chip for exactly that reason (§5.1: one
    /// value, one place). This is not that chip coming back. A chip was a
    /// control that looked interactive and answered a question the header had
    /// already answered; 「（日本）」 in the corner of a 券面 is the DOCUMENT
    /// stating its own scope, which is also printed by the shared ticket face
    /// when the composer exports it without a panel header.
    private var ticketScope: String {
        StatisticsFormat.ticketScope(
            groups: itineraries.orderedJourneyGroups,
            groupID: statistics.selectedJourneyGroupID, scopeName: scopeName,
            region: region, localization: localization)
    }

    private struct PublishedResult {
        let view: Statistics.MileageStatsView
        let passport: PassportStatistics?
        let year: Int?
        let pending: Bool
        let allPending: Bool
        let kind: String
        let scope: String
        let displays: [TicketDisplay]
        let fields: [TicketField]
        let span: String?
        let issued: String
    }

    private var loadingResult: PublishedResult? {
        guard case .loading = statistics.state else { return nil }
        return previousResult
    }

    private func publishedResult(_ trains: [Train]) -> PublishedResult? {
        guard case .loaded = statistics.state, !trains.isEmpty, let view = statistics.view,
              let content = statistics.recordTicketContent(trains: trains, localization: localization)
        else { return nil }
        return PublishedResult(
            view: view, passport: statistics.passport.flatMap { $0.isEmpty ? nil : $0 },
            year: statistics.selectedYear, pending: content.pending, allPending: content.allPending,
            kind: localization.text("ios.ticket.kind.history"), scope: ticketScope,
            displays: content.displays, fields: content.fields, span: content.span,
            issued: StatisticsFormat.ticketIssued(region: region, localization: localization))
    }

    // MARK: - Overview

    @ViewBuilder
    private func overview(_ passport: PassportStatistics, year: Int?) -> some View {
        StatisticsPanel {
            HStack {
                heading("ios.stats.activity")
                Spacer()
                Picker(localization.text("ios.stats.scaleLabel"), selection: ($rhythm).railTraced("Picker")) {
                    ForEach(RhythmScale.allCases) { scale in
                        Text(localization.text(scale.localizationKey)).tag(scale)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(minHeight: RailSize.touch)
                .accessibilityIdentifier("statisticsScale")
            }
            StatisticsColumnChart(columns: rhythmColumns(passport, year: year))
                .id(rhythm)
            if passport.undated > 0 {
                Text(localization.text("ios.stats.undatedHeld", params: ["n": .number(Double(passport.undated))]))
                    .font(.caption).foregroundStyle(Color.statsCaption)
            }
            Divider()
            Text(localization.text("ios.stats.perJourney"))
                .font(.subheadline).foregroundStyle(Color.statsCaption)
            HStack(spacing: 12) {
                average("ruler", passport.measuredJourneys == 0 ? localization.text("ios.routeGuide.unknownDistance") :
                            "\(StatisticsFormat.km(passport.averageKm)) km", label: "ios.ticket.label.distance")
                Divider().frame(height: 26)
                average("clock", StatisticsFormat.duration(passport.averageMinutes, localization), label: "stat.time")
            }
        }
        if passport.longestByDistance != nil || passport.longestByTime != nil {
            StatisticsPanel {
                heading("ios.stats.records")
                if let longest = passport.longestByDistance {
                    record("ios.stats.longestByDistance", longest, "\(StatisticsFormat.km(longest.km)) km")
                    if let shortest = passport.shortestByDistance, shortest.id != longest.id {
                        Divider()
                        record("ios.stats.shortestByDistance", shortest, "\(StatisticsFormat.km(shortest.km)) km")
                    }
                }
                if let longest = passport.longestByTime {
                    if passport.longestByDistance != nil { Divider() }
                    record("ios.stats.longestByTime", longest, StatisticsFormat.duration(longest.minutes, localization))
                    if let shortest = passport.shortestByTime, shortest.id != longest.id {
                        Divider()
                        record("ios.stats.shortestByTime", shortest, StatisticsFormat.duration(shortest.minutes, localization))
                    }
                }
            }
        }
        StatisticsPanel {
            heading("ios.stats.perspective")
            ForEach(Self.scaleSpecs, id: \.i18n) { spec in
                let multiple = passport.totalKm / spec.km
                if multiple.isFinite && multiple >= 0.005 {
                    HStack(spacing: 10) {
                        Image(systemName: spec.systemImage).foregroundStyle(RailPalette.accent).accessibilityHidden(true)
                        metric(localization.text(spec.i18n), "\(multipleText(multiple))×")
                    }
                }
            }
            let minutes = passport.totalMinutes
            HStack(alignment: .top, spacing: 4) {
                equivalent("ios.stats.days", minutes / 1440)
                equivalent("ios.stats.weeks", minutes / 10080)
                equivalent("ios.stats.months", minutes / 43200)
                equivalent("ios.stats.years", minutes / 525600)
            }
        }
    }

    private func average(_ symbol: String, _ value: String, label: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(RailPalette.accent).font(.subheadline)
            Text(value).font(.system(.title3, design: .rounded, weight: .semibold)).monospacedDigit()
                .statisticsNumber(value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(localization.text(label)))
        .accessibilityValue(Text(value))
    }

    private func equivalent(_ key: String, _ value: Double) -> some View {
        VStack(spacing: 4) {
            let printed = spanText(value)
            Text(printed).font(.headline).monospacedDigit().statisticsNumber(printed, value: value)
            note(key)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func record(_ key: String, _ journey: PassportStatistics.Journey, _ value: String) -> some View {
        let train = ridden(journey)
        let from = StatisticsFormat.placeName(journey.from, in: journey.region, region: region, localization: localization)
        let to = StatisticsFormat.placeName(journey.to, in: journey.region, region: region, localization: localization)
        let row = HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                adaptiveRow(label: Text(localization.text(key)).font(.caption.weight(.medium)).foregroundStyle(Color.statsCaption),
                            value: Text(value).font(.headline).monospacedDigit().statisticsNumber(value))
                Text("\(from) → \(to)").font(.subheadline.weight(.semibold))
                Text(journeyCaption(journey)).font(.caption).foregroundStyle(Color.statsCaption)
            }
            if train != nil {
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.statsCaption)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: RailSize.touch, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        if let train {
            Button { RailTrace.mark("Button"); openJourney(train) } label: { row }
                .buttonStyle(RailRowPressStyle())
                .accessibilityIdentifier("statisticsRecord-\(key)")
        } else {
            row
        }
    }

    private func rhythmColumns(_ passport: PassportStatistics, year: Int?)
        -> [StatisticsColumnChart.Column]
    {
        switch rhythm {
        case .year:
            // Four digits per column stops fitting somewhere past eight of
            // them, so a long record keeps the century for VoiceOver and the
            // highlight line and shows the axis the way every chart does.
            let abbreviate = passport.byYear.count > 8
            return passport.byYear.map { column in
                let full = String(column.id)
                return StatisticsColumnChart.Column(
                    id: column.id,
                    label: abbreviate ? String(full.suffix(2)) : full,
                    name: full,
                    count: column.count,
                    spoken: StatisticsFormat.journeyCount(column.count, localization: localization))
            }
        case .month:
            return passport.months(in: year).map { column in
                StatisticsColumnChart.Column(
                    id: column.id,
                    label: column.id.formatted(),
                    name: StatisticsFormat.monthName(column.id, localization: localization),
                    count: column.count,
                    spoken: StatisticsFormat.journeyCount(column.count, localization: localization))
            }
        case .weekday:
            return passport.weekdays(in: year).map { column in
                StatisticsColumnChart.Column(
                    id: column.id,
                    label: StatisticsFormat.weekdayLabel(column.id, short: true, localization: localization),
                    name: StatisticsFormat.weekdayLabel(column.id, short: false, localization: localization),
                    count: column.count,
                    spoken: StatisticsFormat.journeyCount(column.count, localization: localization))
            }
        }
    }

    private func multipleText(_ value: Double) -> String {
        let digits: Int
        switch abs(value) {
        case 10...: digits = 0
        case 0.1...: digits = 1
        case 0.01...: digits = 2
        default: digits = 3
        }
        return value.formatted(.number.precision(.fractionLength(digits)))
    }

    private func spanText(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        return multipleText(value)
    }

    private func ridden(_ journey: PassportStatistics.Journey) -> Train? {
        itineraries.loadedTrain(id: journey.id)
    }

    /// The train, and the day it ran — the reference's "WS 255 · 20 Feb 2025".
    private func journeyCaption(_ journey: PassportStatistics.Journey) -> String {
        let day = journey.date.isEmpty ? nil : TripDateLabel.label(journey.date, .compact, language: localization.language)
        let title = ridden(journey).map { JourneyTitle.compact(localization.journeyDisplayTrain($0)) } ?? journey.title
        return [title, day].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: - Rankings

    @ViewBuilder
    private func rankings(_ passport: PassportStatistics) -> some View {
        let available = Ranking.allCases.filter { !$0.rows(in: passport).isEmpty }
        if let category = available.contains(ranking) ? ranking : available.first {
            let rows = category.rows(in: passport)
            let order = category == .operators ? $operatorMetric : $routeMetric
            StatisticsPanel {
                JTMSegments(localization.text("ios.stats.rankings"), selection: (Binding(get: { category }, set: { ranking = $0 })).railTraced("JTMSegments"), choices: available) { item in
                    localization.text("ios.stats.\(item.rawValue)")
                }
                .accessibilityIdentifier("statisticsRanking")
                HStack {
                    Text(rows.count.formatted()).font(.system(.title, design: .rounded, weight: .semibold))
                        .monospacedDigit().statisticsNumber(rows.count.formatted(), value: Double(rows.count))
                    Text(localization.text("ios.stats.unit.\(category.rawValue)"))
                        .font(.subheadline).foregroundStyle(Color.statsCaption)
                    Spacer(minLength: 0)
                    if category != .stations {
                        Picker(localization.text("ios.stats.rankBy"), selection: (order).railTraced("Picker")) {
                            ForEach(RankMetric.allCases) { metric in
                                Text(localization.text(metric.localizationKey)).tag(metric)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .accessibilityIdentifier("statisticsRankMetric")
                    }
                }
                .frame(minHeight: RailSize.touch)
                StatisticsRankedList(rows: rows, byDistance: category != .stations && order.wrappedValue == .distance,
                                     showDistance: category != .stations) { tally in
                    switch category {
                    case .stations:
                        StatisticsFormat.placeName(tally.name, in: tally.region, region: region, localization: localization)
                    case .operators:
                        StatisticsFormat.companyLabel(tally.name)
                    case .routes:
                        StatisticsFormat.routeLabel(tally, region: region, localization: localization)
                    }
                }
                .id(category)
                if category != .operators { note("ios.stats.\(category.rawValue)Hint") }
            }
        }
        if passport.regions.count > 1 {
            StatisticsPanel {
                heading("ios.stats.regionsTitle")
                ForEach(passport.regions) { tally in
                    let name = StatisticsFormat.regionName(tally.region, localization: localization)
                    let rides = StatisticsFormat.rideCount(tally.count, localization: localization)
                    metric("\(StatisticsFormat.flag(tally.region)) \(name)", "\(rides) · \(StatisticsFormat.km(tally.km)) km")
                }
            }
        }
    }

    @ViewBuilder
    private func topSegments(_ stats: Statistics.MileageStats) -> some View {
        let top = stats.topSegments
        let sections = Self.topSegmentSections.compactMap { spec -> TopSegmentSection? in
            let rows: [Statistics.TopRow]
            if let mask = spec.mask {
                rows = top?.byMask.first(where: { $0.mask == mask })?.rows ?? []
            } else {
                rows = top?.all ?? []
            }
            return rows.isEmpty ? nil : TopSegmentSection(key: spec.i18n, rows: rows)
        }
        if let current = sections.first(where: { $0.key == segmentKey }) ?? sections.first {
            StatisticsPanel {
                heading("stats.topSegmentsTitle")
                Picker(localization.text("stats.topSegmentsTitle"),
                       selection: (Binding(get: { current.key }, set: { segmentKey = $0 })).railTraced("Picker")) {
                    ForEach(sections) { item in
                        Text(localization.statsCategoryText(item.key)).tag(item.key)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .accessibilityIdentifier("statisticsSegmentCategory")
                ForEach(Array(current.rows.prefix(Self.topSegmentLimit).enumerated()), id: \.offset) { index, row in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(String(format: "%02d", index + 1))
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(index == 0 ? RailPalette.accent : .secondary)
                        let name = StatisticsFormat.sectionLabel(row, region: region, localization: localization)
                        let count = StatisticsFormat.rideCount(row.count, localization: localization)
                        metric(name, "\(count) · \(StatisticsFormat.km(row.km)) km")
                    }
                    .accessibilityElement(children: .combine)
                }
                note("stats.topSegmentsHint")
            }
        }
    }

    // MARK: - Network

    @ViewBuilder
    private func coverage(_ view: Statistics.MileageStatsView) -> some View {
        let stats = view.overall
        let total = statistics.totalKm
        let overall = statistics.coverageReading(ridden: stats.networkKm, denominator: total, localization: localization)
        StatisticsPanel {
            HStack(spacing: 20) {
                ZStack {
                    Circle().stroke(.secondary.opacity(0.16), lineWidth: 7)
                    if overall.known, overall.fraction > 0, overall.fraction <= 1.000001 {
                        Circle()
                            .trim(from: 0, to: min(1, overall.fraction))
                            .stroke(AngularGradient(colors: [.statsSecondaryBlue, RailPalette.accent], center: .center,
                                                    startAngle: .zero, endAngle: .degrees(360 * overall.fraction)),
                                    style: StrokeStyle(lineWidth: 7, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    Text(overall.bar)
                        .statisticsNumber(overall.bar, value: overall.fraction)
                        .font(.system(.title2, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                        .padding(6)
                }
                .frame(width: 96, height: 96).padding(4)
                VStack(alignment: .leading, spacing: 6) {
                    heading("stats.coverageTitle")
                    let coverage = overall.known
                        ? "\(StatisticsFormat.km(stats.networkKm)) / \(StatisticsFormat.km(total)) km" : overall.text
                    Text(coverage)
                        .font(.subheadline).monospacedDigit().foregroundStyle(Color.statsCaption)
                        .statisticsNumber(coverage, value: stats.networkKm)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(localization.text("stats.coverageTitle")))
            .accessibilityValue(Text(overall.spoken))
            if overall.fraction > 1.000001 {
                Label(localization.text("ios.stats.overCoverage"), systemImage: "exclamationmark.triangle")
                    .font(.caption.weight(.medium))
            }
            Divider()
            ForEach(view.categories, id: \.mask) { category in
                let ridden = stats.riddenByMask[category.mask] ?? 0
                let denominator = statistics.totalsByMask[category.mask] ?? 0
                let reading = statistics.coverageReading(ridden: ridden, denominator: denominator, localization: localization)
                proportion(localization.statsCategoryText(category.i18n), reading.bar,
                           reading.known ? "\(StatisticsFormat.km(ridden)) / \(StatisticsFormat.km(denominator)) km" : reading.text,
                           reading.fraction, spoken: reading.spoken)
            }
            note("ios.stats.coverageBasis")
        }
        StatisticsPanel {
            heading("ios.stats.mileage")
            metric(localization.text("ios.stats.totalRiddenKm"), "\(StatisticsFormat.km(stats.totalRiddenKm)) km")
            metric(localization.text("ios.stats.currentRiddenKm"), "\(StatisticsFormat.km(stats.currentNetworkRiddenKm)) km")
            Divider()
            metric(localization.text("ios.stats.historicalKm"), "\(StatisticsFormat.km(stats.historicalUniqueKm)) km")
            metric(localization.text("ios.stats.retiredKm"), "\(StatisticsFormat.km(stats.retiredNetworkKm)) km")
            metric(localization.text("ios.stats.relocatedOldKm"), "\(StatisticsFormat.km(stats.relocatedOldKm)) km")
            metric(localization.text("ios.stats.retiredLines"), stats.historicalLineCount.formatted())
        }
    }

    private func proportion(_ name: String, _ value: String, _ detail: String, _ fraction: Double,
                            spoken: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            adaptiveRow(label: Text(name).font(.subheadline.weight(.medium)),
                        value: Text(value).font(.subheadline.bold()).monospacedDigit().statisticsNumber(value))
            if fraction > 1.000001 {
                Label(localization.text("ios.stats.overCoverage"), systemImage: "exclamationmark.triangle")
                    .font(.caption.weight(.medium))
            } else {
                StatisticsTrack(fraction: fraction, color: .statsSecondaryBlue)
            }
            Text(detail).font(.caption).foregroundStyle(Color.statsCaption).monospacedDigit()
                .statisticsNumber(detail)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(name))
        .accessibilityValue(Text([spoken ?? "\(value) · \(detail)",
                                  fraction > 1.000001 ? localization.text("ios.stats.overCoverage") : nil]
            .compactMap { $0 }.joined(separator: ". ")))
    }

    private func serviceReport(_ stats: Statistics.MileageStats, pending: Bool) -> some View {
        let groups = StatisticsFormat.serviceRows(stats.services)
        let total = groups.reduce(0) { $0 + $1.group.km }
        return StatisticsPanel {
            heading("ios.stats.serviceDistance")
            note("ios.stats.serviceBasis")
            ForEach(groups) { row in
                proportion(localization.statsCategoryText(row.key),
                           pending ? localization.text("ios.routeGuide.unknownDistance") : "\(StatisticsFormat.km(row.group.km)) km",
                           serviceDetail(row.group), total > 0 ? row.group.km / total : 0)
            }
            Divider()
            metric(localization.text("stat.time"), StatisticsFormat.duration(stats.rideMinutes, localization))
        }
    }

    private func lineTitle(_ row: StatisticsLineCoverage.Row) -> String {
        let name: String
        if localization.language == .en, region == .jp || region == nil,
           let names = JapaneseRailNames.shared {
            let id = "jp-\(row.operatorName)-\(row.name)"
            let exact = names.line(id: id, name: row.name)
            name = exact ?? (region == .jp ? names.line(id: nil, name: row.name) : nil) ?? row.name
        } else {
            name = row.name
        }
        return row.company.isEmpty ? name : "\(row.company) · \(name)"
    }

    @ViewBuilder
    private func lineDetails(_ view: Statistics.MileageStatsView) -> some View {
        let sections = view.categories.compactMap { category -> CategoryDetail? in
            let rows = StatisticsLineCoverage.rows(
                mask: category.mask, totals: statistics.lineTotals,
                operators: statistics.lineOperators, ridden: view.overall.lineRidByCat)
            return rows.isEmpty ? nil : CategoryDetail(category: category, rows: rows)
        }
        if !sections.isEmpty {
            StatisticsPanel {
                heading("ios.stats.lines")
                ForEach(sections) { section in
                    DisclosureGroup {
                        LazyVStack(spacing: 14) {
                            ForEach(section.rows) { row in
                                let reading = statistics.coverageReading(ridden: row.ridden, denominator: row.total, localization: localization)
                                proportion(lineTitle(row), reading.bar,
                                           reading.known ? "\(StatisticsFormat.km(row.ridden)) / \(StatisticsFormat.km(row.total)) km" : reading.text,
                                           reading.fraction, spoken: reading.spoken)
                            }
                        }
                        .padding(.vertical, 8)
                    } label: {
                        metric(localization.statsCategoryText(section.category.i18n),
                               section.rows.count.formatted() + " " + localization.text("ios.stats.unit.lines"))
                            .frame(minHeight: RailSize.touch)
                    }
                }
            }
        }
    }

    private func serviceDetail(_ group: Statistics.ServiceGroup) -> String {
        let time = StatisticsFormat.duration(group.minutes, localization)
        let trains = localization.text(
            "stat.trains", params: ["n": .number(Double(group.count))])
        return "\(time) · \(trains)"
    }

    // MARK: - states that are not numbers

    private func failureCard(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: RailSpacing.s4) {
            Label(
                localization.text("ios.stats.failedTitle"),
                systemImage: "exclamationmark.triangle")
                .railText(.cardTitle)
                .foregroundStyle(.primary)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(localization.text("ios.stats.failedBody"))
                .railText(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .statisticsCard()
        .accessibilityElement(children: .combine)
    }

    /// Nothing to count — and, when that is only true *until the reader says
    /// otherwise*, why.
    ///
    /// A reader whose whole store is unconfirmed journeys would otherwise be
    /// told they have ridden nothing, which is both true and useless. The
    /// second line is what makes the first one readable.
    private func emptyCard(unconfirmed: Int) -> some View {
        VStack(alignment: .leading, spacing: RailSpacing.s4) {
            Text(localization.text("stats.empty"))
            if unconfirmed > 0 {
                Text(unconfirmedMessage(unconfirmed))
                if let showUnconfirmed {
                    Button(action: { [perform = showUnconfirmed] in RailTrace.mark("Button"); perform() }) {
                        Text(localization.text(
                            "ios.stats.showUnconfirmed", params: ["n": .number(Double(unconfirmed))]))
                    }
                    .buttonStyle(.railTertiary)
                    .accessibilityIdentifier("statisticsShowUnconfirmed")
                }
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .statisticsCard()
    }

    /// 「尚未確認乘坐：N 趟。在行程詳情裡確認後就會計入。」
    private func unconfirmedMessage(_ count: Int) -> String {
        localization.text(
            "ios.stats.unconfirmedHeld", params: ["n": .number(Double(count))])
    }

    // MARK: - shared bits

    /// Keep both sides readable when the card is narrow or text is enlarged.
    @ViewBuilder
    private func adaptiveRow(label: some View, value: some View) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                label.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 8)
                value
                    .fixedSize(horizontal: true, vertical: false)
                    .multilineTextAlignment(.trailing)
            }
            VStack(alignment: .leading, spacing: RailSpacing.s4) {
                label
                value
                    .multilineTextAlignment(.leading)
            }
        }
    }

    /// What this screen counts, and what it is holding back.
    ///
    /// The two travel together because they are one pass over the store, and
    /// because they are read together: the second is what stops the first from
    /// looking like a loss. A reader who has just written down a journey and
    /// watched 旅程數 not move needs a line saying why, and "waiting for you to
    /// confirm it" is a very different message from a number that silently did
    /// not change.
    private struct Scope {
        let loaded: ItineraryStore.Loaded
        /// Journeys in the region scope whose records do not say they were
        /// ridden.
        let unconfirmed: Int
    }

    /// This screen's slice of the working set: one region's confirmed rides,
    /// and the date buckets they occupy.
    ///
    /// The region itself is chosen in the panel header, which offers every
    /// region rather than only the ones with rides in them: a coverage figure
    /// of 0 % for a region you have not ridden is an answer, and a region that
    /// disappeared from the picker as soon as its last ride was deleted would
    /// look like a bug.
    ///
    /// The second filter is not a scope the reader chose. 旅程數, 出行日 and
    /// 停站數 are counted HERE while every kilometre beside them is counted in
    /// the store, so both have to draw the line between a journey taken and a
    /// journey merely written down in the same place — `MileageStatisticsStore`
    /// is handed a list already filtered by ``RailCore/RideLedger``,
    /// and a card that said "8 journeys, 0 km" because two of them were never
    /// confirmed would be this screen disagreeing with itself.
    /// The store minus hidden regions/months (same arrays until a choice or
    /// the store changes, so the memoised scope below keeps its key).
    private func visibleStore(_ loaded: ItineraryStore.Loaded) -> ItineraryStore.Loaded {
        guard let tripHide, tripHide.needsScoping(loaded) else { return loaded }
        let scoped = tripHide.scoped(loaded)
        var copy = loaded
        copy.trains = scoped.trains
        copy.days = scoped.days
        return copy
    }

    private func scoped(_ loaded: ItineraryStore.Loaded) -> Scope {
        // The region + ridden filter, memoised: this used to re-run over
        // every journey and rebuild every `days` bucket on every body
        // evaluation, including the ones a sheet drag causes while nothing
        // about the scope changed.
        let slice = derived.passportScope(
            trains: loaded.trains, days: loaded.days, region: region, year: statistics.selectedYear,
            groupID: statistics.selectedJourneyGroupID, dates: statistics.dateSelection,
            memberIDs: memberIDs
        )
        return Scope(
            loaded: ItineraryStore.Loaded(
                regions: region.map { [$0] } ?? Region.enabledOrdered,
                trains: slice.trains,
                days: slice.days,
                elapsed: loaded.elapsed),
            unconfirmed: slice.unconfirmed)
    }

}

import CryptoKit
import Foundation
import Observation
import os
import RailCore
import RailPresentation
import TransitCore

/// Owner of the 里程統計 numbers.
///
/// Every figure on the statistics screen comes out of `RailCore.Statistics`,
/// which is the ported reference implementation and is covered by parity
/// fixtures. Nothing is aggregated here — this type only decides *when* the
/// ported functions run, on which inputs, and what the screen is told while
/// they are running.
///
/// Three things beyond the original port live here:
///
/// - **A date scope of its own.** `app-stats.js` reads the one global
///   `selectedDate` that the date bar writes, so the web panel silently
///   follows the ride list's filter. The native app has a tab bar rather than
///   one page, and the rides workspace owns its own `selectedDate`; a
///   statistics screen that changed the ride list's filter (or was changed by
///   it) from another tab would be a filter that moves while you are not
///   looking at it. So the scope is held here and nowhere else.
/// - **Stages (§7.8 / §13.2).** Building the edge index parses the whole rail
///   network, which is seconds, not milliseconds. A bare spinner would say
///   nothing for that whole time, so the phase in flight — and the ride count
///   while rides are being matched — is published as it goes.
/// - **A cache with a fingerprint in front of it.** The web panel is rebuilt
///   when its one page re-renders; this store is asked to reload whenever
///   anything about a journey changes, because the shell's route key is the
///   whole record (see `AppShell.statisticsLoadKey`, and the reason it is
///   deliberately coarse). Renaming a journey, recolouring it or hiding it
///   from the map changes nothing a kilometre is made of, and re-answering
///   the same question is not free: it walks every vertex of every ride
///   against a 377,620-edge index, and it takes the numbers off the screen
///   and puts a progress stage in their place while it does. So ``load`` now
///   opens by fingerprinting exactly what the figures are a function of, and
///   returns having touched nothing when that has not moved. See
///   ``Fingerprint``. A rename, a company correction or any other edit to a
///   passport-only field still has to move `self.passport`, but it changes
///   nothing the mileage half reads — so when a fingerprint's difference is
///   confined to `Journey.passport`, ``load`` skips straight to regrouping
///   the passport from the entries the last full load already matched,
///   rather than re-reading the network and re-matching every ride to answer
///   a question mileage never asked. See ``reloadPassportOnly(fingerprint:trains:entries:)``.
@MainActor
@Observable
final class MileageStatisticsStore {
    enum State {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    /// §7.8 ProgressSummary: the stage in flight, how far it has got when that
    /// is knowable, and whether the reader has to wait for it.
    struct Progress: Equatable {
        enum Stage: Equatable {
            /// Reading and indexing `rail-sections*.json`.
            case readingNetwork
            /// Matching each ride's drawn geometry onto network edges.
            case matchingRides
            /// The deduped union, the service rows, the most-ridden sections.
            case aggregating
            /// Re-running the day slice after the scope changed.
            case scopingDay

            var localizationKey: String {
                switch self {
                case .readingNetwork: "ios.stats.stage.readingNetwork"
                case .matchingRides: "ios.stats.stage.matchingRides"
                case .aggregating: "ios.stats.stage.aggregating"
                case .scopingDay: "ios.stats.stage.scopingDay"
                }
            }
        }

        var stage: Stage
        var completed: Int?
        var total: Int?
        /// Nothing here blocks the rest of the app, and the screen keeps the
        /// previous answer on display while a rescope runs.
        var interactionContinues: Bool = true
    }

    private(set) var state: State = .idle
    private(set) var view: Statistics.MileageStatsView?
    private(set) var totalsByMask: [Int: Double] = [:]
    /// `idx.totals.all` — the denominator of the headline coverage figure.
    /// Zero while ``coverageDenominatorKnown`` is false: a missing length is
    /// not a finished 0% of the network.
    private(set) var totalKm: Double = 0
    /// True only after a completed index publish whose edge lengths and
    /// total are a real positive denominator.
    private(set) var coverageDenominatorKnown = false
    /// Set when the mileage view is usable but the passport pairing is not.
    private var passportFailure: String?
    private(set) var lineTotals: [(name: String, byMask: [Int: Double])] = []
    private(set) var lineOperators: [String: String] = [:]
    /// The per-journey grouping the passport's Flighty-shaped cards read —
    /// the distributions, the ranked lists, the superlatives. See
    /// ``PassportStatistics``, which is where the reasoning lives.
    ///
    /// For the selected year and region, like ``view``'s `overall` and unlike
    /// its `daily`: the day slice answers a question the reader asked in the
    /// panel header, and these cards answer the passport's own. So it is
    /// computed once per load and left alone by ``selectDate(_:)``.
    private(set) var passport: PassportStatistics?
    private(set) var progress: Progress?
    /// Changes whenever a view or passport answer is published.
    private(set) var publishGeneration = 0
    /// The dashboard's line-detail sections for one published answer. They
    /// filter, label and sort every line of the network, so the dashboard
    /// reads them once per publish rather than once per body.
    @ObservationIgnored private var lineCoverageCache: (
        generation: Int, sections: [(category: Statistics.Category, rows: [StatisticsLineCoverage.Row])])?

    /// The statistics screen's own date bucket, in the same vocabulary the
    /// date bar uses: `Dates.allDates`, `Dates.undated`, or `YYYY-MM-DD`.
    ///
    /// Deliberately not shared with `RailWorkspaceView.selectedDate`.
    private(set) var selectedDate: String = Dates.allDates

    /// Passport's time range. `nil` includes every year and undated rides.
    private(set) var selectedYear: Int?

    enum Classification: String, CaseIterable {
        case date, journeyGroup
    }

    private(set) var classification: Classification = .date
    private(set) var dateSelection = StatisticsDateSelection()
    private(set) var selectedJourneyGroupID: String?

    func selectClassification(_ mode: Classification) {
        guard mode != classification else { return }
        classification = mode
        selectedJourneyGroupID = nil
        dateSelection.clear()
        selectedDate = Dates.allDates
        invalidateScope()
    }

    func selectJourneyGroup(_ groupID: String?) {
        guard groupID != selectedJourneyGroupID || classification != .journeyGroup else { return }
        classification = .journeyGroup
        selectedJourneyGroupID = groupID
        dateSelection.clear()
        selectedDate = Dates.allDates
        invalidateScope()
    }

    func tapDate(_ date: String, availableDates: Set<String>) {
        var selection = dateSelection
        selection.tap(date, availableDates: availableDates)
        guard selection != dateSelection else { return }
        classification = .date
        selectedJourneyGroupID = nil
        dateSelection = selection
        // The day ticket remains meaningful only for a single-day scope.
        selectedDate = selection.start == selection.end
            ? selection.start ?? Dates.allDates : Dates.allDates
        invalidateScope()
    }

    func clearDates() {
        guard !dateSelection.isEmpty || selectedDate != Dates.allDates else { return }
        dateSelection.clear()
        selectedDate = Dates.allDates
        invalidateScope()
    }

    func selectYear(_ year: Int?) {
        guard year != selectedYear || !dateSelection.isEmpty || selectedDate != Dates.allDates else { return }
        selectedYear = year
        dateSelection.clear()
        selectedDate = Dates.allDates
        invalidateScope()
    }

    // SwiftUI may coalesce multiple selections back to the same values.
    // The previous work has already been cancelled, so every invalidation
    // from the picker must change the shell's load identity.
    private(set) var requestRevision = 0

    func retryLoad() {
        invalidateScope()
    }

    private func invalidateScope(requestLoad: Bool = true) {
        if requestLoad { requestRevision &+= 1 }
        cancelAll()
        context = nil
        contextFingerprint = nil
        availableDates = []
        view = nil
        passport = nil
        progress = Progress(stage: .aggregating)
        state = .loading
    }

    static func year(of train: Train) -> Int? {
        StatisticsMembership.year(of: train)
    }

    /// The date buckets the loaded rides actually occupy, in date-bar order.
    /// Used to keep a stale scope from surviving a reload.
    private(set) var availableDates: [String] = []

    private var task: Task<Void, Never>?
    private var passportTask: Task<Void, Never>?
    private var scopeTask: Task<Void, Never>?
    private var context: Context?

    deinit {
        MainActor.assumeIsolated {
            task?.cancel()
            passportTask?.cancel()
            scopeTask?.cancel()
        }
    }

    func cancelAll() {
        task?.cancel()
        passportTask?.cancel()
        scopeTask?.cancel()
        task = nil
        passportTask = nil
        scopeTask = nil
        // A cancelled request cannot satisfy a subsequent identical load.
        servedFingerprint = nil
        progress = nil
        if case .loading = state { state = .idle }
    }

    /// The fingerprint the published figures answer for, or `nil` when they
    /// answer for nothing — before the first load, and after any failure.
    ///
    /// Written when a load STARTS rather than when it finishes, so that a
    /// second call with the same inputs while the first is still matching
    /// rides joins the answer already coming instead of cancelling it and
    /// starting again. Cleared on failure so that a retry is a retry: an
    /// error is not an answer to be reused, and a screen stuck on "could not
    /// be calculated" until an unrelated edit moves the key would be the cache
    /// remembering the wrong thing.
    private var servedFingerprint: Fingerprint?

    /// The fingerprint `context` was actually built for — set only where
    /// `self.context` is set, on a load that RAN TO COMPLETION, and cleared
    /// wherever `context` is cleared.
    ///
    /// Distinct from `servedFingerprint`, which is written when a load
    /// STARTS: a passport-only reload has to pair the new `trains` against
    /// `context.entries`, and it may only do that when `context` itself was
    /// built for inputs that are still current — not merely started for them.
    /// Without this, a passport edit that arrives while a full load is still
    /// matching rides would regroup stale entries instead of joining, or
    /// waiting for, the load already in flight.
    private var contextFingerprint: Fingerprint?

    var failureMessage: String? {
        if case .failed(let message) = state { return message }
        return passportFailure
    }

    /// The ridden share of a known denominator. `nil` when the network length
    /// was never established, or when this category has no length to share.
    func coverageFraction(ridden: Double, denominator: Double) -> Double? {
        guard coverageDenominatorKnown, denominator.isFinite, denominator > 0,
              ridden.isFinite, ridden >= 0 else { return nil }
        return ridden / denominator
    }

    private static let passportNotComputable =
        "Passport statistics are not computable for these records."

    /// Prepared only for a Japanese sub-region. Date and group changes
    /// reuse the same index. Changing the source trips or rebuilding their
    /// routes invalidates it.
    private var areaIndex: JapanAreaIndex?
    @ObservationIgnored private var indexedTrains: [Train]?
    @ObservationIgnored private var indexedReload = -1

    var hasAreaIndex: Bool { areaIndex != nil }

    func areaMemberIDs(_ area: StatisticsArea?) -> Set<String>? {
        guard let area else { return nil }
        return areaIndex?.members(in: area) ?? []
    }

    func load(region: Region?, area: StatisticsArea?, trains: [Train], reload: Int) async {
        guard !Task.isCancelled else { return }
        let revision = requestRevision
        RailSignpost.jobs.mark("stats.load.request", trains.count)
        if let source = indexedTrains, !ArrayGeneration.same(source, trains) || reload != indexedReload {
            indexedTrains = nil
            areaIndex = nil
        }
        let japanArea = region == .jp ? area : nil
        if japanArea != nil, areaIndex == nil {
            invalidateScope(requestLoad: false)
            do {
                let index = try await JapanAreaIndex.build(trains: trains)
                try Task.checkCancellation()
                guard revision == requestRevision else { return }
                indexedTrains = trains
                indexedReload = reload
                areaIndex = index
            } catch {
                guard !Task.isCancelled, revision == requestRevision else { return }
                progress = nil
                state = .failed(error.localizedDescription)
                return
            }
        }
        let countries = region.map { [$0.code] } ?? Region.enabledOrdered.map(\.code)
        if let current = servedFingerprint, current.area != japanArea || current.countries != countries {
            invalidateScope(requestLoad: false)
        }
        let selection = StatisticsMembership.Selection(
            year: selectedYear, groupID: selectedJourneyGroupID, dates: dateSelection)
        let (selected, fingerprint) = await Self.prepare(
            trains: trains, region: region, area: japanArea, countries: countries, reload: reload,
            selection: selection, memberIDs: areaMemberIDs(japanArea))
        guard !Task.isCancelled, revision == requestRevision else { return }
        load(trains: selected, fingerprint: fingerprint)
    }

    private func load(trains: [Train], fingerprint: Fingerprint) {
        let countries = fingerprint.countries
        guard fingerprint != servedFingerprint else { return }
        guard !trains.isEmpty else {
            clearForEmpty(fingerprint: fingerprint)
            return
        }
        // The entries this load would produce, journey for journey, are
        // exactly the ones the last completed load already matched — nothing
        // `collectTrainStatsEntry` reads moved. Regroup those against the new
        // `trains` (so the edited fields land in the passport) instead of
        // reopening the network and rewalking every ride's geometry. `context`
        // is only ever the last COMPLETED load's context (see the `catch`
        // below, which clears it on failure), so its entries are never a
        // half-finished answer.
        if let previous = servedFingerprint, let context, let built = contextFingerprint,
            case .loaded = state,
            Self.sameMileageInputs(built, previous),
            Self.differsOnlyInPassport(previous, fingerprint)
        {
            reloadPassportOnly(
                fingerprint: fingerprint, trains: trains, entries: context.entries)
            return
        }
        servedFingerprint = fingerprint
        task?.cancel()
        passportTask?.cancel()
        scopeTask?.cancel()
        state = .loading
        progress = Progress(stage: .aggregating)
        let total = trains.count
        let country = Self.categoryCountry(for: countries)
        task = Task { [weak self] in
            guard let self else { return }
            let interval = RailSignpost.jobs.begin("stats.load")
            defer { RailSignpost.jobs.end("stats.load", interval) }
#if DEBUG
            let started = ContinuousClock.now
            let peakAtStart = Self.peakFootprintMB()
#endif
            do {
                let built = try await PackStatisticsEngine.build(countries: countries, trains: trains)
                try Task.checkCancellation()
#if DEBUG
                let matched = ContinuousClock.now
#endif
                let index = built.index
                let context = Context(
                    country: country, index: index,
                    trains: built.trains, entries: built.entries)

                // A scope that no longer names a real day cannot be answered.
                // Falling back to the combined view rather than to the first
                // remaining day keeps the reset visible: the screen says 全部
                // and reads `--`, instead of quietly reporting a day nobody
                // asked about.
                let dates = Dates.availableDates(built.trains)
                if self.selectedDate != Dates.allDates,
                    !dates.contains(self.selectedDate)
                {
                    self.selectedDate = Dates.allDates
                }
                let scope = self.selectedDate

                let result = try await Self.aggregate(context: context, selectedDate: scope)
                try Task.checkCancellation()
                let grouped = await Self.group(trains: trains, entries: built.entries)
                try Task.checkCancellation()
#if DEBUG
                let finished = ContinuousClock.now
                NSLog("[stats.timing] pack-native regions=%@ rides=%d edges=%d peakMB=%.0f->%.0f packBuild=%@ aggregate=%@ total=%@",
                    countries.joined(separator: ","), total, index.km.count,
                    peakAtStart, Self.peakFootprintMB(),
                    String(describing: started.duration(to: matched)),
                    String(describing: matched.duration(to: finished)),
                    String(describing: started.duration(to: finished)))
#endif
                guard !Task.isCancelled, self.servedFingerprint == fingerprint else { return }

                self.context = context
                self.contextFingerprint = fingerprint
                self.availableDates = dates
                self.view = result
                self.publishCoverage(of: index)
                self.lineTotals = index.lineTotByCat.pairs.map { ($0.key, $0.value) }
                self.lineOperators = Dictionary(
                    index.lineOperator.pairs.map { ($0.key, $0.value) },
                    uniquingKeysWith: { first, _ in first })
                self.passport = grouped
                self.passportFailure = grouped == nil ? Self.passportNotComputable : nil
                self.progress = nil
                self.state = .loaded
                self.publishGeneration &+= 1
                if self.selectedDate != scope { self.rescope() }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, self.servedFingerprint == fingerprint else { return }
                self.servedFingerprint = nil
                self.context = nil
                self.contextFingerprint = nil
                self.view = nil
                self.passport = nil
                self.passportFailure = nil
                self.clearCoverage()
                self.availableDates = []
                self.lineTotals = []
                self.lineOperators = [:]
                self.progress = nil
                self.state = .failed(error.localizedDescription)
            }
        }
    }

    /// Whether `a` and `b` name the same country scope and the same journeys,
    /// in the same order, with none of `id`, `trainType`, `date` or `entry`
    /// moved — everything a mileage figure reads. `Journey.passport` may
    /// differ or not; this says nothing about it.
    ///
    /// A positional comparison is enough to also confirm the two fingerprints
    /// name the same journeys in the same order: `Journey.id` is one of the
    /// fields compared at each position, so two fingerprints that pass this
    /// check were built from `trains` arrays holding the same journeys,
    /// identically ordered — which is exactly what lets
    /// ``reloadPassportOnly(fingerprint:trains:entries:)`` pair the new
    /// `trains` against the old `entries` positionally.
    private nonisolated static func sameMileageInputs(_ a: Fingerprint, _ b: Fingerprint) -> Bool {
        guard a.countries == b.countries, a.area == b.area, a.reload == b.reload,
              a.journeys.count == b.journeys.count else { return false }
        for (x, y) in zip(a.journeys, b.journeys) {
            guard x.id == y.id, x.trainType == y.trainType, x.date == y.date, x.entry == y.entry
            else { return false }
        }
        return true
    }

    /// Whether `a` and `b` differ ONLY in `Journey.passport`: ``sameMileageInputs``
    /// holds, and at least one journey's passport actually moved.
    private nonisolated static func differsOnlyInPassport(_ a: Fingerprint, _ b: Fingerprint) -> Bool {
        guard sameMileageInputs(a, b) else { return false }
        return zip(a.journeys, b.journeys).contains { $0.passport != $1.passport }
    }

    /// The cheap half of ``load``, for an edit that only moved a passport-only
    /// field.
    ///
    /// `PassportStatistics.build` is a pure function of `trains` and
    /// `entries`; `entries` is untouched by this kind of edit, so this reruns
    /// only that grouping pass, against the new `trains` so the edit actually
    /// lands, and publishes nothing else — `context`, `view`, the totals and
    /// `availableDates` all still answer for the same mileage inputs they
    /// always did.
    ///
    /// Follows ``load``'s own discipline: `servedFingerprint` is written
    /// before the work starts, so a second identical call joins this one
    /// instead of restarting it; the previous passport-only task is
    /// cancelled; and the eventual publish is guarded so a load that
    /// supersedes this one — full or passport-only — is never overwritten by
    /// a slower straggler.
    ///
    /// Deliberately touches nothing but `passport`: `state`, `progress`,
    /// `context` and `view` are left exactly as the last full load set them,
    /// because the figures they answer for are already correct for everything
    /// but the passport, so there is nothing to blank, no phase to announce,
    /// and no ownership of `context` to hand off.
    ///
    /// Runs on its own `passportTask` rather than the shared `task` so that
    /// this can never cancel a FULL load — the gate in ``load`` that calls
    /// this already guarantees no full load is in flight, but a later full
    /// load must still be able to tell the two apart and cancel only this
    /// one. `scopeTask` is left running: `context` is unchanged by this path,
    /// so a rescope already under way is still computing the right answer.
    private func reloadPassportOnly(
        fingerprint: Fingerprint, trains: [Train], entries: [Statistics.TrainEntry]
    ) {
        servedFingerprint = fingerprint
        passportTask?.cancel()
        passportTask = Task { [weak self] in
            guard let self else { return }
            let interval = RailSignpost.jobs.begin("stats.passportOnly")
            defer { RailSignpost.jobs.end("stats.passportOnly", interval) }
            let grouped = await Self.group(trains: trains, entries: entries)
            guard !Task.isCancelled, self.servedFingerprint == fingerprint else { return }
            self.passport = grouped
            self.passportFailure = grouped == nil ? Self.passportNotComputable : nil
            self.publishGeneration &+= 1
        }
    }

    /// Publish the absence of statistics without touching ``EdgeIndexCache``.
    ///
    /// Every value from the previous answer is cleared together. In
    /// particular, retaining `context` would let a later date selection
    /// aggregate the deleted journeys again, while retaining `progress` would
    /// leave the empty card claiming that a calculation was still underway.
    private func clearForEmpty(fingerprint: Fingerprint) {
        task?.cancel()
        passportTask?.cancel()
        scopeTask?.cancel()
        task = nil
        passportTask = nil
        scopeTask = nil
        servedFingerprint = fingerprint
        context = nil
        contextFingerprint = nil
        view = nil
        clearCoverage()
        lineTotals = []
        lineOperators = [:]
        passport = nil
        passportFailure = nil
        progress = nil
        availableDates = []
        state = .loaded
        publishGeneration &+= 1
    }

    /// Move the statistics screen's own date scope.
    ///
    /// Only the day slice depends on it — `overall` is computed from every
    /// entry regardless — but the whole view model is rebuilt through the same
    /// `buildMileageStatsView` the web app calls, rather than assembling a
    /// `MileageStatsView` here out of parts. Recomputing an aggregate we could
    /// have cached is cheap next to the risk of a hand-assembled view drifting
    /// from the ported one; the expensive half (reading the network, matching
    /// every ride) is what the cached `Context` skips.
    func selectDate(_ date: String) {
        guard date != selectedDate else { return }
        selectedDate = date
        rescope()
    }

    private func rescope() {
        guard let context else { return }
        // The fingerprint `context` was built for — `contextFingerprint`,
        // not `servedFingerprint`. A load that replaces `context` also
        // replaces `contextFingerprint` (see ``load``, which writes both
        // under one `self.context = context` / no intervening suspension), so
        // comparing against the fingerprint captured here — rather than
        // reusing the `context` local, which stays the OLD value for the life
        // of this task — is what stops a rescope that started before a
        // replacement load from publishing its stale answer after that load
        // finishes. `servedFingerprint` would be wrong here: a passport-only
        // reload moves it without touching `context`, and this rescope must
        // still recognise itself as owning the same, unchanged context.
        let owningFingerprint = contextFingerprint
        scopeTask?.cancel()
        let scope = selectedDate
        progress = Progress(stage: .scopingDay)
        scopeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await Self.aggregate(context: context, selectedDate: scope)
                try Task.checkCancellation()
                guard self.contextFingerprint == owningFingerprint else { return }
                self.view = result
                self.progress = nil
                self.state = .loaded
                self.publishGeneration &+= 1
            } catch is CancellationError {
                return
            } catch {
                // The day slice failed, so what is on screen is no longer the
                // answer to anything. Forgetting `servedFingerprint` is what
                // lets the next identical load actually run and recover — but
                // only if this rescope still owns the figures on screen,
                // checked against `contextFingerprint`; a rescope superseded
                // by a new load, or by a passport-only reload that replaced
                // `servedFingerprint` without touching `context`, must not
                // clear a fingerprint out from under it.
                guard self.contextFingerprint == owningFingerprint else { return }
                self.servedFingerprint = nil
                self.progress = nil
                self.passportFailure = nil
                self.clearCoverage()
                self.state = .failed(error.localizedDescription)
            }
        }
    }

#if DEBUG
    private nonisolated static func peakFootprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return -1 }
        return Double(info.ledger_phys_footprint_peak) / 1_048_576
    }
#endif

    // MARK: - the phases

    /// Whose vocabulary the category rows are named in.
    ///
    /// One region answers for itself. Several have no single answer, and the
    /// catalog's own default is the one that fits: `Statistics.categories`
    /// falls through to the FULL list — 新幹線, 在來線, JR, 地下鐵, 私鐵, 路面
    /// 電車 — which is exactly the union an all-regions panel has to be able
    /// to show. Naming it after any one of the five would hide the rows the
    /// other four need.
    private nonisolated static func categoryCountry(for countries: [String]) -> String {
        countries.count == 1 ? countries[0] : Region.jp.code
    }

    // MARK: - what the numbers are a function of

    /// Every input the published figures depend on, and nothing else.
    ///
    /// The shell cannot key this load precisely — it holds whole `Train`
    /// records and has no opinion on which of their forty fields a kilometre
    /// is made of — so the decision is made here, where that IS known. What a
    /// figure on this screen depends on is:
    ///
    ///   - the region scope, because it picks the edge index every distance is
    ///     measured against and the vocabulary the category rows are named in;
    ///   - per journey, in order: the id, the service description that groups
    ///     the 種別 rows, the normalised date bucket the day slice compares
    ///     against, ``entryDigest(train:)`` — geometry, endpoints, ridden
    ///     stops, and the ride date `collectTrainStatsEntry` reads — and
    ///     ``passportDigest(train:)``,
    ///     which covers everything ``PassportStatistics/build(trains:entries:)``
    ///     reads off the record directly that is not already one of the first
    ///     three. ``passport`` is grouped from the same matched entries this
    ///     load produces, so a load is still the one place both screens'
    ///     numbers come from — see ``Fingerprint``'s own note on why the
    ///     operator is in scope here even though no *mileage* figure reads it.
    ///
    /// **In order**, and that is not incidental: the deduped union walks the
    /// ridden set in insertion order, so two stores with the same journeys
    /// listed differently are not guaranteed the same last bit of a total.
    /// `StatisticsParityTests.orderOfTheRiddenSet` is the test that says so.
    ///
    /// Everything a journey carries that is NOT here — colour, visibility,
    /// notes, the ride's own region tag, the route policy — changes no figure
    /// on this screen, which is exactly why the fingerprint is a listing
    /// rather than a hash of the record.
    ///
    /// The operator is the one exception noted above: it moves nothing this
    /// struct computes itself, but it moves ``PassportStatistics/operators``,
    /// which is grouped from the same journeys this load matches. So is every
    /// field ``passportDigest(train:)`` reads — see there for the list — and
    /// each is covered by `Journey.passport` below, not by pretending the
    /// passport screen reads a strict subset of what this one does.
    struct Fingerprint: Equatable, Sendable {
        let countries: [String]
        let area: StatisticsArea?
        let reload: Int
        let journeys: [Journey]

        struct Journey: Equatable, Sendable {
            let id: String
            let trainType: String?
            /// `Dates.trainDate` — the bucket, not the raw field.
            let date: String
            /// ``entryDigest(train:)``.
            let entry: Int
            /// ``passportDigest(train:)``. Split out from the other four
            /// fields rather than folded into one of them, so that an edit
            /// which moves ONLY this one — a rename, a company correction, a
            /// stop name or code — can be told apart from an edit that also
            /// moves mileage. ``differsOnlyInPassport(_:_:)`` is what looks
            /// for exactly that difference, and ``reloadPassportOnly`` is
            /// what a positive answer skips straight to.
            let passport: Int
        }
    }

    @concurrent private static func prepare(
        trains: [Train], region: Region?, area: StatisticsArea?, countries: [String], reload: Int,
        selection: StatisticsMembership.Selection, memberIDs: Set<String>?
    ) async -> ([Train], Fingerprint) {
        let selected = StatisticsMembership.slice(
            trains: trains, regionCode: region?.code, rule: Region.scopeRule,
            selection: selection, memberIDs: memberIDs).trains
        let interval = RailSignpost.jobs.begin("stats.fingerprint")
        defer { RailSignpost.jobs.end("stats.fingerprint", interval) }
        return (selected, Fingerprint(
            countries: countries,
            area: area, reload: reload,
            journeys: selected.map { train in
                Fingerprint.Journey(
                    id: train.id,
                    trainType: train.trainType,
                    // Explicit normalized bucket, not the raw `date` field.
                    // `trainDate` reads that field, then the eight digits
                    // spelled in the id, then `undated`. It does not read stops.
                    date: Dates.trainDate(train),
                    entry: entryDigest(train: train),
                    passport: passportDigest(train: train))
            }))
    }

    /// Everything ``PassportStatistics/build(trains:entries:)`` reads off one
    /// `Train` directly that is not already covered by `Journey.trainType`,
    /// `Journey.date` (the bucket) or ``entryDigest(train:)`` (the stop
    /// fields `effectivelyRiddenStopIndexes` and `trainRideMinutes` read).
    ///
    /// That leaves: the raw `date` string — `Statistics.trainRideMinutes(_:clock:)`
    /// reads the record's own field, not the normalised bucket, so two
    /// journeys sharing a bucket but not a timestamp can still owe different
    /// minutes; `number`, which `JourneyTitle.compact` reads together with
    /// `trainType`; `company`, which groups ``PassportStatistics/operators``;
    /// `region`, plus each stop's `n02StationCode` and each route section's
    /// endpoint codes, which is everything `RegionScopeRule.matched` (via
    /// `Region.resolved`) reads to decide a journey's region — and each stop's
    /// `name`, which is what a station or route row is keyed and named on.
    ///
    /// This is deliberately a flat listing rather than a hash of the whole
    /// `Train`, for the same reason ``entryDigest(train:)`` is: a hash of
    /// everything would also change on a colour, a note or a visibility flag,
    /// which is exactly the re-walk this fingerprint exists to skip.
    private nonisolated static func passportDigest(train: Train) -> Int {
        var hasher = Hasher()
        hasher.combine(train.date)
        hasher.combine(train.number)
        hasher.combine(train.company)
        hasher.combine(train.region)
        for stop in train.stops {
            hasher.combine(stop.name)
            hasher.combine(stop.n02StationCode)
        }
        for section in train.routeSections ?? [] {
            hasher.combine(section.fromN02StationCode)
            hasher.combine(section.toN02StationCode)
        }
        return hasher.finalize()
    }

    /// Cache mileage against the same route inputs as the pack compiler.
    /// Timetable edits also affect the displayed ride duration.
    nonisolated static func entryDigest(train: Train) -> Int {
        var hasher = Hasher()
        hasher.combine(train.requiresRouteConfirmation)
        if !train.requiresRouteConfirmation {
            hasher.combine(RiddenRouteStore.PackInput(train: train, country: RouteScope(train).code).fingerprint)
        }
        for stop in train.stops {
            hasher.combine(stop.arrival)
            hasher.combine(stop.departure)
            hasher.combine(stop.actualArrival)
            hasher.combine(stop.actualDeparture)
            hasher.combine(stop.stopType)
            hasher.combine(stop.rideSegment)
        }
        // The walk keeps an edge only when it is in service on this date.
        hasher.combine(Dates.trainDate(train))
        return hasher.finalize()
    }

    private nonisolated static func aggregate(
        context: Context, selectedDate: String
    ) async throws -> Statistics.MileageStatsView {
        let interval = RailSignpost.jobs.begin("stats.aggregate")
        defer { RailSignpost.jobs.end("stats.aggregate", interval) }
        try Task.checkCancellation()
        // `dateLabel` is the identity: the label is a translation, so the day
        // bucket travels to the screen unresolved and `Dates.dateLabelKey` is
        // read there. That is exactly why the port made it a parameter.
        return Statistics.buildMileageStatsView(
            index: context.index, trains: context.trains, entries: context.entries,
            country: context.country, selectedDate: selectedDate,
            // The bucket `Dates.trainDate` already stored on the fingerprint.
            // Reading `Train.date` here would skip id inference and invalid
            // dates, and would not be the day the mileage walk used.
            trainDate: { Dates.trainDate($0) },
            dateLabel: { $0 },
            // The passport's and share card's clock, so all three read one rule.
            clock: { $0.journeyClock })
    }

    /// The passport's per-journey grouping, off the main actor.
    ///
    /// `async` for that reason alone — nothing in it awaits. A `nonisolated`
    /// async function runs on the generic executor, which is what keeps a pass
    /// over every stop of every journey out of the frame the panel is drawing.
    private nonisolated static func group(
        trains: [Train], entries: [Statistics.TrainEntry]
    ) async -> PassportStatistics? {
        let interval = RailSignpost.jobs.begin("stats.group")
        defer { RailSignpost.jobs.end("stats.group", interval) }
        return PassportStatistics.build(trains: trains, entries: entries)
    }

    private func publishCoverage(of index: Statistics.EdgeIndex) {
        let known = !index.km.isEmpty && index.totalKm.isFinite && index.totalKm > 0
        coverageDenominatorKnown = known
        totalKm = known ? index.totalKm : 0
        totalsByMask = known ? index.totalsByMask : [:]
    }

    private func clearCoverage() {
        coverageDenominatorKnown = false
        totalKm = 0
        totalsByMask = [:]
    }

    private struct Context: Sendable {
        let country: String
        let index: Statistics.EdgeIndex
        let trains: [Train]
        let entries: [Statistics.TrainEntry]
    }


}

extension MileageStatisticsStore {
    func recordTicketContent(
        trains: [Train], localization: AppLocalization
    ) -> (displays: [TicketDisplay], fields: [TicketField], span: String?,
          pending: Bool, allPending: Bool)? {
        guard let stats = view?.overall else { return nil }
        let total = totalKm
        // The headline distance and the coverage fraction are two different
        // numbers and always were — see ``Statistics/MileageStats/networkKm``.
        // 総乗車距離 is every kilometre the reader rode; the percentage below
        // it is a fraction of the classified network, and the distance that
        // reached none of it cannot raise the share of it said to be covered.
        let coverageReading = coverageReading(ridden: stats.networkKm, denominator: total, localization: localization)
        let pending = trains.contains(where: \.requiresRouteConfirmation)
        let allPending = !trains.isEmpty && trains.allSatisfy(\.requiresRouteConfirmation)
        let distance = allPending ? localization.text("ios.routeGuide.unknownDistance")
            : StatisticsFormat.km(stats.riddenAll)
        let rides = trains.count.formatted()
        let stopCount = trains.reduce(0) { $0 + $1.stops.count }
        let stops = stopCount.formatted()
        let coverage = coverageReading.text
        // Count the same recorded operators as Rankings and the share sheet.
        // A shared physical track can be owned by a different company.
        let operatorCount = passport?.operators.count ?? riddenOperatorCount(stats)
        let operators = operatorCount.formatted()
        let ridesUnit = localization.text("ios.ticket.unit.rides")
        let stopsUnit = localization.text("ios.ticket.unit.stops")
        let operatorsUnit = localization.text("ios.ticket.unit.operators")
        let displays: [TicketDisplay] = [
            .figure(
                label: pending ? localization.text("ios.routeGuide.confirmedDistance")
                    : localization.text("ios.ticket.label.distance"),
                value: distance,
                unit: allPending ? "" : "KM",
                spoken: allPending ? distance : "\(distance) km",
                magnitude: allPending ? nil : stats.riddenAll),
            StatisticsFormat.ticketRideTime(stats.rideMinutes, localization: localization),
        ]
        let fields: [TicketField] = [
            TicketField(
                label: localization.text("ios.ticket.label.rides"),
                value: rides,
                unit: ridesUnit,
                spoken: StatisticsFormat.ticketSpoken(rides, ridesUnit), magnitude: Double(trains.count)),
            TicketField(
                label: localization.text("ios.stops", fallback: "Stops"),
                value: stops,
                unit: stopsUnit,
                spoken: StatisticsFormat.ticketSpoken(stops, stopsUnit), magnitude: Double(stopCount)),
            TicketField(
                label: localization.text("ios.ticket.label.coverage"),
                value: allPending ? distance : coverage,
                unit: allPending || !coverageReading.known
                    ? "" : localization.text("ios.ticket.unit.percent"),
                spoken: allPending ? distance : coverageReading.spoken,
                magnitude: allPending || !coverageReading.known ? nil : coverageReading.fraction),
            TicketField(
                label: localization.text("ios.stats.operatorsLabel"),
                value: operators,
                unit: operatorsUnit,
                spoken: StatisticsFormat.ticketSpoken(operators, operatorsUnit), magnitude: Double(operatorCount)),
        ]
        return (displays, fields, StatisticsFormat.issuedSpan(trains: trains, localization: localization),
                pending, allPending)
    }

    /// The line-detail rows of each category, for the published ``view``.
    /// ``lineTotals`` and ``view`` change only together with
    /// ``publishGeneration``, so the generation is the whole key.
    func lineCoverage(_ view: Statistics.MileageStatsView)
        -> [(category: Statistics.Category, rows: [StatisticsLineCoverage.Row])] {
        if let cached = lineCoverageCache, cached.generation == publishGeneration { return cached.sections }
        let sections = view.categories.compactMap { category -> (category: Statistics.Category, rows: [StatisticsLineCoverage.Row])? in
            let rows = StatisticsLineCoverage.rows(
                mask: category.mask, totals: lineTotals,
                operators: lineOperators, ridden: view.overall.lineRidByCat)
            return rows.isEmpty ? nil : (category, rows)
        }
        lineCoverageCache = (publishGeneration, sections)
        return sections
    }

    private func riddenOperatorCount(_ stats: Statistics.MileageStats) -> Int {
        var operators: Set<String> = []
        for (name, byMask) in stats.lineRidByCat.pairs {
            guard byMask.values.contains(where: { $0 > 0 }) else { continue }
            let operatorName = lineOperators[name] ?? ""
            if !operatorName.isEmpty { operators.insert(operatorName) }
        }
        return operators.count
    }


    func coverageReading(ridden: Double, denominator: Double,
                         localization: AppLocalization) -> StatisticsFormat.CoverageReading {
        StatisticsFormat.coverageReading(
            ridden: ridden, denominator: denominator,
            fraction: coverageFraction(ridden: ridden, denominator: denominator), localization: localization)
    }
}

/// Pure pack-native statistics engine over `TRPK v2.2` + `UserTripTileStore`
/// (`JUTP1`). Computes exact centimeter interval unions per physical section
/// directly from `CompiledTrip.refs` — zero legacy JSON files, zero
/// `EdgeIndexCache`, zero polyline sampling, zero geometric re-matching.
private enum PackStatisticsEngine {
    struct Output: Sendable {
        let index: Statistics.EdgeIndex
        let trains: [Train]
        let entries: [Statistics.TrainEntry]
    }

    private struct LineMeta: Sendable {
        let name: String
        let operatorName: String
        let mask: Int
    }

    private struct PackCatalog: Sendable {
        let country: String
        let name: String
        let entry: RailPackStore.Entry
        var pack: TripPack { entry.pack }
        var version: String { entry.version }
        let lineMetaByInt: [Int32: LineMeta]
        let primaryLineBySec: [Int32: Int32]
        let totalKm: Double
        let totalsByMask: [Int: Double]
        let lineTotByCat: Statistics.OrderedDictionary<String, [Int: Double]>
        let lineOperator: Statistics.OrderedDictionary<String, String>
    }

    private static let cacheLock = OSAllocatedUnfairLock<[String: PackCatalog]>(initialState: [:])

    private static let jpMetroOperators: Set<String> = [
        "東京地下鉄", "大阪市高速電気軌道", "東京都",
        "札幌市", "仙台市", "横浜市", "名古屋市", "京都市", "神戸市", "福岡市",
    ]
    private static let jpTramOperators: Set<String> = [
        "函館市", "阪堺電気軌道", "岡山電気軌道", "広島電鉄", "とさでん交通",
        "長崎電気軌道", "熊本市", "鹿児島市", "万葉線", "宇都宮ライトレール",
        "筑豊電気鉄道", "京福電気鉄道",
    ]

    private static func classifyMask(country: String, op: String, lineName: String) -> Int {
        switch country {
        case "tw":
            if lineName.contains("高鐵") || op.contains("高鐵") || op.contains("高速鐵路") { return Statistics.maskHSR }
            if lineName.contains("輕軌") { return Statistics.maskTRAM }
            if op.contains("林業") || lineName.contains("阿里山") { return Statistics.maskPRIV }
            if op.contains("捷運") || lineName.contains("捷運") { return Statistics.maskMETRO }
            return Statistics.maskCONV
        case "hk":
            if op == "香港電車" { return Statistics.maskPRIV }
            return lineName.hasPrefix("輕鐵") ? Statistics.maskTRAM : Statistics.maskMETRO
        case "mo":
            return Statistics.maskMETRO
        default: // jp
            var mask = 0
            let isHSR = lineName.contains("新幹線")
            if isHSR { mask |= Statistics.maskHSR } else { mask |= Statistics.maskCONV }
            let isJR = isHSR || op.contains("旅客鉄道") || op.hasPrefix("JR")
            if isJR { mask |= Statistics.maskJR }
            let isArakawaTram = op == "東京都" && (lineName.contains("荒川") || lineName.contains("都電") || lineName.contains("トラム"))
            let isSapporoTram = op == "札幌市" && (lineName.contains("市電") || lineName.contains("一条") || lineName.contains("山鼻") || lineName.contains("都心"))
            let isMetro = jpMetroOperators.contains(op) && !isArakawaTram && !isSapporoTram
            if isMetro { mask |= Statistics.maskMETRO }
            let isTram = isArakawaTram || isSapporoTram || jpTramOperators.contains(op)
                || lineName.contains("軌道") || lineName.contains("市電") || lineName.contains("路面")
                || (op == "東急電鉄" && lineName.contains("世田谷"))
                || (op == "伊予鉄道" && !lineName.contains("高浜") && !lineName.contains("横河原") && !lineName.contains("郡中"))
                || (op == "富山地方鉄道" && (lineName.contains("市内") || lineName.contains("富山港")))
            if isTram && !isMetro { mask |= Statistics.maskTRAM }
            if !isJR && !isMetro && !isTram { mask |= Statistics.maskPRIV }
            return mask
        }
    }

    private static func catalog(for country: String) -> PackCatalog? {
        guard let name = RailPackStore.stem(for: country) else { return nil }
        return cacheLock.withLock { (cache) -> PackCatalog? in
            if let existing = cache[country] { return existing }
            guard let entry = RailPackStore.shared.entry(for: country) else { return nil }
            let pack = entry.pack

            var lineMetaByInt: [Int32: LineMeta] = [:]
            for (lineID, lineInt) in pack.allLineIDs() where lineMetaByInt[lineInt] == nil {
                let parts = PackTextSimilarity.parseLineKey(lineID)
                let op = parts.operatorToken
                let nm = parts.name.isEmpty ? lineID : parts.name
                let mask = classifyMask(country: country, op: op, lineName: nm)
                lineMetaByInt[lineInt] = LineMeta(name: nm, operatorName: op, mask: mask)
            }

            // Map every physical section slot to its primary lineInt AND collect
            // all interval-chain spans across the entire network (`secMeta` only
            // carries aligned geometry for a subset of slots, while `ICH1`
            // interval chains cover every physical track section in the region).
            var primaryLineBySec: [Int32: Int32] = [:]
            var spansBySec: [Int32: [(Int32, Int32)]] = [:]
            primaryLineBySec.reserveCapacity(pack.nSecSlots)
            spansBySec.reserveCapacity(pack.nSecSlots)
            for code in pack.allIntervalChainCodes() {
                for piece in pack.intervalChain(forCode: code) {
                    if primaryLineBySec[piece.slot] == nil, piece.line >= 0 {
                        primaryLineBySec[piece.slot] = piece.line
                    }
                    let lo = min(piece.startCm, piece.endCm)
                    let hi = max(piece.startCm, piece.endCm)
                    if hi > lo {
                        spansBySec[piece.slot, default: []].append((lo, hi))
                    }
                }
            }

            func unionLengthCm(_ spans: [(Int32, Int32)]) -> Int64 {
                guard !spans.isEmpty else { return 0 }
                let sorted = spans.sorted { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }
                var total: Int64 = 0
                var curLo = sorted[0].0
                var curHi = sorted[0].1
                for (lo, hi) in sorted.dropFirst() {
                    if lo <= curHi {
                        if hi > curHi { curHi = hi }
                    } else {
                        total += Int64(curHi - curLo)
                        curLo = lo
                        curHi = hi
                    }
                }
                total += Int64(curHi - curLo)
                return total
            }

            // Build network coverage denominators once from physical section lengths.
            let cats = Statistics.categories(country: country)
            var totalKm = 0.0
            var totalsByMask: [Int: Double] = [:]
            for c in cats { totalsByMask[c.mask] = 0 }
            var lineTotByCat = Statistics.OrderedDictionary<String, [Int: Double]>()
            var lineOpKm: [String: [String: Double]] = [:]

            var allSlots = Set<Int32>(spansBySec.keys)
            for sec in 0..<pack.nSecSlots {
                let slot = Int32(sec)
                if pack.sectionLengthCm(slot) > 0 { allSlots.insert(slot) }
            }

            for slot in allSlots {
                let metaCm = Int64(max(0, pack.sectionLengthCm(slot)))
                let chainCm = spansBySec[slot].map(unionLengthCm) ?? 0
                let lenCm = max(metaCm, chainCm)
                guard lenCm > 0 else { continue }
                let km = Double(lenCm) / 100_000.0
                totalKm += km
                let meta = primaryLineBySec[slot].flatMap { lineMetaByInt[$0] }
                let mask = meta?.mask ?? Statistics.maskCONV
                for c in cats where (mask & c.mask) != 0 {
                    totalsByMask[c.mask, default: 0] += km
                }
                if let meta, !meta.name.isEmpty {
                    var row = lineTotByCat[meta.name] ?? [:]
                    for c in cats where (mask & c.mask) != 0 {
                        row[c.mask, default: 0] += km
                    }
                    lineTotByCat[meta.name] = row
                    if !meta.operatorName.isEmpty {
                        lineOpKm[meta.name, default: [:]][meta.operatorName, default: 0] += km
                    }
                }
            }

            var lineOperator = Statistics.OrderedDictionary<String, String>()
            for (lineName, ops) in lineOpKm {
                if let best = ops.max(by: { $0.value < $1.value }) {
                    lineOperator[lineName] = best.key
                }
            }

            let created = PackCatalog(
                country: country, name: name, entry: entry,
                lineMetaByInt: lineMetaByInt, primaryLineBySec: primaryLineBySec,
                totalKm: totalKm, totalsByMask: totalsByMask,
                lineTotByCat: lineTotByCat, lineOperator: lineOperator)
            cache[country] = created
            return created
        }
    }

    private static func solve(train: Train, country: String, catalog: PackCatalog) -> CompiledTripOutcome {
        catalog.entry.compile(train: train)
    }

    private struct SecKey: Hashable {
        let country: String
        let sec: Int32
    }

    @concurrent static func build(countries: [String], trains: [Train]) async throws -> Output {
        try Task.checkCancellation()
        let activeCountries = countries.filter { RailPackStore.stem(for: $0) != nil }
        let catalogs: [String: PackCatalog] = Dictionary(
            uniqueKeysWithValues: activeCountries.compactMap { c in catalog(for: c).map { (c, $0) } })

        // Merge network denominators across the scoped countries.
        var totalKm = 0.0
        var totalsByMask: [Int: Double] = [:]
        var lineTotByCat = Statistics.OrderedDictionary<String, [Int: Double]>()
        var lineOperator = Statistics.OrderedDictionary<String, String>()
        for country in activeCountries {
            guard let cat = catalogs[country] else { continue }
            totalKm += cat.totalKm
            for (m, v) in cat.totalsByMask { totalsByMask[m, default: 0] += v }
            for (name, byCat) in cat.lineTotByCat.pairs {
                var merged = lineTotByCat[name] ?? [:]
                for (m, v) in byCat { merged[m, default: 0] += v }
                lineTotByCat[name] = merged
            }
            for (name, op) in cat.lineOperator.pairs where lineOperator[name] == nil {
                lineOperator[name] = op
            }
        }

        // Read in-memory snapshot from UserTripTileStore (0 redundant disk scans).
        let store = UserTripTileStore.shared
        let persisted = store.snapshot()
        var newlySolved: [UserTripTileStore.BatchEntry] = []

        enum ResolvedTrain {
            case pending
            case emptyKnown
            case failed
            case compiled(country: String, trip: CompiledTrip)
        }

        var resolved: [ResolvedTrain] = []
        resolved.reserveCapacity(trains.count)

        // Collect all centimeter cut-points per (country, sec) for exact interval union.
        var cutPointsBySec: [SecKey: Set<Int32>] = [:]

        for train in trains {
            try Task.checkCancellation()
            if train.requiresRouteConfirmation {
                resolved.append(.pending)
                continue
            }
            let hasRidden = (0..<max(0, train.stops.count - 1)).contains {
                Statistics.isRideSegment(train.stops, segmentIndex: $0)
            }
            guard hasRidden else {
                resolved.append(.emptyKnown)
                continue
            }
            let country = RouteScope(train).code
            guard let cat = catalogs[country] else {
                resolved.append(.failed)
                continue
            }
            let packInput = RiddenRouteStore.PackInput(train: train, country: country)
            let fingerprint = cat.entry.packFingerprint(trainFingerprint: packInput.fingerprint)

            let outcome: CompiledTripOutcome
            if let rec = persisted[train.id], rec.fingerprint == fingerprint {
                switch rec.kind {
                case .trip:
                    if let t = rec.trip { outcome = .trip(t) }
                    else { outcome = .diagnostic(CompiledTripDiagnostic(trainID: train.id, reason: "empty")) }
                case .diagnostic:
                    outcome = .diagnostic(CompiledTripDiagnostic(trainID: train.id, reason: rec.reason ?? ""))
                case .tombstone:
                    outcome = solve(train: train, country: country, catalog: cat)
                }
            } else {
                outcome = solve(train: train, country: country, catalog: cat)
                newlySolved.append(cat.entry.batchEntry(
                    trainID: train.id, fingerprint: fingerprint, outcome: outcome))
            }

            switch outcome {
            case .diagnostic:
                resolved.append(.failed)
            case .trip(let trip):
                resolved.append(.compiled(country: country, trip: trip))
                for rf in trip.refs {
                    let lo = min(rf.startCm, rf.endCm)
                    let hi = max(rf.startCm, rf.endCm)
                    guard lo >= 0, hi > lo else { continue }
                    let key = SecKey(country: country, sec: rf.sec)
                    cutPointsBySec[key, default: []].insert(lo)
                    cutPointsBySec[key, default: []].insert(hi)
                }
            }
        }

        try Task.checkCancellation()
        if !newlySolved.isEmpty {
            _ = try? store.appendBatch(newlySolved, skipUnchanged: true) { !Task.isCancelled }
        }

        // Build elementary atomic sub-interval edges so `Statistics.aggregateMileageStats`
        // computes the exact centimeter union with zero double-counting or quantization error.
        var kmArr: [Double] = []
        var maskArr: [Int] = []
        var lineNameArr: [String] = []
        var lineMaskArr: [Int] = []
        var secSubIntervals: [SecKey: (cuts: [Int32], baseEdge: Int)] = [:]
        secSubIntervals.reserveCapacity(cutPointsBySec.count)

        for (key, cutsSet) in cutPointsBySec {
            try Task.checkCancellation()
            let cuts = cutsSet.sorted()
            guard cuts.count >= 2 else { continue }
            let cat = catalogs[key.country]
            // A shared section must belong to the same line in the numerator and
            // denominator. The first train's service can change with trip order
            // and filters, while the pack's physical section owner is stable.
            let lineInt = cat?.primaryLineBySec[key.sec]
            let meta = lineInt.flatMap { cat?.lineMetaByInt[$0] }
            let mask = meta?.mask ?? Statistics.maskCONV
            let name = meta?.name ?? ""
            let baseEdge = kmArr.count
            secSubIntervals[key] = (cuts: cuts, baseEdge: baseEdge)
            for i in 0..<(cuts.count - 1) {
                let cm = cuts[i + 1] - cuts[i]
                kmArr.append(Double(cm) / 100_000.0)
                maskArr.append(mask)
                lineNameArr.append(name)
                lineMaskArr.append(mask)
            }
        }

        let index = Statistics.EdgeIndex(
            map: [:], km: kmArr, mask: maskArr,
            lineName: lineNameArr, lineMask: lineMaskArr,
            totalKm: totalKm, totalsByMask: totalsByMask,
            lineTotByCat: lineTotByCat, lineOperator: lineOperator)

        // Emit one Statistics.TrainEntry per train directly from its compiled refs.
        var entries: [Statistics.TrainEntry] = []
        entries.reserveCapacity(trains.count)

        for (idx, item) in resolved.enumerated() {
            try Task.checkCancellation()
            let train = trains[idx]
            switch item {
            case .pending:
                entries.append(Statistics.TrainEntry(distanceIsKnown: false))
            case .emptyKnown:
                entries.append(Statistics.TrainEntry(distanceIsKnown: true))
            case .failed:
                entries.append(Statistics.TrainEntry(distanceIsKnown: false))
            case .compiled(let country, let trip):
                var edgeIDs: [Int] = []
                edgeIDs.reserveCapacity(trip.refs.count * 2)
                var tripKm = 0.0
                var bucketMask = 0
                for rf in trip.refs {
                    let lo = min(rf.startCm, rf.endCm)
                    let hi = max(rf.startCm, rf.endCm)
                    guard lo >= 0, hi > lo else { continue }
                    let key = SecKey(country: country, sec: rf.sec)
                    guard let sub = secSubIntervals[key] else { continue }
                    // Binary search first cut >= lo
                    var l = 0, r = sub.cuts.count - 1
                    while l < r {
                        let mid = (l + r) >> 1
                        if sub.cuts[mid] < lo { l = mid + 1 } else { r = mid }
                    }
                    var ci = l
                    while ci + 1 < sub.cuts.count && sub.cuts[ci + 1] <= hi {
                        let edgeID = sub.baseEdge + ci
                        edgeIDs.append(edgeID)
                        bucketMask |= maskArr[edgeID]
                        ci += 1
                    }
                    tripKm += Double(hi - lo) / 100_000.0
                }
                let riddenStops = Statistics.effectivelyRiddenStopIndexes(train.stops)
                let fromName = riddenStops.first.map { train.stops[$0].name } ?? ""
                let toName = riddenStops.last.map { train.stops[$0].name } ?? ""
                let sections: [Statistics.RiddenSection] = (!fromName.isEmpty && !toName.isEmpty && tripKm > 0)
                    ? [Statistics.RiddenSection(
                        from: fromName, to: toName, km: tripKm,
                        bucket: bucketMask == 0 ? Statistics.maskCONV : bucketMask,
                        edgeIds: Array(Set(edgeIDs)).sorted())]
                    : []
                let known = trip.gaps.isEmpty
                entries.append(Statistics.TrainEntry(
                    edges: edgeIDs, spans: [], km: tripKm, segments: sections,
                    distanceIsKnown: known, partialDistanceIsProven: !known && !edgeIDs.isEmpty))
            }
        }

        return Output(index: index, trains: trains, entries: entries)
    }
}

import Foundation
import Observation
import RailCore
import RailPresentation

@MainActor
@Observable
final class JourneySearch {
    struct Request: Equatable {
        let days: [ItineraryStore.Loaded.Day]
        /// The other list's journeys (History for Upcoming and back), so an
        /// empty result can say whether that list has the match. Empty on Stats.
        var otherDays: [ItineraryStore.Loaded.Day] = []
        let date: String
        let query: String
        let naming: StationNamingGeneration
        /// Only the search tab shows the frequent-station chips.
        var wantsFrequent = false

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.date == rhs.date && lhs.query == rhs.query && lhs.naming == rhs.naming
                && lhs.wantsFrequent == rhs.wantsFrequent
                && ArrayGeneration.same(lhs.days, rhs.days)
                && ArrayGeneration.same(lhs.otherDays, rhs.otherDays)
        }
    }

    private(set) var completed: Request?
    private(set) var days: [ItineraryStore.Loaded.Day] = []
    /// "Did you mean …?" when the completed query matched no journey: up to
    /// three of the closest station/train/type spellings in the searched
    /// journeys (shared search engine). Empty otherwise.
    private(set) var corrections: [SearchCorrection] = []
    /// What the typed text completes to: the top matching name in the journeys.
    private(set) var completion: String?
    /// Empty box: the stations these journeys name most often.
    private(set) var frequentNames: [String] = []
    /// The completed query matched nothing here but does match a journey in
    /// ``Request/otherDays``. Answered by the same worker as the search, so
    /// the list's empty state never scans journeys on the main thread.
    private(set) var otherListHasMatch = false
    @ObservationIgnored private var vocabulary: SearchIndex?
    /// Vocabularies of single-date scopes, built on first no-match and dropped when the trips change.
    @ObservationIgnored private var dateVocabularies: [String: SearchIndex] = [:]
    /// The day arrays the name snapshot covers. Upcoming and History swap
    /// places when the list changes, so either order reuses the snapshot.
    @ObservationIgnored private var sources: [[ItineraryStore.Loaded.Day]] = []
    /// The list ``vocabulary`` and ``dateVocabularies`` were built from.
    @ObservationIgnored private var vocabularySource: [ItineraryStore.Loaded.Day] = []
    @ObservationIgnored private var naming: StationNamingGeneration?
    @ObservationIgnored private var names: [String: [String]] = [:]

    private func snapshotCovers(_ days: [ItineraryStore.Loaded.Day]) -> Bool {
        sources.contains { ArrayGeneration.same($0, days) }
    }

    func search(_ request: Request, alsoNamed: (Train) -> [String]) async {
        guard request != completed else { return }
        guard !request.query.isEmpty else {
            var frequent: [String] = []
            if request.wantsFrequent {
                let trains = request.days.flatMap(\.trains)
                frequent = await Task.detached(priority: .userInitiated) {
                    JourneySearchMatcher.frequentStationNames(in: trains)
                }.value
            }
            guard !Task.isCancelled else { return }
            days = []; corrections = []; completion = nil; frequentNames = frequent
            otherListHasMatch = false; completed = request
            return
        }
        do {
            try await Task.sleep(for: .milliseconds(150))
            // Localization is UI-owned. Snapshot its inexpensive lookups
            // once per store/language generation, never once per keystroke.
            if naming != request.naming || !snapshotCovers(request.days) || !snapshotCovers(request.otherDays) {
                RailSignpost.ui.mark("derived.journeySearch", request.days.count + request.otherDays.count)
                var snapshot: [String: [String]] = [:]
                for day in request.days + request.otherDays {
                    try Task.checkCancellation()
                    for train in day.trains { snapshot[train.id] = alsoNamed(train) }
                    await Task.yield()
                }
                try Task.checkCancellation()
                sources = [request.days, request.otherDays]; naming = request.naming; names = snapshot
                vocabulary = nil
                dateVocabularies = [:]
            }
            if vocabulary == nil || !ArrayGeneration.same(vocabularySource, request.days) {
                let trains = request.days.flatMap(\.trains)
                let spellings = names
                vocabulary = await Task.detached(priority: .userInitiated) {
                    JourneySearchMatcher.vocabulary(of: trains, alsoNamed: { spellings[$0.id] ?? [] })
                }.value
                vocabularySource = request.days
                dateVocabularies = [:]
                try Task.checkCancellation()
            }
            let names = names
            let source = request.days
            let other = request.otherDays
            let date = request.date
            let query = request.query
            let vocabulary = vocabulary
            let cachedForDate = dateVocabularies[date]
            let worker = Task.detached(priority: .userInitiated) {
                var result: [ItineraryStore.Loaded.Day] = []
                for day in source where date == Dates.allDates || day.date == date {
                    var trains: [Train] = []
                    for train in day.trains {
                        try Task.checkCancellation()
                        if JourneySearchMatcher.matches(train, query: query, alsoNamed: { names[$0.id] ?? [] }) {
                            trains.append(train)
                        }
                    }
                    if !trains.isEmpty { result.append(.init(date: day.date, trains: trains)) }
                }
                let completion = vocabulary?.query(
                    query, scope: .terms, context: SearchContext(regionCode: "", limit: 1)).completion
                guard result.isEmpty else {
                    return (result, [SearchCorrection](), completion, nil as SearchIndex?, false)
                }
                // Every date of the other list, as the empty state offers the
                // whole list rather than the selected day.
                var otherHasMatch = false
                for day in other where !otherHasMatch {
                    try Task.checkCancellation()
                    otherHasMatch = day.trains.contains {
                        JourneySearchMatcher.matches($0, query: query, alsoNamed: { names[$0.id] ?? [] })
                    }
                }
                // Nothing matched: offer the closest spelling (typos are not matched per journey).
                let searched = source.filter { date == Dates.allDates || $0.date == date }.flatMap(\.trains)
                try Task.checkCancellation()
                // One vocabulary per date scope, cached across keystrokes.
                var built: SearchIndex?
                var scoped = date == Dates.allDates ? vocabulary : cachedForDate
                if scoped == nil {
                    built = JourneySearchMatcher.vocabulary(of: searched, alsoNamed: { names[$0.id] ?? [] })
                    scoped = built
                }
                let corrections = JourneySearchMatcher.suggestions(
                    for: query, in: searched, vocabulary: scoped, alsoNamed: { names[$0.id] ?? [] })
                return (result, corrections, completion, built, otherHasMatch)
            }
            let result = try await withTaskCancellationHandler {
                try await worker.value
            } onCancel: { worker.cancel() }
            try Task.checkCancellation()
            if let built = result.3 { dateVocabularies[request.date] = built }
            days = result.0; corrections = result.1; completion = result.2
            otherListHasMatch = result.4; completed = request
        } catch { }
    }
}

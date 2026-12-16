import Foundation
import RailCore
import RailPresentation

/// Every string this app invented, in one registry.
///
/// The shipped web catalog (`Localizable.json`) is still the first place any
/// key is looked up — that is what keeps the two products from describing
/// 匯出 JSON differently. This registry is the *second* place: the sentences
/// the native screens introduced and the web app has no key for.
///
/// ## Why this file exists
///
/// It used to be five tables and five lookup functions. Each screen's port
/// added its own — `DataStrings`/`dataText`, `EditorStrings`/`editorText`,
/// `JourneyStrings`/`journeyText`, `StatisticsStrings`/`statsText` — and each
/// one carried a comment explaining that `AppLocalization` already owned a
/// table like it but belonged to another port's in-flight work, so adding to
/// it from here would be an edit to a file someone else was writing.
///
/// That reason expired when the ports landed. The tables themselves are not
/// duplication — they are data, and keeping each screen's sentences in that
/// screen's own file is why they are easy to find and easy to review. What was
/// duplicated is the *mechanism*. Call sites use
/// ``AppLocalization/text(_:params:fallback:)``. ``journeyText`` and
/// ``statsCategoryText`` remain because they select a country variant before
/// that lookup.
///
/// ## The invariant this rests on
///
/// Merging five tables into one is only behaviour-preserving if no key appears
/// in two of them — otherwise a key that used to resolve from its own screen's
/// table could start resolving from another's. Measured at the time of the
/// merge: **zero keys shared between any two tables, and zero keys shadowing
/// the shipped web catalog.** ``assertNoCollisions()`` turns that measurement
/// into something that fails loudly rather than silently picking a winner.
enum AppStrings {

    /// The contributors, named, so a collision can say *which two*.
    private static let contributors: [(name: String, table: Table)] = [
        ("ShellStrings", ShellStrings.table),
        ("DataStrings", DataStrings.table),
        ("EditorStrings", EditorStrings.table),
        ("NewTripStrings", NewTripStrings.table),
        ("RouteGuideStrings", RouteGuideStrings.table),
        ("JourneyStrings", JourneyStrings.table),
        ("JourneyGroupStrings", JourneyGroupStrings.table),
        ("JourneyShareStrings", JourneyShareStrings.table),
        ("StatisticsStrings", StatisticsStrings.table),
        ("TransferGuideStrings", TransferGuideStrings.table),
        ("ClockStrings", ClockStrings.table),
        ("JourneyCompletionStrings", JourneyCompletionStrings.table),
        ("StationCardStrings", StationCardStrings.table),
        ("LocalJourneyStrings", LocalJourneyStrings.table),
        ("TicketScanStrings", TicketScanStrings.table),
        ("TripNoteStrings", TripNoteStrings.table),
    ]

    typealias Table = [String: [Localization.Language: String]]

    /// Every native key, from every screen.
    static let table: Table = {
        var merged = Table()
        merged.reserveCapacity(contributors.reduce(0) { $0 + $1.table.count })
        for (_, table) in contributors {
            merged.merge(table) { existing, _ in existing }
        }
        assertNoCollisions()
        return merged
    }()

    /// Fails the DEBUG build if two screens ever spell the same key.
    ///
    /// A precondition rather than a test because the app target has no test
    /// target under it: `RailKit` is where `swift test` can reach, and these
    /// tables are above it. Building the app in Debug is the only moment this
    /// invariant can be checked at all, so it is checked there.
    private static func assertNoCollisions() {
        #if DEBUG
            var owner: [String: String] = [:]
            for (name, table) in contributors {
                for key in table.keys {
                    if let first = owner[key] {
                        assertionFailure(
                            "the native string key \"\(key)\" is spelled by both \(first) and "
                                + "\(name). One key belongs to one screen — merge the entries or "
                                + "namespace one of them, or the winner is whichever table was "
                                + "listed first.")
                    }
                    owner[key] = name
                }
            }
        #endif
    }
}

extension AppLocalization {

    /// Deprecated alias for ``countryText(_:params:fallback:)``. New code calls
    /// `countryText` directly; the remaining callers live in files owned by
    /// in-flight branches. Remove this once those land.
    ///
    /// It resolves through `countryText` rather than `text` so that a key which grows a country
    /// variant (`key.tw`, `key.hk`, …) starts resolving to it without this
    /// call site changing — the rule ``countryText(_:params:fallback:)``
    /// documents. A key with no variant costs one dictionary miss and resolves
    /// exactly as `text` would.
    ///
    /// The `fallback` parameter is still here and still last in the chain:
    /// catalog, then ``AppStrings/table``, then the caller's own string.
    func journeyText(
        _ key: String,
        _ params: [String: Localization.Param]? = nil,
        fallback: String? = nil
    ) -> String {
        if language == .en, key == "ios.journey.daySummary" || key == "ios.journey.listSummary" {
            var summary = countryText(key, params: params, fallback: fallback)
            if case .number(1)? = params?["journeys"] {
                summary = summary.replacingOccurrences(of: " journeys", with: " journey")
            }
            if case .number(1)? = params?["days"] {
                summary = summary.replacingOccurrences(of: " days", with: " day")
            }
            return summary
        }
        return countryText(key, params: params, fallback: fallback)
    }

    /// Resolves one string the presentation layer left unresolved.
    ///
    /// `key == nil` is `PresentationText`'s marker for a *record value* — a
    /// train number, a station name, a `Foundation` error message. Those go
    /// straight through: sending a train number to a translation table is how
    /// a record ends up renamed by its own interface.
    func journeyText(_ text: PresentationText) -> String {
        guard let key = text.key else { return text.fallback }
        return countryText(
            key,
            params: text.params.isEmpty ? nil : text.params,
            fallback: text.fallback)
    }

    /// A category label that follows the active country's variant
    /// (`stat.conv` → `stat.conv.tw` = 臺鐵), which is `I18N.tc` in the web app.
    func statsCategoryText(_ key: String) -> String {
        countryText(key)
    }
}

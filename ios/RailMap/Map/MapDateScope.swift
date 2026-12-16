import CoreGraphics
import Foundation
import RailCore

/// The date scope, as paint rather than as a filter.
///
/// Ported from `railmap.js` — `setDateScope`, `_xDaySelector` and the
/// `dateWrap` / `selWrap` halves of `_applyDimPaint`. Two separate questions
/// live here and the web app is emphatic that they are separate:
///
///   * **Off-date rides are DIMMED, not removed.** A reader scoped to one day
///     still wants the trip around it. `RailWorkspaceView` hands the map every
///     visible ride and the map decides — which is why `DisplaySettings`
///     carries `dimOpacity` at all.
///   * **A cross-day ride is on-date on BOTH of its days.** It is never
///     dimmed on either; the half that runs on the *other* calendar day is
///     told apart by a DASH. `dspan` (`Dates.DaySpan.dates`) is what makes
///     that distinction possible, and `Dates.segmentDate(_:segmentIndex:)`
///     is what says which half a drawn segment belongs to.
enum MapDateScope {

    /// The reader's scope: a date, or the combined view.
    struct Scope: Equatable {
        /// `Dates.allDates` (or empty) means no scope — nothing dims and
        /// nothing dashes, because there is no "other day" to contrast with.
        var date: String
        /// `DisplaySettings.dimOpacity`, clamped as `setDateScope` clamps it.
        var dimOpacity: CGFloat
        /// `!DISPLAY.showFullCrossDay` — `setCrossDayDash`'s own argument.
        /// `true` dashes the stretch that runs on the other calendar day.
        var crossDayDash: Bool

        var isActive: Bool { !date.isEmpty && date != Dates.allDates }

        init(date: String, dimOpacity: Double, showFullCrossDay: Bool) {
            self.date = date
            self.dimOpacity = CGFloat(min(max(dimOpacity, 0), 1))
            crossDayDash = !showFullCrossDay
        }
    }

    /// Local compiled ref indices for the legs outside a partial date selection.
    /// The solver stores one stop per non-pass call, while segment dates use original stop indices.
    nonisolated static func dashedRefs(train: Train, trip: CompiledTrip, selected: Set<String>) -> Set<Int> {
        guard !selected.isEmpty, !selected.contains(Dates.allDates) else { return [] }
        let span = Dates.daySpan(train)
        guard !span.breaks.isEmpty, !selected.isDisjoint(with: span.dates),
              !selected.isSuperset(of: span.dates) else { return [] }
        let calls = train.stops.indices.filter { train.stops[$0].stopType != "pass_through" }
        guard calls.count == trip.stops.count else { return [] }
        var dashed = Set<Int>()
        for i in calls.indices.dropLast() {
            let first = Int(trip.stops[i].legOutRef), last = Int(trip.stops[i + 1].legInRef)
            guard first >= 0, last >= first, last < trip.refs.count,
                  !selected.contains(Dates.segmentDate(span, segmentIndex: calls[i])) else { continue }
            dashed.formUnion(first...last)
        }
        return dashed
    }

    /// Whether a ride runs on the scoped day at all — `["in", "|date|",
    /// ["get", "dspan"]]`, which is `trainSpansDate` by another spelling.
    static func inScope(_ span: Dates.DaySpan, _ scope: Scope) -> Bool {
        guard scope.isActive else { return true }
        return span.dates.contains(scope.date)
    }
}

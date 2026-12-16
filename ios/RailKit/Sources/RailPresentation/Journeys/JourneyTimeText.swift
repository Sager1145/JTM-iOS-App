import Foundation
import RailCore

/// A civil clock for display. Duration, ordering and persistence use the original service time.
public struct JourneyTimeText: Equatable, Sendable {
    public let clock: String
    public let dayOffset: Int

    public init(_ raw: String) {
        // Some timetable sources include seconds. Keep their precision without
        // widening the editor's accepted input grammar.
        let fields = raw.split(separator: ":", omittingEmptySubsequences: false)
        let hasSeconds = fields.count == 3 && fields[2].count == 2
            && fields[2].allSatisfy { $0.isASCII && $0.isNumber }
            && (Int(fields[2]) ?? 60) < 60
        let text = hasSeconds ? String(raw.dropLast(3)) : raw
        guard case .valid(_, let parsed) = EditorTime.parseTime(text), parsed.dayOffset > 0 else {
            clock = raw
            dayOffset = 0
            return
        }
        dayOffset = parsed.dayOffset
        clock = String(format: "%02d:%02d", parsed.hour, parsed.minute)
            + (hasSeconds ? String(raw.suffix(3)) : "")
    }

    public static func compact(_ raw: String) -> String {
        let value = Self(raw)
        return value.dayOffset == 0 ? value.clock : "\(value.clock) (+\(value.dayOffset))"
    }

    /// Retain the selected date when editing just the civil clock. An explicit
    /// service hour or +N suffix supplied by the user takes precedence.
    public static func edited(_ input: String, onDay day: Int) -> String {
        guard day > 0, case .valid(_, var parsed) = EditorTime.parseTime(input),
              parsed.dayOffset == 0, !input.contains("+"), !input.contains("＋") else { return input }
        parsed.dayOffset = day
        return EditorTime.canonical(parsed)
    }
}

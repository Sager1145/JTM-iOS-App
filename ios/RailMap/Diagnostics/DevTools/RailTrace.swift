import SwiftUI
#if DEBUG
import os
#endif

/// Trace action dispatch, never labels, accessibility values, or binding contents.
/// In Release the marks are no-ops, bindings pass through and no recorder is built.
enum RailTrace {
    @inline(__always)
    static func mark(_ kind: StaticString, file: StaticString = #fileID,
                     line: Int = #line, member: StaticString = #function) {
        #if DEBUG
        record(String(describing: kind), "", file: file, line: line, member: member)
        #endif
    }

    #if DEBUG
    struct Event: Encodable, Sendable {
        let sequence: Int
        let timeMs: Int64
        let uptimeMs: UInt64
        let kind: String
        let detail: String
        let file: String
        let line: Int
        let member: String
    }

    struct Snapshot: Encodable, Sendable {
        let session: UUID
        let latest: Int
        let discarded: Int
        let events: [Event]
    }

    private struct Buffer {
        let session = UUID()
        var sequence = 0
        var events: [Event] = []
    }

    private static let capacity = 2048
    private static let buffer = OSAllocatedUnfairLock(initialState: Buffer())
    private static let logger = Logger(subsystem: "com.JRM.RailMap", category: "telemetry")
    private static let enabled = ProcessInfo.processInfo.environment["RAILMAP_TELEMETRY"] != "0"

    /// Detail must contain only app-owned states, counts or fixed event names.
    static func record(_ kind: String, _ detail: String, file: StaticString = #fileID,
                       line: Int = #line, member: StaticString = #function) {
        guard enabled else { return }
        let event = buffer.withLock { state in
            let index = state.sequence % capacity
            state.sequence += 1
            let event = Event(sequence: state.sequence, timeMs: Int64(Date().timeIntervalSince1970 * 1000),
                              uptimeMs: DispatchTime.now().uptimeNanoseconds / 1_000_000,
                              kind: kind, detail: detail, file: String(describing: file),
                              line: line, member: String(describing: member))
            if index == state.events.count { state.events.append(event) }
            else { state.events[index] = event }
            return event
        }
        logger.debug("#\(event.sequence) \(event.kind, privacy: .public) \(event.file, privacy: .public):\(event.line) \(event.detail, privacy: .public)")
    }

    static func snapshot(after: Int = 0) -> Snapshot {
        let state = buffer.withLock { $0 }
        let discarded = state.sequence - state.events.count
        let first = max(discarded, min(after, state.sequence))
        return Snapshot(session: state.session, latest: state.sequence, discarded: discarded,
                        events: (first..<state.sequence).map { state.events[$0 % capacity] })
    }
    #endif
}

extension Binding where Value: Sendable {
    @inline(__always)
    func railTraced(_ kind: StaticString, file: StaticString = #fileID, line: Int = #line,
                    member: StaticString = #function) -> Binding<Value> {
        #if DEBUG
        Binding(get: { wrappedValue }, set: { value, transaction in
            let detail = (value as? Bool).map { $0 ? "on" : "off" } ?? ""
            RailTrace.record(String(describing: kind), detail, file: file, line: line, member: member)
            self.transaction(transaction).wrappedValue = value
        })
        #else
        self
        #endif
    }
}

extension View {
    /// These system controls expose no action closure. A pointer attempt is
    /// distinct from a confirmed navigation, URL open or external share.
    @ViewBuilder
    func railTraceTap(_ control: StaticString, file: StaticString = #fileID, line: Int = #line,
                      member: StaticString = #function) -> some View {
        #if DEBUG
        simultaneousGesture(TapGesture().onEnded {
            RailTrace.record("tap", String(describing: control), file: file, line: line, member: member)
        })
        #else
        self
        #endif
    }
}

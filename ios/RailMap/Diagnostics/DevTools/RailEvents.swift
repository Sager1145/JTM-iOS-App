#if DEBUG
import SwiftUI
import OSLog

@MainActor @Observable final class RailEvents {
    enum Area: String, Codable, CaseIterable {
        case action, navigation, menu, trip, group, persistence, network, debug
    }
    enum Level: String, Codable, CaseIterable { case info, warning, error }
    struct Entry: Identifiable, Encodable {
        let id: Int
        let time: Date
        let area: Area
        let level: Level
        let event: String
    }

    static let shared = RailEvents()
    private let logger = Logger(subsystem: "com.JRM.RailMap", category: "events")
    private var sequence = 0
    private(set) var entries: [Entry] = []

    // Only fixed event names and app-defined enum values, never trip contents.
    static func record(_ area: Area, _ event: String, _ level: Level = .info,
                       file: StaticString = #fileID, line: Int = #line, member: StaticString = #function) {
        RailTrace.record(area.rawValue + "." + level.rawValue, event, file: file, line: line, member: member)
        let log = shared
        log.sequence += 1
        let entry = Entry(id: log.sequence, time: Date(), area: area, level: level, event: event)
        if log.entries.count >= 512 { log.entries.removeFirst() }
        log.entries.append(entry)
        let type: OSLogType = level == .error ? .error : level == .warning ? .default : .info
        log.logger.log(level: type, "#\(entry.id) \(area.rawValue, privacy: .public) \(level.rawValue, privacy: .public) \(event, privacy: .public)")
    }

    func clear() { entries.removeAll(keepingCapacity: true) }
}

#endif

#if DEBUG && os(iOS) && !targetEnvironment(macCatalyst)
@MainActor @Observable final class PanelInspector {
    static let shared = PanelInspector()
    enum Action: String, CaseIterable {
        case open = "Open trip", close = "Close trip", expand = "Expand menu", lower = "Lower menu"
        case groups = "Groups", interrupt = "Reverse next trip"
        case history = "History", upcoming = "Upcoming", stats = "Stats", reset = "Reset view"
    }
    static let command = Notification.Name("RailMap.debug.panel")
    var interruptNext = ProcessInfo.processInfo.environment["RAILMAP_REVERSE_NEXT"] == "1"
    var layout = false
    var hitBoxes = false
    var speed = 1.0
    var state = "Waiting for workspace"
    func reset() { interruptNext = false; speed = 1; layout = false; hitBoxes = false }
}

extension View {
    func inspectBounds(control: Bool = false) -> some View {
        overlay {
            let debug = PanelInspector.shared
            if control ? debug.hitBoxes : debug.layout {
                Rectangle().strokeBorder(control ? Color.orange : .mint, lineWidth: 1)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}
#endif

#if DEBUG && os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI

struct RailDebugPanel: View {
    @Bindable var controller: DevToolsController
    private let green = Color(red: 0.25, green: 0.83, blue: 0.43)

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Image(systemName: "terminal").foregroundStyle(green)
                Text("RailMap").font(.headline)
                Text("DEBUG").font(.caption2.monospaced().bold()).foregroundStyle(green)
                Spacer()
                Button { RailTrace.mark("Button"); controller.setExpanded(false) } label: {
                    Image(systemName: "chevron.down").railMinimumTouchTarget()
                }
                .accessibilityLabel("Collapse")
                .accessibilityIdentifier("devToolsCollapse")
            }
            StorageBanner()
            LiveReadout(sampler: controller.sampler)
            JTMSegments("Page", selection: ($controller.page).railTraced("JTMSegments"), choices: DevToolsController.Page.allCases) {
                $0 == .state ? "Modes" : $0.rawValue
            }
            Group {
                switch controller.page {
                case .performance: PerformancePage(sampler: controller.sampler)
                case .triggers: PanelCommands(controller: controller)
                case .state: PanelModes()
                case .tools: ToolsPage(controller: controller)
                case .logs: EventConsole()
                }
            }.frame(maxHeight: .infinity, alignment: .top)
        }
        .font(.caption)
        .foregroundStyle(.white)
        .tint(green)
        .padding(14)
        .background(Color(red: 0.05, green: 0.07, blue: 0.09), in: DevToolsWindow.panelShape)
        .overlay { DevToolsWindow.panelShape.strokeBorder(.white.opacity(0.18)).allowsHitTesting(false) }
    }
}

private struct LiveReadout: View {
    let sampler: DevPerfSampler
    var body: some View {
        let s = sampler.samples.last
        HStack(spacing: 0) {
            value("FPS", s?.fps)
            value("CPU %", s?.cpuPercent)
            value("RSS MB", s?.rssMB)
            value("Hitches", s.map { Double($0.hitches) })
            value("Max ms", s?.longestFrameMs)
        }
        .padding(.vertical, 9)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
    }
    private func value(_ label: String, _ number: Double?) -> some View {
        VStack(spacing: 4) {
            Text(number.map { String(format: "%.0f", $0) } ?? "–")
                .font(.callout.monospacedDigit().bold())
                .railNumberChange(number?.rounded())
                .foregroundStyle(label == "Hitches" && (number ?? 0) > 0 ? Color.orange : .white)
            Text(label).foregroundStyle(.secondary).font(.caption2)
        }.lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity)
    }
}

private struct PanelCommands: View {
    let controller: DevToolsController
    @State private var advanced = false
    var body: some View {
        if advanced {
            VStack {
                Button("Back to menu triggers") { RailTrace.mark("Button"); advanced = false }
                TriggersPage(controller: controller)
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(PanelInspector.shared.state).font(.body.monospaced())
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                        Button("Test warning") { RailTrace.mark("Button"); RailEvents.record(.debug, "test warning", .warning) }
                        Button("Test error") { RailTrace.mark("Button"); RailEvents.record(.debug, "test error", .error) }
                        ForEach(PanelInspector.Action.allCases, id: \.self) { action in
                            Button {
                                RailTrace.mark("Button")
                                NotificationCenter.default.post(name: PanelInspector.command, object: action)
                            } label: { Text(action.rawValue) }
                        }
                    }.buttonStyle(TriggerStyle())
                    Button("More developer actions…") { RailTrace.mark("Button"); advanced = true }
                }
            }
        }
    }
}

private struct TriggerStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lineLimit(2).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
            .railPressFeedback(configuration.isPressed)
    }
}

private struct PanelModes: View {
    @Bindable private var inspector = PanelInspector.shared
    @State private var details = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(inspector.state).font(.body.monospaced())
            if details {
                Button("Back to modes") { RailTrace.mark("Button"); details = false }
                StatePage()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Toggle("Trip row bounds", isOn: ($inspector.layout).railTraced("Toggle"))
                        Toggle("Control hit boxes", isOn: ($inspector.hitBoxes).railTraced("Toggle"))
                        Text("Trip spring speed")
                        JTMSegments("Speed", selection: ($inspector.speed).railTraced("JTMSegments"), choices: [0.25, 0.5, 1, 2]) {
                            String(format: "%g×", $0)
                        }
                        HStack {
                            Button("Inspect app state") { RailTrace.mark("Button"); details = true }
                            Spacer()
                            Button("Reset modes") { RailTrace.mark("Button"); inspector.reset() }
                        }.buttonStyle(.bordered)
                    }
                }
            }
        }
    }
}

private struct EventConsole: View {
    @State private var area: RailEvents.Area?
    @State private var level: RailEvents.Level?
    private var visible: [RailEvents.Entry] {
        RailEvents.shared.entries.reversed().filter {
            (area == nil || area == $0.area) && (level == nil || level == $0.level)
        }
    }
    private func export(_ entries: [RailEvents.Entry]) -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(entries) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }

    var body: some View {
        let entries = visible
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Menu {
                    Picker("Area", selection: ($area).railTraced("Picker")) {
                        Text("All areas").tag(nil as RailEvents.Area?)
                        ForEach(RailEvents.Area.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
                    }
                } label: {
                    Label(area?.rawValue ?? "Area", systemImage: "line.3.horizontal.decrease")
                }.railTraceTap("Menu").accessibilityIdentifier("debugArea")
                Menu {
                    Picker("Level", selection: ($level).railTraced("Picker")) {
                        Text("All levels").tag(nil as RailEvents.Level?)
                        ForEach(RailEvents.Level.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
                    }
                } label: {
                    Label(level?.rawValue ?? "Level", systemImage: "chevron.down")
                }.railTraceTap("Menu").accessibilityIdentifier("debugLevel")
                Spacer(minLength: 0)
                ShareLink(item: export(entries)) { Image(systemName: "square.and.arrow.up") }.railTraceTap("ShareLink")
                    .accessibilityLabel("Export JSON")
                Button { RailTrace.mark("Button"); RailEvents.shared.clear() } label: { Image(systemName: "trash") }
                    .accessibilityLabel("Clear console")
            }.buttonStyle(.bordered).lineLimit(1).minimumScaleFactor(0.72)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 7) {
                    ForEach(entries) { entry in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(entry.time, format: .dateTime.hour().minute().second())
                                Text(entry.area.rawValue).foregroundStyle(.cyan)
                                Spacer()
                                Text(entry.level.rawValue).foregroundStyle(entry.level == .info ? Color.green : entry.level == .warning ? .orange : .red)
                            }.font(.caption2.monospaced())
                            Text(entry.event).font(.caption.monospaced())
                        }
                        Divider()
                    }
                    if entries.isEmpty { Text("No matching events").foregroundStyle(.secondary) }
                }
            }
        }
    }
}
#endif

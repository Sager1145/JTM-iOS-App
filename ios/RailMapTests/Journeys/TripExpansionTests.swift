import RailPresentation
import RailCore
import SwiftUI
import Testing
@testable import RailMap

@MainActor struct TripExpansionTests {
    @Test func maskAndTextFollowTheSameProgressInBothDirections() {
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 720)
        let start = CGRect(x: 16, y: 324, width: 368, height: 88)
        var mask = TripCardPath(start: start, inverse: false, progress: 0)
        var label = TripLabelFlight(element: .title, source: start, sourceRatio: 0.75,
                                    wraps: false, progress: 0)
        // Reverse at full height and again halfway back. Catch accidental
        // thresholds and rounding by inspecting actual path bounds.
        for index in Array(0...120) + Array((0...119).reversed()) + [60, 59, 60, 61] {
            let p = CGFloat(index) / 120
            mask.animatableData = p
            label.progress = p
            let frame = mask.path(in: bounds).boundingRect
            #expect(abs(frame.minX - 16 * (1 - p)) < 0.001)
            #expect(abs(frame.minY - 324 * (1 - p)) < 0.001)
            #expect(abs(frame.width - (368 + 32 * p)) < 0.001)
            #expect(abs(frame.height - (88 + 632 * p)) < 0.001)
            #expect(abs(label.textScale - (0.75 + 0.25 * p)) < 0.0001)
        }
    }

    @Test func dateTravelsWithClocksInBothDirections() {
        let source = CGRect(x: 278, y: 329, width: 86, height: 16)
        let target = CGRect(x: 74, y: 56, width: 97, height: 18)
        for step in Array(0...120) + Array((0...119).reversed()) {
            let t = CGFloat(step) / 120
            for element in [TripElement.date, .title, .departure, .arrival, .origin, .destination] {
                let flight = TripLabelFlight(element: element, source: source, sourceRatio: 0.87,
                                             wraps: false, progress: t)
                let offset = flight.translation(to: target)
                let x = source.midX + (target.midX - source.midX) * t
                let y = source.midY + (target.midY - source.midY) * t
                #expect(abs(target.midX + offset.width - x) < 0.001)
                #expect(abs(target.midY + offset.height - y) < 0.001)
            }
        }
    }

    #if os(iOS) && !targetEnvironment(macCatalyst)
    @Test func openingWaitsForVisibleTimeline() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true }
        let row = TripRowMeasurements()
        row.row = CGRect(x: 16, y: 180, width: 320, height: 88)
        let motion = TripCardMotion(id: "pending", row: row)
        let pending = TimelineLoad()
        let card = ExpandingTripCard(motion: motion) {
            DelayedTimeline(pending: pending)
        }
        window.rootViewController = UIHostingController(rootView: card)
        window.isHidden = false
        for _ in 0..<100 where !pending.mounted {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(pending.mounted)
        try await Task.sleep(for: .milliseconds(80))
        #expect(motion.phase == .initial)
        pending.loading = false
        for _ in 0..<100 where !motion.phase.open {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(motion.phase.open)
    }

    private struct DelayedTimeline: View {
        let pending: TimelineLoad
        var body: some View {
            ScrollView {
                LazyVStack {
                    if pending.loading {
                        Text("Loading")
                            .preference(key: TripTimelinePending.self, value: true)
                            .onAppear { pending.mounted = true }
                    } else {
                        Text("Stops")
                    }
                }
            }
        }
    }

    @Observable final class TimelineLoad {
        var loading = true
        var mounted = false
    }
    #endif

    @Test func sameTripReopensEvenIfTimelineNeverFinishes() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true }
        let row = TripRowMeasurements()
        row.row = CGRect(x: 12, y: 160, width: 320, height: 88)
        func card(_ motion: TripCardMotion) -> some View {
            ExpandingTripCard(motion: motion) {
                Text("Loading").preference(key: TripTimelinePending.self, value: true)
            }
        }
        var motion = TripCardMotion(id: "same-row", row: row)
        let host = UIHostingController(rootView: card(motion))
        window.rootViewController = host
        window.isHidden = false
        for cycle in 0..<3 {
            for _ in 0..<100 where !motion.phase.open {
                try await Task.sleep(for: .milliseconds(20))
            }
            try #require(motion.phase.open)
            motion.close {}
            if cycle < 2 {
                // Reuse the mounted view before the outgoing animation finishes.
                motion = TripCardMotion(id: "same-row", row: row)
                host.rootView = card(motion)
            }
        }
    }

    @Test func closingMidExpansionReturnsToLatestRowOnlyOnce() async throws {
        let row = TripRowMeasurements()
        row.row = CGRect(x: 15, y: 240, width: 360, height: 88)
        row.labels[.title] = CGRect(x: 48, y: 20, width: 120, height: 42)
        row.labels[.logo] = CGRect(x: 300, y: 54, width: 54, height: 18)
        let motion = TripCardMotion(id: "ride", row: row)
        motion.expand()
        #expect(motion.phase.open)
        row.row.origin.y = 190
        var dismissals = 0
        motion.close { dismissals += 1 }
        motion.close { dismissals += 1 }
        motion.expand()
        row.row.origin.y = 40
        #expect(motion.snapshot.frames[.title]?.minY == 210)
        #expect(motion.snapshot.frames[.logo]?.minY == 244)
        for _ in 0..<100 where dismissals == 0 {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(dismissals == 1)
        #expect(motion.phase == .closing)
    }

    @Test func travelingHeaderForDatedRideWithWrappedStation() async throws {
        let row = TripRowMeasurements()
        let train = Train(id: "timing", date: "2026-12-29", number: "Express 2042M",
                          origin: "Narita Airport Terminal 1", destination: "Tokyo", stops: [
            Stop(name: "Narita Airport Terminal 1", departure: "17:45", stopType: "origin", rideSegment: true),
            Stop(name: "Tokyo", arrival: "18:48", stopType: "destination", rideSegment: true)
        ], region: "jp")
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let list = JourneySummaryRow(train: train, isSelected: false, showsDate: true)
            .environment(AppLocalization())
            .frame(width: 350)
            .environment(\.tripExpansion, .measuring(row))
            .coordinateSpace(name: row.space)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { row.row = $0 }
            .dynamicTypeSize(.large)
            .dynamicTypeSize(AppTypographyPolicy.supportedSizes)
        window.rootViewController = UIHostingController(rootView: list)
        window.isHidden = false
        defer { window.isHidden = true }
        let expected: Set<TripElement> = [
            .logo, .title, .date, .origin, .destination, .departure, .arrival, .arrow, .duration
        ]
        for _ in 0..<100 where row.row.isEmpty || !expected.isSubset(of: row.labels.keys) {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(Set(row.labels.keys) == expected)
        let date = try #require(row.labels[.date])
        #expect(date.maxX <= row.row.width + 0.5)
        #expect(date.minX >= 0)
        #expect(date.minY >= 0 && date.maxY <= row.row.height + 0.5)
        #expect(row.labels.values.allSatisfy { !$0.isEmpty })
        let motion = TripCardMotion(id: train.id, row: row)
        let card = ExpandingTripCard(motion: motion) {
            HStack {
                RouteLogoSquare(train: train, side: 46).tripElement(.logo)
                JourneyServiceFields(train: train)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .dynamicTypeSize(AppTypographyPolicy.supportedSizes)
        .environment(AppLocalization())
        window.rootViewController = UIHostingController(rootView: card)
        for _ in 0..<150 where motion.phase != .expanded {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(motion.phase == .expanded)
        #expect(motion.detailsReady)
        var closed = false
        motion.close { closed = true }
        for _ in 0..<150 where !closed {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(closed)
        #expect(motion.phase == .closing)
    }
}

/// Measure display-link delivery over the visible spring, including the work
/// of mounting the real ride detail. No UI updates from the sampler.
@MainActor private final class CardFrameProbe: NSObject {
    private var times: [CFTimeInterval] = []
    private var link: CADisplayLink?

    func start() {
        let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func frame(_ sender: CADisplayLink) {
        times.append(sender.timestamp)
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    func sample(_ label: String, seconds: Double, action: () -> Void) async throws {
        let start = CACurrentMediaTime()
        action()
        for _ in 0..<200 where (times.last ?? 0) < start + seconds {
            try await Task.sleep(for: .milliseconds(20))
        }
        guard let first = times.lastIndex(where: { $0 <= start }),
              let last = times.firstIndex(where: { $0 >= start + seconds }), last > first else {
            Issue.record("No display-link samples during \(label)")
            return
        }
        let gaps = (first..<last).map { (times[$0+1] - times[$0]) * 1000 }
        let elapsed = times[last] - times[first]
        let ordered = gaps.sorted()
        let median = ordered[ordered.count / 2]
        let p95 = ordered[Int(Double(ordered.count - 1) * 0.95)]
        print(String(format: "CARD_GAPS %@ median=%.2fms p95=%.2fms", label, median, p95))
        #expect(gaps.allSatisfy { $0 > 0 && $0.isFinite })
        #expect(gaps.max() ?? .infinity < 150, "Long display stall during \(label)")
        print(String(format: "CARD_FPS %@ frames=%d seconds=%.4f fps=%.2f worst=%.1fms over25ms=%d",
                     label, gaps.count, elapsed, Double(gaps.count) / elapsed, gaps.max() ?? 0,
                     gaps.filter { $0 > 25 }.count))
    }
}

@MainActor @Observable private final class CardScenario {
    let row = TripRowMeasurements()
    var motion: TripCardMotion?
}

private struct CardScene: View {
    let scenario: CardScenario
    let train: Train
    var body: some View {
        let motion = scenario.motion
        VStack {
            Spacer()
            JourneySummaryRow(train: train, isSelected: motion != nil, showsDate: true)
                .environment(\.tripExpansion, .measuring(scenario.row))
                .coordinateSpace(name: scenario.row.space)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { scenario.row.row = $0 }
            Spacer()
        }
        .padding(.horizontal, 16)
        .modifier(TripListLayer(isTop: motion == nil, motion: motion))
        .overlay {
            if let motion {
                ExpandingTripCard(motion: motion) {
                    RideCard(train: train, presentation: JourneyPresentationResolver.selected(train: train, route: .resolved),
                             dateChipTitle: train.date, onClose: {}, onPrimary: { _ in }, onSecondary: { _ in })
                        .padding(.top, 16)
                }
            }
        }
        .environment(\.railOnDockSurface, true)
        .frame(width: 400, height: 670)
    }
}

extension TripExpansionTests {
    @Test func measureCardFrameDelivery() async throws {
        let train = try #require(SystemTripsMetalCompileTests().sampleTrains().first {
            $0.id == "journey_A9554752F257CDA52831A6C0EED248AF"
        })
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let scenario = CardScenario()
        let root = CardScene(scenario: scenario, train: train)
            .environment(AppLocalization())
            .environment(PresentationHost())
            .environment(DisplaySettings())
            .environment(RailNetworkStore())
            .dynamicTypeSize(AppTypographyPolicy.supportedSizes)
        window.rootViewController = UIHostingController(rootView: root)
        window.isHidden = false
        let probe = CardFrameProbe()
        probe.start()
        defer { probe.stop(); window.isHidden = true }
        try await Task.sleep(for: .seconds(1))
        try #require(!scenario.row.row.isEmpty)
        print("CARD_FPS max=\(scene.screen.maximumFramesPerSecond) stops=\(train.stops.count) reduce=\(UIAccessibility.isReduceMotionEnabled)")
        try await probe.sample("idle", seconds: 1) {}
        for _ in 0..<3 {
            let motion = TripCardMotion(id: train.id, row: scenario.row)
            // A tap takes ownership of the visible row's work, even when
            // the source scrolls out of the lazy stack during the spring.
            let job = try #require(scenario.row.detail)
            #expect(motion.initialDetail === job)
            try await probe.sample("open", seconds: 0.42) { scenario.motion = motion }
            // Track work just after the visible spring as well: moving a
            // timeline hitch past the animation must not hide it in reports.
            try await probe.sample("settle", seconds: 0.75) {}
            try await Task.sleep(for: .milliseconds(250))
            try #require(motion.phase == .expanded && motion.detailsReady)
            try await probe.sample("close", seconds: 0.38) {
                motion.close { scenario.motion = nil }
            }
            try await Task.sleep(for: .seconds(1))
            try #require(scenario.motion == nil)
        }
    }
}

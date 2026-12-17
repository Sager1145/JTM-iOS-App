#if DEBUG && os(iOS) && !targetEnvironment(macCatalyst)
import Testing
import UIKit
@testable import RailMap

@MainActor struct LayerHitTests {
    private final class Host: UIViewController {
        var ready = false
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            ready = true
        }
    }

    @Test func transparentHUDCornersPassThroughWithoutLosingControls() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let hud = DevToolsWindow(windowScene: scene)
        let host = Host()
        hud.rootViewController = host
        hud.windowLevel = RailLayer.hudWindowLevel
        hud.isHidden = false
        defer { hud.isHidden = true }
        for _ in 0..<100 where !host.ready {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(host.ready)
        #expect(hud.windowLevel > UIWindow.Level.alert)
        let diameter = DevToolsController.ballSize
        for expanded in [false, true, false] {
            hud.isExpanded = expanded
            hud.frame = CGRect(x: 50, y: 120, width: expanded ? 240 : diameter,
                               height: expanded ? 320 : diameter)
            hud.layoutIfNeeded()
            let bounds = hud.bounds
            let middle = CGPoint(x: bounds.midX, y: bounds.midY)
            #expect(hud.hitTest(middle, with: nil) != nil)
            #expect(hud.hitTest(CGPoint(x: 1, y: bounds.midY), with: nil) != nil)
            for x in [bounds.minX + 1, bounds.maxX - 1] {
                for y in [bounds.minY + 1, bounds.maxY - 1] {
                    #expect(hud.hitTest(CGPoint(x: x, y: y), with: nil) == nil)
                }
            }
        }
        #expect(!hud.canBecomeKey)
    }
}
#endif

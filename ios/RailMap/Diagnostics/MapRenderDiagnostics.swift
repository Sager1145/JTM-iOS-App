import MapKit
import QuartzCore
import UIKit

#if DEBUG
/// Lightweight debug frame & camera status publisher for `railMapRenderStatus`.
@MainActor
final class MapRenderDiagnostics {
    weak var status: UILabel?
    private let gestureFrameProbe = MapGestureFrameProbe()
    private var panCallbacks = 0
    private var lastPanCallback: ContinuousClock.Instant?
    private var maxPanCallbackGapMilliseconds = 0

    func cameraChanged(manipulating: Bool) {
        guard manipulating else {
            lastPanCallback = nil
            return
        }
        let now = ContinuousClock.now
        panCallbacks += 1
        if let lastPanCallback {
            maxPanCallbackGapMilliseconds = max(
                maxPanCallbackGapMilliseconds,
                (now - lastPanCallback).milliseconds)
        }
        lastPanCallback = now
    }

    func gestureBegan() {
        lastPanCallback = nil
        gestureFrameProbe.start()
    }

    func gestureEnded() { gestureFrameProbe.stop() }

    func tearDown() {
        gestureFrameProbe.stop()
        status = nil
    }

    func updateLiveStatus(on mapView: MKMapView, camera: MKMapCamera, builtRect: MKMapRect) {
        guard let status else { return }
        status.text =
            String(
                format: "camera:%.2f;distance:%.1f;heading:%.1f",
                MapProjection.zoomLevel(of: mapView), camera.centerCoordinateDistance, camera.heading)
            + String(
                format: ";centerLat:%.6f;centerLon:%.6f",
                camera.centerCoordinate.latitude, camera.centerCoordinate.longitude)
            + String(
                format: ";viewportWidth:%.1f;viewportHeight:%.1f",
                mapView.bounds.width, mapView.bounds.height)
            + ";panCallbacks:\(panCallbacks);panMaxGapMs:\(maxPanCallbackGapMilliseconds)"
            + ";gestureFrames:\(gestureFrameProbe.frames);gestureMaxFrameGapMs:\(Int(gestureFrameProbe.maximumGapMilliseconds))"
            + ";covered:\(builtRect.contains(mapView.visibleMapRect) ? 1 : 0)"
            + ";annotationViews:\(mapView.annotations.count)"
    }

    func updateBasemapStatus(on mapView: MKMapView) {
        guard let status else { return }
        let fields = (status.text ?? "").split(separator: ";").filter {
            !$0.hasPrefix("basemapMuted:")
        }
        status.text =
            fields.joined(separator: ";")
            + ";basemapMuted:\((mapView.preferredConfiguration as? MKStandardMapConfiguration)?.emphasisStyle == .muted ? 1 : 0)"
    }
}

/// Display-link delivery measures main-run-loop stalls during gestures.
@MainActor
final class MapGestureFrameProbe {
    @MainActor private final class Target: NSObject {
        weak var probe: MapGestureFrameProbe?
        init(_ probe: MapGestureFrameProbe) { self.probe = probe }
        @objc func tick(_ link: CADisplayLink) {
            guard let probe else { link.invalidate(); return }
            probe.tick()
        }
    }

    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval?
    private(set) var frames = 0
    private(set) var maximumGapMilliseconds = 0.0

    func start() {
        guard link == nil else { return }
        lastTick = nil
        let link = CADisplayLink(target: Target(self), selector: #selector(Target.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        guard link != nil else { return }
        link?.invalidate()
        link = nil
        lastTick = nil
    }

    private func tick() {
        let now = CACurrentMediaTime()
        if let lastTick {
            maximumGapMilliseconds = max(maximumGapMilliseconds, (now - lastTick) * 1_000)
        }
        lastTick = now
        frames += 1
    }
}
#endif

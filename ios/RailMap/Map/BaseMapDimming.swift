import MapKit
import UIKit
#if DEBUG
import RailPresentation
#endif

/// A light wash over Apple's basemap so the railway reads first.
///
/// MapKit has no switch for roads or for Apple's own rail lines, and the muted
/// emphasis greys the whole map, place names included. Instead one world-sized
/// translucent overlay sits at `.aboveRoads`: over Apple's roads, land, water
/// and rail lines, under Apple's labels and road shields (MapKit draws those
/// later) and under our railway, which is the Metal sibling above this
/// MKMapView (`MetalRailHostView`). Compared on the Mac build on
/// 2026-11-26 at 15/25/35/50 %; the user chose 15 % against the standard
/// (Explore) basemap. On 2026-12-12 the presentation target became Apple
/// Maps Transit mode (Phase T): at matched Tokyo city framing the dominant
/// dark-mode land colour is Explore (55,73,94) vs Transit (35,48,71), i.e.
/// Transit sits at ~0.65x Explore on R/G and ~0.76x on water, where the
/// 15 % wash left JTM at exactly 0.85x Explore (45,61,80). 30 % is the
/// balanced equivalent across land and water samples (see
/// `ios/docs/transit-mode-style-2026-12-12.md` §T.3); labels and road
/// shields stay above the wash, so place names keep their contrast.
///
/// The wash is black in dark mode and white in light mode, so it always moves
/// the basemap toward its own background rather than tinting it.
enum BaseMapDimming {
    /// Opacity of the wash. DEBUG builds can override it with
    /// `RAILMAP_UI_TEST_BASEMAP_SCRIM=0…1` (0 turns it off) to compare levels.
    static let alpha: CGFloat = {
        #if DEBUG
        if let raw = UITestLaunchConfiguration.current.environment["RAILMAP_UI_TEST_BASEMAP_SCRIM"],
           let value = Double(raw) {
            return CGFloat(min(max(value, 0), 1))
        }
        #endif
        return 0.30
    }()

    final class Overlay: NSObject, MKOverlay {
        let coordinate = CLLocationCoordinate2D(latitude: 0, longitude: 0)
        let boundingMapRect = MKMapRect.world
        func canReplaceMapContent() -> Bool { false }
    }

    final class Renderer: MKOverlayRenderer {
        /// Written on the main thread by `apply(dark:)`, read by MapKit's tile
        /// threads in `draw`, so it sits behind a lock.
        private let lock = NSLock()
        private var color: CGColor

        init(overlay: Overlay, dark: Bool) {
            color = BaseMapDimming.color(dark: dark)
            super.init(overlay: overlay)
        }

        func apply(dark: Bool) {
            let next = BaseMapDimming.color(dark: dark)
            lock.lock()
            let changed = next != color
            if changed { color = next }
            lock.unlock()
            if changed { setNeedsDisplay() }
        }

        override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
            lock.lock()
            let fill = color
            lock.unlock()
            context.setFillColor(fill)
            context.fill(rect(for: mapRect))
        }
    }

    private static func color(dark: Bool) -> CGColor {
        (dark ? UIColor.black : UIColor.white).withAlphaComponent(alpha).cgColor
    }

    @MainActor static func install(on mapView: MKMapView) {
        guard alpha > 0 else { return }
        mapView.addOverlay(Overlay(), level: .aboveRoads)
    }

    @MainActor static func renderer(for overlay: any MKOverlay, on mapView: MKMapView) -> MKOverlayRenderer? {
        guard let overlay = overlay as? Overlay else { return nil }
        return Renderer(overlay: overlay,
                        dark: mapView.traitCollection.userInterfaceStyle == .dark)
    }

    /// MapKit recolours its own tiles on a light/dark switch; the wash does not.
    @MainActor static func appearanceChanged(on mapView: MKMapView) {
        let dark = mapView.traitCollection.userInterfaceStyle == .dark
        for overlay in mapView.overlays(in: .aboveRoads) where overlay is Overlay {
            (mapView.renderer(for: overlay) as? Renderer)?.apply(dark: dark)
        }
    }
}

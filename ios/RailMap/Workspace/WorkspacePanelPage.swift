import RailPresentation
import SwiftUI
import UIKit

/// The panel's layout boundary. The header stays top-aligned at the compact
/// stop. Content stays mounted in the remaining viewport, preserving scroll
/// position and revealing existing rows immediately as the sheet grows.
struct WorkspacePanelPage<Header: View, Content: View>: View {
    #if os(iOS) && !targetEnvironment(macCatalyst)
    @Environment(\.railTabsCovered) private var covered
    #endif
    @ViewBuilder var header: () -> Header
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            header().layoutPriority(1).railLevel(.chrome)
            WorkspacePanelViewport(content: content()).railLevel(.content)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .scrollContentBackground(.hidden)
        .railPanelViewport()
        .background(TabHostTransparency())
        #if os(iOS) && !targetEnvironment(macCatalyst)
        .allowsHitTesting(!covered)
        .accessibilityHidden(covered)
        #endif
    }
}

/// Takes the proposed height so intrinsic content cannot push the header out
/// of a compact sheet. Measuring only here does not feed back into detents.
/// The system tab bar supplies the bottom edge: transparent glass over the
/// menu on iOS 26+, and a solid bar with the page laid out above it earlier.
/// The viewport still draws under that glass. Only scroll content receives
/// the measured obstruction, so its final row can move clear of the bar.
private struct WorkspacePanelViewport<Content: View>: View {
    let content: Content
    @Environment(PanelMorph.self) private var morph: PanelMorph?
    @State private var tabBarOcclusion: CGFloat = 0
    #if os(iOS) && !targetEnvironment(macCatalyst)
    @Environment(\.fixedWorkspaceTabs) private var fixedTabs
    #else
    private let fixedTabs = false
    #endif

    var body: some View {
        GeometryReader { geometry in
            // Compact shows only the header, even when fractional sheet
            // geometry leaves a strip above the system bar. Keep the page
            // mounted throughout resizing so its scroll position survives.
            // TabView consumes its outer inset. Its page scroll views still
            // extend behind the strip and need that height in their range.
            #if os(iOS) && !targetEnvironment(macCatalyst)
            let occlusion = fixedTabs ? BottomChromeMetrics.fixedTabHeight : tabBarOcclusion
            #else
            let occlusion = tabBarOcclusion
            #endif
            let clearance = SystemTabBarScrollClearance(occlusion: occlusion)
            let showsContent = morph?.stage != .compact
                && geometry.size.height - clearance.bottomMargin > 1
            content
                .frame(
                    width: geometry.size.width,
                    height: geometry.size.height,
                    alignment: .top)
                .modifier(clearance)
                #if targetEnvironment(macCatalyst)
                // A native list can retain its previous intrinsic size for
                // one layout pass as the window tiles or exits tiling.
                .clipped()
                .contentShape(.interaction, Rectangle())
                #endif
                .railViewportHits()
                // The glass bar is transparent. Fade the mounted page in
                // over the first fifth of the drag so the collapsed sheet
                // never shows a partial search field behind the tabs.
                .opacity(min(1, max(0, (morph?.expansion ?? 1) * 5)))
                .allowsHitTesting(showsContent)
                // Disabled only AT the compact stop, not whenever compact is
                // the nearest stop: disabled rows draw at 0.35 opacity, and
                // the nearest-stop test flipped at the compact/half midpoint,
                // so a drag through it flashed the whole list dim and back.
                .disabled((morph?.expansion ?? 1) <= 0)
                .accessibilityHidden(!showsContent)
                .accessibilityElement(children: .contain)
                // Assistive focus follows the drawn viewport, including its glass overlap.
                .contentShape(.accessibility, Rectangle())
                .accessibilityIdentifier("workspaceMenuViewport")
                .modifier(TabClearanceDiagnostic(occlusion: occlusion))
                .background {
                    if #available(iOS 26.0, *), !fixedTabs {
                        SystemTabBarOcclusionReader { value in
                            if abs(value - tabBarOcclusion) > 0.5 { tabBarOcclusion = value }
                        }
                        .frame(width: geometry.size.width, height: geometry.size.height)
                    }
                }
        }
        .modifier(SystemTabBarContentEdge(fixed: fixedTabs))
    }
}

/// Content margins change the scrollable extent, not the viewport or the
/// header. Older solid tab bars already provide their own safe-area edge.
private struct SystemTabBarScrollClearance: ViewModifier {
    let occlusion: CGFloat

    var bottomMargin: CGFloat {
        if #available(iOS 26.0, *) { occlusion + 13 }
        else { 0 }
    }

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            // Reserve the 12-point gap plus one point for fractional system
            // frames, so the final card clears the floating glass by at least 12.
            content.contentMargins(.bottom, bottomMargin, for: .scrollContent)
        } else {
            content
        }
    }
}

/// Measures the public system tab bar in the viewport's coordinate space.
/// No detent depends on this value; only descendant scroll content reads it.
private struct SystemTabBarOcclusionReader: UIViewControllerRepresentable {
    let report: @MainActor (CGFloat) -> Void

    func makeUIViewController(context: Context) -> Probe { Probe(report: report) }

    func updateUIViewController(_ controller: Probe, context: Context) {
        controller.report = report
        controller.requestMeasurement()
    }

    @MainActor
    final class Probe: UIViewController {
        var report: @MainActor (CGFloat) -> Void
        private var measurementScheduled = false
        private var lastReported: CGFloat?

        init(report: @escaping @MainActor (CGFloat) -> Void) {
            self.report = report
            super.init(nibName: nil, bundle: nil)
        }

        required init?(coder: NSCoder) { nil }

        override func loadView() {
            let measurementView = MeasurementView()
            measurementView.requestMeasurement = { [weak self] in self?.requestMeasurement() }
            view = measurementView
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
            view.isAccessibilityElement = false
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            requestMeasurement()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            requestMeasurement()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            requestMeasurement()
        }

        override func viewSafeAreaInsetsDidChange() {
            super.viewSafeAreaInsetsDidChange()
            requestMeasurement()
        }

        private final class MeasurementView: UIView {
            var requestMeasurement: (() -> Void)?
            override func didMoveToWindow() {
                super.didMoveToWindow()
                requestMeasurement?()
            }
            override func layoutSubviews() {
                super.layoutSubviews()
                requestMeasurement?()
            }
        }

        func requestMeasurement() {
            guard !measurementScheduled else { return }
            measurementScheduled = true
            // Read after UIKit finishes this layout pass. The weak capture
            // leaves no pending callback retaining a removed tab page.
            Task { @MainActor [weak self] in
                await Task.yield()
                guard let self else { return }
                self.measurementScheduled = false
                self.measure()
            }
        }

        private func measure() {
            guard let window = view.window, view.bounds.height > 0 else { return }
            guard let tabBar = tabBarController?.tabBar, tabBar.window === window else { return }
            let barFrame = view.convert(tabBar.bounds, from: tabBar)
            #if DEBUG
            if UITestLaunchConfiguration.current[.tabBarProbe] == "1" {
                let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("tab-bar-probe.txt")
                let detail = "viewport=\(view.bounds) windowRect=\(view.convert(view.bounds, to: window)) controller=\(String(describing: tabBarController)) bar=\(barFrame)\n"
                try? detail.write(to: url, atomically: true, encoding: .utf8)
            }
            #endif
            let overlapsHorizontally = barFrame.maxX > view.bounds.minX
                && barFrame.minX < view.bounds.maxX
            let occlusion = tabBar.isHidden || !overlapsHorizontally ? 0
                : min(view.bounds.height, max(0, view.bounds.maxY - barFrame.minY))
            guard lastReported.map({ abs($0 - occlusion) > 0.5 }) ?? true else { return }
            lastReported = occlusion
            report(occlusion)
        }
    }
}

/// iOS 26+ lays tab content edge to edge under the transparent system bar.
/// Earlier systems keep the page in the safe area, above their solid bar.
private struct SystemTabBarContentEdge: ViewModifier {
    let fixed: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !fixed {
            content.ignoresSafeArea(edges: .bottom)
        } else {
            content
        }
    }
}

/// Both native glass and the older material need clear tab content.
/// Stop at the tab controller. Never clear an unrelated window or the bar.
struct TabHostTransparency: UIViewRepresentable {
    #if os(iOS) && !targetEnvironment(macCatalyst)
    @Environment(\.railTabsCovered) private var covered
    #endif
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ uiView: Probe, context: Context) {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        uiView.setCovered(covered)
        #endif
    }

    final class Probe: UIView {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        private weak var tabBar: UITabBar?
        private weak var tabHost: UIView?
        private var covered = false

        // UIKit also exposes the covered collection and search field.
        // Hide their accessibility container without disabling the shared
        // gesture host or removing the source list during the X spring.
        func setCovered(_ value: Bool) {
            covered = value
            tabHost?.accessibilityElementsHidden = value
            tabBar?.isUserInteractionEnabled = !value
            tabBar?.accessibilityElementsHidden = value
        }
        #endif

        override func didMoveToWindow() {
            super.didMoveToWindow()
            isUserInteractionEnabled = false
            var host = superview
            while let current = host, !(current.next is UITabBarController) {
                host = current.superview
            }
            guard let host else { return }
            #if os(iOS) && !targetEnvironment(macCatalyst)
            tabHost = host
            tabBar = (host.next as? UITabBarController)?.tabBar
            setCovered(covered)
            #endif
            var view = superview
            while let current = view {
                current.backgroundColor = .clear
                if current === host { break }
                view = current.superview
            }
        }
    }
}


#if os(iOS) && !targetEnvironment(macCatalyst)
extension EnvironmentValues {
    @Entry var railTabsCovered = false
}
#endif

import SwiftUI

/// A selection can arrive in an animated transaction from a parent panel.
/// Isolate that update only. The card overlay and its spring are outside the tab host.
private nonisolated func selectWithoutMotion(_ transaction: inout Transaction) {
    transaction.animation = nil
    transaction.disablesAnimations = true
}

/// Keep the native tab host mounted as the trip overlay covers its controls.
struct WorkspaceTabs: View {
    @Binding var selection: WorkspaceTab
    let page: (WorkspaceTab) -> WorkspacePage
    @Environment(AppLocalization.self) private var localization

    var body: some View { systemTabs }

    @ViewBuilder private var systemTabs: some View {
        if #available(iOS 18.0, *) {
            modernTabs.modifier(SystemSheetTabSurface())
        } else {
            legacyTabs.modifier(SystemSheetTabSurface())
        }
    }

    @available(iOS 18.0, *)
    private var modernTabs: some View {
        TabView(selection: ($selection).railTraced("TabView")) {
            ForEach(WorkspaceTab.destinations) { tab in
                Tab(title(tab), systemImage: tab.systemImage, value: tab) {
                    page(tab)
                }
            }
            // The separate, prominent search-role button, used as Add trip:
            // selecting it opens the add menu (the workspace puts the
            // selection back). See `WorkspaceTab.add`.
            Tab(title(.add), systemImage: WorkspaceTab.add.systemImage,
                value: WorkspaceTab.add, role: .search) { Color.clear }
        }
        // Three destinations — Upcoming, History, Stats — and Add trip.
        .tabViewStyle(.tabBarOnly)
        .railPersistentTabBar()
        .transaction(value: selection, selectWithoutMotion)
        #if os(iOS) && !targetEnvironment(macCatalyst)
        .sensoryFeedback(.selection, trigger: selection)
        #endif
        .environment(\.locale, localization.locale)
    }

    private var legacyTabs: some View {
        TabView(selection: ($selection).railTraced("TabView")) {
            ForEach(WorkspaceTab.destinations) { tab in
                page(tab)
                    .tabItem { Label(title(tab), systemImage: tab.systemImage) }
                    .tag(tab)
            }
            Color.clear
                .tabItem { Label(title(.add), systemImage: WorkspaceTab.add.systemImage) }
                .tag(WorkspaceTab.add)
        }
        .transaction(value: selection, selectWithoutMotion)
        #if os(iOS) && !targetEnvironment(macCatalyst)
        .sensoryFeedback(.selection, trigger: selection)
        #endif
        .environment(\.locale, localization.locale)
    }

    private func title(_ tab: WorkspaceTab) -> String {
        localization.text(tab.tabLocalizationKey, fallback: tab.tabFallbackName)
    }
}

#if DEBUG && os(iOS) && !targetEnvironment(macCatalyst)
/// Every resident page can observe the same UITabBar. Sample it just once
/// per cover interval, without installing a replacement bar or extra view.
@MainActor
final class TripBarProbe: NSObject {
    private static let monitored = ProcessInfo.processInfo.arguments.contains("-probeTripBar")
    private static var active: [ObjectIdentifier: TripBarProbe] = [:]
    private weak var bar: UITabBar?
    private var link: CADisplayLink?
    private var initial = CGRect.zero
    private var drift: CGFloat = 0
    private var samples = 0
    private var interrupted = false

    static func sampleCoverage(_ covered: Bool, on bar: UITabBar?) {
        guard monitored, let bar else { return }
        let id = ObjectIdentifier(bar)
        if covered {
            guard active[id] == nil, let window = bar.window else { return }
            let probe = TripBarProbe()
            active[id] = probe
            probe.bar = bar
            probe.initial = bar.convert(bar.bounds, to: window)
            bar.accessibilityValue = nil
            let link = CADisplayLink(target: probe, selector: #selector(TripBarProbe.sampleFrame))
            probe.link = link
            link.add(to: .main, forMode: .common)
        } else {
            active[id]?.finish()
        }
    }

    private func finish() {
        link?.invalidate()
        link = nil
        Self.active = Self.active.filter { $0.value !== self }
        bar?.accessibilityValue = "frames=\(samples) driftPixels=\(Int(ceil(drift))) hidden=\(interrupted)"
    }

    @objc private func sampleFrame() {
        guard let bar, let window = bar.window else {
            interrupted = true
            finish()
            return
        }
        samples += 1
        let visible = bar.layer.presentation() ?? bar.layer
        let root = window.layer.presentation() ?? window.layer
        let rect = visible.convert(visible.bounds, to: root)
        drift = max(drift, window.screen.scale * max(abs(rect.minX - initial.minX),
            abs(rect.maxX - initial.maxX), abs(rect.minY - initial.minY), abs(rect.maxY - initial.maxY)))
        var ancestor: CALayer? = visible
        while let item = ancestor {
            if item.isHidden || item.opacity < 0.99 { interrupted = true }
            ancestor = item.superlayer
        }
    }
}
#endif

/// One native TabView owns Duo's bar region; each page owns its navigation stack.
/// The map is a stable background; changing tabs only selects card content.
@available(iOS 27.1, *)
struct DuoWorkspaceShell<MapContent: View, Panel: View, Controls: ToolbarContent>: View {
    @Binding var selection: WorkspaceTab
    @ViewBuilder var map: () -> MapContent
    var usesKeyboardMenu: Bool
    var preservesMenuBounds: Bool
    var containerWidth: CGFloat
    @ViewBuilder var panel: (WorkspaceTab, CGSize, EdgeInsets) -> Panel
    @ToolbarContentBuilder var controls: () -> Controls
    @Environment(AppLocalization.self) private var localization
    @State private var menuBounds: CGRect?
    @State private var measuredContainerWidth: CGFloat?
    @State private var menuSafeInsets = EdgeInsets()

    var body: some View {
        TabView(selection: ($selection).railTraced("TabView")) {
            ForEach(WorkspaceTab.destinations) { tab in
                Tab(title(tab), systemImage: tab.systemImage, value: tab) { contentPage(tab) }
            }
            Tab(title(.add), systemImage: WorkspaceTab.add.systemImage,
                value: WorkspaceTab.add, role: .search) { Color.clear }
        }
        .tabViewStyle(.tabBarOnly)
        .railPersistentTabBar()
        .railDuoTabPriority()
        .toolbar(usesKeyboardMenu ? .hidden : .visible, for: .tabBar)
        .background { map() }
        .transaction(value: selection, selectWithoutMotion)
        #if os(iOS) && !targetEnvironment(macCatalyst)
        .sensoryFeedback(.selection, trigger: selection)
        #endif
        .environment(\.locale, localization.locale)
    }

    private func contentPage(_ tab: WorkspaceTab) -> some View {
        NavigationStack {
            ZStack {
                Color.clear
                    .background(TabHostTransparency())
                    .allowsHitTesting(false)
                // The field and toolbar belong to the selected tab's native
                // navigation controller, which owns keyboard compression.
                GeometryReader { safeGeometry in
                    let vertical = safeGeometry.safeAreaInsets.trailing > WorkspaceMenuMetrics.touchSide
                    GeometryReader { geometry in
                        let current = geometry.frame(in: .global)
                        let preserves = preservesMenuBounds && measuredContainerWidth == containerWidth
                        let bounds = preserves ? menuBounds ?? current : current
                        panel(tab, bounds.size, preserves
                              ? menuSafeInsets : geometry.safeAreaInsets)
                            .frame(width: bounds.width, height: bounds.height)
                            .offset(x: bounds.minX - current.minX,
                                    y: bounds.minY - current.minY)
                            .onChange(of: current, initial: true) { _, frame in
                                guard tab == selection, !preserves else { return }
                                menuBounds = frame
                                menuSafeInsets = geometry.safeAreaInsets
                                measuredContainerWidth = containerWidth
                            }
                            .onChange(of: containerWidth) { _, width in
                                guard tab == selection else { return }
                                menuBounds = current
                                menuSafeInsets = geometry.safeAreaInsets
                                measuredContainerWidth = width
                            }
                    }
                        .ignoresSafeArea(.container, edges: vertical ? .bottom : [])
                        .padding(.bottom, vertical ? 0 : max(0, BottomChromeMetrics.compactTabBand
                            - safeGeometry.safeAreaInsets.bottom))
                }
                // Keep the docked menu's geometry independent of keyboard
                // avoidance; the native navigation toolbar still compresses.
                .ignoresSafeArea(.keyboard, edges: .bottom)
            }
            .toolbar { controls() }
            .railInlineNavigation()
            .railDuoTabPriority()
        }
    }

    private func title(_ tab: WorkspaceTab) -> String {
        localization.text(tab.tabLocalizationKey, fallback: tab.tabFallbackName)
    }
}

private struct PanelHeaderStacksActionsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var railPanelHeaderStacksActions: Bool {
        get { self[PanelHeaderStacksActionsKey.self] }
        set { self[PanelHeaderStacksActionsKey.self] = newValue }
    }
}

extension View {
    @ViewBuilder
    func railDuoTabPriority() -> some View {
#if targetEnvironment(macCatalyst)
        self
#else
        if #available(iOS 27.1, *) {
            toolbarVerticalCompressionBehavior(.prefersTabBar)
        } else {
            self
        }
#endif
    }

    /// Detect the display capability once. Container geometry, rather than
    /// hinge angle or pose, continues to determine all layout dimensions.
    @ViewBuilder
    func railObserveHingedDisplay(_ available: @escaping () -> Void) -> some View {
#if targetEnvironment(macCatalyst)
        self
#else
        if #available(iOS 27.1, *) {
            onHingeChange { _, context in
                if context.hinge != nil { available() }
            }
        } else {
            self
        }
#endif
    }
}

/// A workspace destination's page, mounted rather than composed.
///
/// Deliberately NOT generic, and that is the whole of it: a generic wrapper
/// would still name the page in its own type, and it is the type that costs.
/// The closure is what defers the page, and `AnyView` is what stops the tab
/// bar's type from naming it. See `RailWorkspaceView.page(_:stage:headerExpansion:content:)`
/// for the crash both halves answer.
struct WorkspacePage: View {
    let build: () -> AnyView

    var body: some View { build() }
}

import SwiftUI

/// A selection can arrive in an animated transaction from a parent panel.
/// Isolate that update only. The card overlay and its spring are outside the tab host.
private nonisolated func selectWithoutMotion(_ transaction: inout Transaction) {
    transaction.animation = nil
    transaction.disablesAnimations = true
}

/// TabView keeps each page resident. On glass systems the selection lens
/// magnifies and lifts the icons even when the transaction has no animation.
struct WorkspaceTabs: View {
    @Binding var selection: WorkspaceTab
    let page: (WorkspaceTab) -> WorkspacePage
    @Environment(AppLocalization.self) private var localization

    var body: some View {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        if #available(iOS 26.0, *) {
            GeometryReader { geometry in
                // Keep the page's scroll reservation independent of the glass
                // capsule. Match its bottom gap to the panel's side insets.
                let bottom = geometry.safeAreaInsets.bottom
                modernTabs
                    .environment(\.fixedWorkspaceTabs, true)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        FixedWorkspaceTabs(selection: $selection, titles: WorkspaceTab.allCases.map(title))
                            .offset(y: max(0, bottom - RailSpacing.screenInset))
                    }
            }
            // Measure the whole sheet. The nested TabView has already lost
            // the fixed bar's safe-area reservation at the half stop.
            .modifier(SystemSheetTabSurface())
        } else {
            systemTabs
        }
        #else
        systemTabs
        #endif
    }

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
                    #if os(iOS) && !targetEnvironment(macCatalyst)
                    if #available(iOS 26.0, *) { page(tab).toolbar(.hidden, for: .tabBar) }
                    else { page(tab) }
                    #else
                    page(tab)
                    #endif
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

#if os(iOS) && !targetEnvironment(macCatalyst)
extension EnvironmentValues {
    @Entry var fixedWorkspaceTabs = false
}

@available(iOS 26.0, *)
private struct FixedWorkspaceTabs: View {
    @Binding var selection: WorkspaceTab
    let titles: [String]
    @Environment(\.railTabsCovered) private var covered

    var body: some View {
        // The card mask covers the stationary bar. Never detach the glass
        // or its UIKit children when only input ownership changes.
        TabButtons(selection: $selection, titles: titles, covered: covered)
            .padding(4)
            .glassEffect(.regular, in: .capsule)
            .allowsHitTesting(!covered)
            .accessibilityHidden(covered)
            .frame(maxWidth: 540)
            .frame(height: BottomChromeMetrics.fixedTabHeight)
            .padding(.horizontal, RailSpacing.screenInset)
    }

    private struct TabButtons: UIViewRepresentable {
        @Binding var selection: WorkspaceTab
        let titles: [String]
        let covered: Bool

        // Keep the tab-bar accessibility container and fixed button geometry.
        final class Bar: UITabBar {
            let stack = UIStackView()
            var selectedTab: WorkspaceTab?
            var labels: [String] = []
            #if DEBUG
            private var probe: CADisplayLink?
            private var initial = CGRect.zero
            private var drift: CGFloat = 0
            private var samples = 0
            private var interrupted = false
            private let monitored = ProcessInfo.processInfo.arguments.contains("-probeTripBar")

            func sampleCoverage(_ covered: Bool) {
                guard monitored, covered != (probe != nil), let window else { return }
                if covered {
                    initial = convert(bounds, to: window)
                    samples = 0
                    drift = 0
                    interrupted = false
                    let link = CADisplayLink(target: self, selector: #selector(sampleFrame))
                    link.add(to: .main, forMode: .common)
                    probe = link
                } else {
                    probe?.invalidate()
                    probe = nil
                    accessibilityValue = "frames=\(samples) driftPixels=\(Int(ceil(drift))) hidden=\(interrupted)"
                }
            }

            @objc private func sampleFrame() {
                guard let window else {
                    probe?.invalidate()
                    probe = nil
                    return
                }
                samples += 1
                let visible = layer.presentation() ?? layer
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
            #endif
            override func layoutSubviews() {
                super.layoutSubviews()
                stack.frame = bounds
            }
        }

        // Keep the glass and its UIKit contents mounted underneath the
        // expanding card. Only event routing changes while covered.
        final class BarHost: UIView {
            let bar = Bar()
            override func layoutSubviews() {
                super.layoutSubviews()
                bar.frame = bounds
            }
        }

        func makeUIView(context: Context) -> BarHost {
            let host = BarHost()
            let bar = host.bar
            host.addSubview(bar)
            let appearance = UITabBarAppearance()
            appearance.configureWithTransparentBackground()
            bar.standardAppearance = appearance
            bar.scrollEdgeAppearance = appearance
            let stack = bar.stack
            bar.addSubview(stack)
            stack.distribution = .fillEqually
            for tab in WorkspaceTab.allCases {
                let button = UIButton(type: .custom)
                button.addAction(UIAction { _ in
                    #if DEBUG
                    RailTrace.record("UIAction", tab.rawValue)
                    #endif
                    selection = tab
                }, for: .touchUpInside)
                stack.addArrangedSubview(button)
            }
            return host
        }

        func sizeThatFits(_ proposal: ProposedViewSize, uiView: BarHost, context: Context) -> CGSize? {
            guard let width = proposal.width, let height = proposal.height else { return nil }
            return CGSize(width: width, height: height)
        }

        func updateUIView(_ host: BarHost, context: Context) {
            let bar = host.bar
            #if DEBUG
            bar.sampleCoverage(covered)
            #endif
            host.isUserInteractionEnabled = !covered
            host.accessibilityElementsHidden = covered
            bar.isUserInteractionEnabled = !covered
            bar.accessibilityElementsHidden = covered
            bar.stack.accessibilityElementsHidden = covered
            for button in bar.stack.arrangedSubviews {
                button.isUserInteractionEnabled = !covered
                button.isAccessibilityElement = !covered
                button.accessibilityElementsHidden = covered
            }
            guard bar.selectedTab != selection || bar.labels != titles else { return }
            bar.selectedTab = selection
            bar.labels = titles
            let stack = bar.stack
            UIView.performWithoutAnimation {
                for (index, tab) in WorkspaceTab.allCases.enumerated() {
                    guard let button = stack.arrangedSubviews[index] as? UIButton else { continue }
                    let active = selection == tab
                    var style = UIButton.Configuration.plain()
                    style.title = titles[index]
                    style.titleLineBreakMode = .byTruncatingTail
                    style.titleTextAttributesTransformer = .init { attributes in
                        var result = attributes
                        result.font = AppTypographyPolicy.preferredFont(forTextStyle: .caption2)
                        return result
                    }
                    style.image = UIImage(systemName: tab.systemImage, withConfiguration: UIImage.SymbolConfiguration(textStyle: .title3))
                    style.imagePlacement = .top
                    style.contentInsets = .zero
                    style.baseForegroundColor = active ? .tintColor : .label
                    style.background.backgroundColor = active ? .tertiarySystemFill : .clear
                    style.cornerStyle = .capsule
                    button.configuration = style
                    button.accessibilityTraits = active ? [.button, .selected] : .button
                }
            }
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

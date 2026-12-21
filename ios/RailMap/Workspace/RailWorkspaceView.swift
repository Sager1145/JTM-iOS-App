import CoreLocation
import MapKit
import RailCore
import RailApplication
import RailPresentation
import SwiftUI
import UniformTypeIdentifiers
import UIKit

#if targetEnvironment(macCatalyst)
/// Catalyst can create a new scene on a cold launch without restoring its
/// SceneStorage. A single-window session may recover just the open card.
/// Never seed another window in this process or copy state between stores.
struct TripLaunchBookmark {
    private static let key = "workspace.lastSingleWindowTrip"
    private static let launch = UUID()
    let defaults: UserDefaults
    var process = Self.launch

    struct Card: Codable, Equatable {
        let id: String
        let fromMap: Bool
    }

    private struct Record: Codable {
        let process: UUID
        let card: Card
    }

    func remember(_ card: Card?, singleWindow: Bool) {
        guard singleWindow, let card else {
            defaults.removeObject(forKey: Self.key)
            return
        }
        defaults.set(try? JSONEncoder().encode(Record(process: process, card: card)), forKey: Self.key)
    }

    func previousLaunch(singleWindow: Bool) -> Card? {
        guard singleWindow, let data = defaults.data(forKey: Self.key),
              let record = try? JSONDecoder().decode(Record.self, from: data),
              record.process != process else { return nil }
        return record.card
    }
}
#endif

/// Resident map workspace with a resizable panel in tall windows and a docked card in wide windows.
/// Journey sheets preserve the source menu's filters and selection. JourneyPresentationResolver owns action priority.
struct RailWorkspaceView: View {
    /// Read for one reason: `PanelHeader` drops its subtitle in a short
    /// window at an accessibility text size, and the compact stop must not
    /// reserve a row for a line that is not drawn. See ``compactHeaderRows``.
    @Environment(AppLocalization.self) private var localization
    @Environment(PresentationHost.self) private var presentationHost
    @Environment(TripHideFilter.self) private var tripHide
    @Environment(DisplaySettings.self) private var displaySettings
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.colorScheme) private var colorScheme

    @Bindable var store: RailNetworkStore
    @Bindable var itineraries: ItineraryStore
    @Bindable var library: RideLibrary
    @Environment(\.undoManager) private var undoManager
    @Bindable var riddenRoutes: RiddenRouteStore
    @Bindable var controller: RailMapController
    /// §5.3's numbers, computed once for the whole app.
    @Bindable var statistics: MileageStatisticsStore
    /// Which region Upcoming, All Journeys and the statistics are scoped to.
    /// `nil` is 全部 — see `StatisticsView.region`.
    @Binding var regionScope: Region?
    /// The statistics tab's optional Japanese area scope.
    @Binding var statisticsArea: StatisticsArea?
    /// §2.2 (revised): which of the three destinations is on top. The shell
    /// owns it because it survives every panel here.
    @Binding var selection: PrimaryTab
    /// §6.2's appearance preference. Read here because the Settings
    /// destination is presented from this view now (see `WorkspaceSheet.utility`)
    /// rather than from the shell — a controller that is already presenting
    /// the resident sheet cannot present a second one.
    @Binding var appearance: String
    @State private var query = ""
    // Only newly entered text may frame a unique result. Restoring the
    // History tab rebuilds the same search after a trip has been closed.
    @State private var pendingSearchFocus: String?
    @State private var showsGroups = false
    @State private var groupPage: JourneyGroupsPanel.Page = .library
    @State private var latestGroupAddition: String?
    /// Which list the reader is on: `.upcoming` or `.all` (History).
    /// `selection` holds `.search` while there is a query — a search over
    /// THIS list — and returns to this when the field is cleared.
    @State private var journeyMode: PrimaryTab = .upcoming
    /// What the tab bar shows. Stored rather than derived so the system tab
    /// view always binds to a plain value; kept in step with `selection`.
    @State private var tabSelection: WorkspaceTab = .upcoming
    /// The tab bar's Add trip menu (pass 3): the one home for adding trips.
    @State private var addTripMenuPresented = false
    @State private var addTripFileImporter = false
    @State private var addTripFile: URL?
    @State private var selectedDate = Dates.allDates
    /// Alerts and confirmations share one presentation slot. Independent
    /// booleans here can all become true during the same map/menu callback,
    /// which asks one hosting controller to present twice.
    @State private var dialog: WorkspaceDialog?
    /// §10.3's ⌘F target.
    @FocusState private var searchFocused: Bool
    @Environment(\.searchPreferences) private var searchPreferences
    /// Recent journey searches of the current region scope, refreshed when one is recorded.
    @State private var recentJourneySearches: [String] = []
    /// Decides when a journey search counts as recent (see `RecentSearchRecordGate`).
    @State private var recordGate = RecentSearchRecordGate()
    @State private var sheet: WorkspaceSheet?
    @State private var linePreview: RailwayLinePreview?
    /// The selection a journey card took over, and what it replaced. The card
    /// may hand it back on close only while nothing else has claimed it since.
    @State private var journeyMenuSelection: JourneyCardLease?
    @State private var tripPanelAnchor = TripFlightAnchor()
    @State private var tappedTrip: TripCardMotion?
    @State private var tripChooser: WorkspaceSheet?

    private var visibleChooser: WorkspaceSheet? {
        switch panelSheet {
        case .chooseRide: return panelSheet
        case .detail: return tripChooser
        default: return nil
        }
    }

    private func returnFromTrip() {
        guard let chooser = tripChooser else { sheet = nil; return }
        sheet = chooser
        tripChooser = nil
        tappedTrip = nil
        tripActionHeight = nil
        keepsTripSourceHeight = false
        // Popping to the chooser keeps the panel open, so sheetDidDismiss
        // will not release this trip's map selection for us.
        if let lease = journeyMenuSelection {
            journeyMenuSelection = nil
            itineraries.restoreSelection(lease.previous, ifUnchangedSince: lease.revision)
        }
    }

    private var journeyMenuOwnsSelection: Bool { journeyMenuSelection != nil }
    @State private var workspaceMenuIsSuspended = false
    @State private var hasHingedDisplay = false
    @State private var sidebarMenuHidden = false

    /// The layout the body renders, kept so host decisions made outside the
    /// body (`WorkspaceSurfacePolicy`) read the same mode the body does.
    @State private var renderedLayoutMode: WorkspaceLayoutMode = .compactOverlay

    /// Where `presented` is shown now. Always asked of the policy.
    private func surfaceHost(of presented: WorkspaceSheet) -> WorkspaceSurfaceHost {
        presented.host(mode: renderedLayoutMode, isHinged: hasHingedDisplay)
    }

    /// The open sheet, only while the panel hosts it.
    private var panelSheet: WorkspaceSheet? {
        guard let presented = sheet, surfaceHost(of: presented) == .panel else { return nil }
        return presented
    }

    /// The tabs hide for a system-hosted card; a panel-hosted one hides them
    /// itself and the dock stays where it is.
    private var hidesWorkspaceMenu: Bool {
        workspaceMenuIsSuspended || systemHostedSheetHidesMenu
    }

    private var systemHostedSheetHidesMenu: Bool {
        guard let presented = sheet, presented.hidesWorkspaceMenu else { return false }
        return surfaceHost(of: presented) == .systemSheet
    }
    /// The journey editor lives in the resident sheet, not a second presentation.
    @State private var journeyEditor: JourneyEditorLaunch?
    @State private var editorMapSelection: EditorMapSelection?
    @State private var preDraftCamera: RailMapController.DraftCamera?
    #if targetEnvironment(macCatalyst)
    private struct EditorReturnCard {
        let sheet: WorkspaceSheet
        let lease: JourneyCardLease?
        let revision: Int
    }
    @State private var editorReturnCard: EditorReturnCard?
    @SceneStorage("workspace.openTrip") private var openTripID: String?
    @SceneStorage("workspace.openTripStore") private var openTripStore: String?
    @SceneStorage("workspace.openTripFromMap") private var openTripFromMap = false
    @State private var didRestoreTrip = false

    private var sceneStoreID: String {
        #if DEBUG
        DevStorage.launchID ?? "shared"
        #else
        "shared"
        #endif
    }

    private var launchBookmark: TripLaunchBookmark? {
        #if DEBUG
        if let store = DevStorage.launchID {
            guard let id = UUID(uuidString: store),
                  let suite = UserDefaults(suiteName: "UITestStores.\(id.uuidString)") else { return nil }
            return TripLaunchBookmark(defaults: suite)
        }
        #endif
        return TripLaunchBookmark(defaults: .standard)
    }

    private var singleWindow: Bool {
        UIApplication.shared.openSessions.count == 1
    }

    private func restoreOpenTrip() {
        guard !didRestoreTrip, itineraries.loaded != nil else { return }
        didRestoreTrip = true
        let bookmark = launchBookmark
        let candidate: TripLaunchBookmark.Card?
        if openTripStore != nil {
            candidate = openTripStore == sceneStoreID
                ? openTripID.map { .init(id: $0, fromMap: openTripFromMap) } : nil
        } else {
            candidate = bookmark?.previousLaunch(singleWindow: singleWindow)
        }
        guard sheet == nil, journeyEditor == nil, dialog == nil, itineraries.selectedTrainID == nil else { return }
        guard let candidate, let train = scopedTrains.first(where: { $0.id == candidate.id }) else {
            openTripID = nil
            bookmark?.remember(nil, singleWindow: singleWindow)
            return
        }
        selection = upcomingScope.ids.contains(train.id) ? .upcoming : .all
        pick(train, fromMap: candidate.fromMap)
    }
    #endif
    @State private var comparison: EditorRouteComparison?
    @State private var comparisonHits: Set<String> = []
    @State private var comparisonStage: SheetStage?
    /// Once an editor mutation reaches the working set, retries replace this
    /// exact record instead of adding the same draft again.
    @State private var journeyEditorRecordID: String?
    @State private var journeySaveAttemptID: UUID?
    @State private var journeySaveFailureDetail: String?
    /// The composition that owns an active workspace sheet.
    ///
    /// Compact and docked layouts deliberately attach presentations to
    /// different descendants: on a phone the only controller free to present
    /// is inside the resident bottom sheet, while a docked card can present
    /// from its own tree. Replacing those descendants during a rotation also
    /// replaces the presented `RideEditorView`, including its local draft.
    /// Keep its presenter mounted until dismissal, then let the workspace
    /// adopt the window's current layout.
    @State private var presentationLayoutMode: WorkspaceLayoutMode?
    @State private var importFlow = ImportFlow()
    @State private var didRunDebugSheet = false
#if DEBUG
    // Loading another region must not reapply the starting camera mid-gesture.
    @State private var didApplyDebugCamera = false
    @State private var didSeedDebugFixtures = false
#endif
    /// The workspace's memoised answers — see ``WorkspaceDerived``.
    ///
    /// Not observable and not observed: it is a cache whose every entry is a
    /// pure function of its key, so filling one during a body evaluation
    /// invalidates nothing. It exists because this view asks the same
    /// expensive questions several times per pass, and a sheet drag is one
    /// pass per frame.
    @State private var derived = WorkspaceDerived()
    /// Memo for `metalTripTrains`' filter+cap (see there): a plain holder,
    /// not observable state, for the same reason `derived` is a class.
    @State private var metalTripMemo = MetalTripMemo()

    private final class MetalTripMemo {
        var visibility = JourneyGroupVisibility()
        var preview: JourneyGroupPreview?
        var capPriorityID: String?
        var ranking: MapTripCap.Ranking<Train>?
        var source: [Train]?
        var selectedID: String?
        var value: [Train] = []
    }
    @State private var journeySearch = JourneySearch()
    /// The dates the reader typed in — see ``ManualDates``, which owns them
    /// and their persistence.
    @State private var manualDates = ManualDates()
    @AppStorage("map-follows-selected-date") private var mapFollowsSelectedDate = false
    /// `focusZoomEnabled` — 自動縮放 for date changes. Direct journey and
    /// region picks always focus their complete extent.
    @AppStorage("auto-focus-zoom") private var autoFocusZoom = false
    /// 設定 › 啟動地圖範圍 — what the map opens on, when the reader would
    /// rather say than have the app infer. See ``LaunchMapScope`` and
    /// ``launchExtent``; `SettingsView.launchScopeSection` is the other end.
    @AppStorage("launch-map-scope") private var launchScope = LaunchMapScope.auto.rawValue
    /// Which country 國家地區 means. Kept apart from the mode so that a trip
    /// through 全球 and back does not forget it.
    @AppStorage("launch-map-region") private var launchScopeRegion = Region.jp.rawValue
    /// Where the resident sheet is resting, as a STAGE rather than as a
    /// `PresentationDetent`.
    ///
    /// The detent is derived from this (see ``detentBinding(_:)``) and never
    /// stored, because two of the three detents are `.height()` values
    /// computed from the window: a stored detent would be a number from the
    /// previous window size, and a detent that is not in the set the sheet was
    /// given is a detent SwiftUI silently replaces.
    @State private var stageSelection: SheetStage = Self.launchStage
    /// The stage a panel popup raised from `.compact`, restored when it closes.
    @State private var stageBeforePopup: SheetStage?
    #if os(iOS) && !targetEnvironment(macCatalyst)
    @State private var stageBeforeNotePick: SheetStage?
    #endif
    /// A panel popup shows a surface of its own; the workspace Esc stands down.
    @State private var panelNestedSurface = false
    @State private var keepsTripSourceHeight = false
    @State private var tripActionHeight: CGFloat?
    @State private var tripHeaderHeight: CGFloat = 0
    private var tripMinimum: CGFloat? {
        guard case .detail = panelSheet, journeyEditor == nil else { return nil }
        return tripActionHeight
    }

    /// The live shape of the menu panel — see ``PanelMorph``. Shared by both
    /// compositions so `PanelHeader`, `RideCard` and `WorkspacePanelPage` read
    /// one number no matter which layout is driving it.
    @State private var panelMorph = PanelMorph(
        stage: Self.launchStage,
        expansion: Self.launchStage == .compact ? 0 : 1)

    /// Which stop the sheet opens at.
    ///
    /// `.medium` in the app. The environment override exists because the sheet
    /// is resized by dragging and there is no way to drive a drag from a
    /// screenshot harness — the same reason `RAILMAP_UI_TEST_SELECT` exists.
    /// Read once, and only in a debug build.
    private static var launchStage: SheetStage {
        #if DEBUG
        switch UITestLaunchConfiguration.current[.stage] {
        case "compact": return .compact
        case "expanded": return .expanded
        default: return .medium
        }
        #else
        return .medium
        #endif
    }
    /// Retains the sheet's measurement across layout changes without making
    /// every drag sample invalidate the workspace and its map inputs.
    @State private var sheetMeasurements = ResidentSheetMeasurements()

    @State private var lastOpenDockStage: SheetStage = .medium
    /// The scene commands call back into whichever layout is on screen.
    @State private var panelCommandContext: PanelCommandContext?
    @State private var railCommands = RailCommandBridge()
    private enum TripUtility: String, Identifiable {
        case settings, layers, info
        var id: String { rawValue }
    }
    @State private var tripUtility: TripUtility?

    /// How tall the map's control rail actually draws, so the fade that keeps
    /// it out from under the status bar knows where its top edge is. See
    /// `mapLayout`'s `railFade`.
    @State private var railHeight: CGFloat = 0

    /// §13's haptics, and only where they earn a place.
    ///
    /// The app had none at all. These three are the moments Apple's own rules
    /// name — a commit, a destructive commit, and a snap — and each fires on
    /// the CAUSAL event rather than on a state that happens to follow it, so
    /// the tap lands on the same frame as the change it belongs to. Deliberately
    /// not on every button: feedback everywhere trains a reader to feel nothing.
    ///
    /// Carries a counter because `sensoryFeedback` compares values, and two
    /// saves in a row are the same case — without it the second one is silent.
    private struct RailFeedback: Equatable {
        enum Kind { case saved, deleted, settled }
        var kind: Kind
        var count: Int
    }
    @State private var feedback: RailFeedback?

    private func signal(_ kind: RailFeedback.Kind) {
        feedback = RailFeedback(kind: kind, count: (feedback?.count ?? 0) + 1)
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// §10.1: the panel's smallest stop follows the reader's text size.
    ///
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .title2) private var headerTitleRow = WorkspaceMenuMetrics.titleRowHeight

    /// Compact reserves the same ordinary title bar used at every other stop.
    /// Every tab reserves the same subtitle slot, even when it is empty.
    private var compactHeaderRows: CGFloat {
        let row = WorkspaceMenuMetrics.headerContentHeight(
            titleRow: headerTitleRow, stacked: false, drawsSubtitle: true)
        return row + WorkspaceMenuMetrics.topInset + WorkspaceMenuMetrics.bottomInset
    }


    var body: some View {
        GeometryReader { geometry in
            let layout = WorkspaceLayoutMetrics(containerSize: geometry.size)
            let renderedMode = presentationLayoutMode ?? layout.mode

            // One state graph, two compositions. Selection, search, filters,
            // map camera, and presentation state all remain owned by
            // this view while the window crosses the breakpoint.
            Group {
                if #available(iOS 27.1, *), hasHingedDisplay {
                    hingedWorkspaceLayout(expandedDisplay: geometry.size.width >= 600,
                                          containerWidth: geometry.size.width)
                } else {
                    switch renderedMode {
                    case .compactOverlay:
                        mapLayout(in: geometry)
                    case .sideBySide:
                        sideBySideLayout(in: geometry, panelWidth: layout.sidePanelWidth)
                    }
                }
            }
            .onChange(of: renderedMode, initial: true) { _, mode in
                renderedLayoutMode = mode
            }
            .onChange(of: selection, initial: true) { _, tab in
                if tab == .stats { searchFocused = false; showsGroups = false }
                if tab == .upcoming || tab == .all { journeyMode = tab }
                let shown = listTab(for: tab)
                if tabSelection != shown { tabSelection = shown }
            }
            .onChange(of: showsGroups) { _, showing in
                #if DEBUG
                RailTrace.record("groups", showing ? "open" : "close")
                #endif
                if !showing { groupPage = .library }
            }
            .onChange(of: groupPage) { _, _ in
                latestGroupAddition = nil
                controller.cancelAutoFocus()
            }
            .onChange(of: tabSelection) { previous, tab in
                // Add trip is a button in a tab's clothing: it opens the add
                // menu and the reader stays where they were.
                if tab == .add {
                    tabSelection = previous == .add ? listTab(for: selection) : previous
                    presentAddTrip()
                    return
                }
                guard tab != listTab(for: selection) else { return }
                addTripMenuPresented = false
                switch tab {
                case .stats: selection = .stats
                case .upcoming, .history:
                    journeyMode = tab == .history ? .all : .upcoming
                    selection = currentJourneyPage
                case .add: break
                }
            }
            // Search is a state of a list, not a place: typing puts the list
            // in `.search`, clearing it restores the list.
            .onChange(of: query) { _, text in
                #if targetEnvironment(macCatalyst)
                if selection == .search, journeyEditor == nil, sheet == nil { controller.cancelAutoFocus() }
                #endif
                let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
                let empty = term.isEmpty
                pendingSearchFocus = empty || journeyEditor != nil || sheet != nil ? nil : term
                if !empty, selection == .upcoming || selection == .all { selection = .search }
                if empty, selection == .search { selection = journeyMode }
            }
            .railObserveHingedDisplay {
                if !hasHingedDisplay { hasHingedDisplay = true }
            }
            .background { phoneKeyboardShortcuts.railPassThrough() }
            // Capture the presenter as its sheet becomes active. The pin is
            // released by WorkspacePresentations' onDismiss callback, after
            // the system has actually torn the sheet down; clearing it as
            // soon as `sheet` becomes nil would remove the presenter during
            // the dismissal animation.
            .onChange(of: sheet != nil) { wasPresented, isPresented in
                guard !wasPresented, isPresented,
                      presentationLayoutMode == nil else { return }
                presentationLayoutMode = layout.mode
            }
            // The map defers a station or line tap over a panel card to the
            // double-tap window (`MapTapPolicy.defersAnswer`).
            .onChange(of: sheet.map(surfaceHost(of:)), initial: true) { _, host in
                controller.mapCardHost = host
            }
            .onChange(of: sheet?.hidesWorkspaceMenu == true) { _, hidesMenu in
                if hidesMenu {
                    searchFocused = false
                    if systemHostedSheetHidesMenu { workspaceMenuIsSuspended = true }
                }
            }
            // A panel-hosted sheet has no system dismissal callback: its
            // cleanup runs when the panel's sheet becomes nil, whichever path
            // set it (close, edit, share, delete).
            .onChange(of: panelSheet?.id) { previous, current in
                // A popup handed over to the system sheet (layout change) leaves
                // `sheet` non-nil: the system dismissal callback cleans up then.
                if previous != nil, current == nil, sheet == nil { sheetDidDismiss() }
                panelNestedSurface = false
                if panelSheet?.surfaceKind != .tripCard { tripChooser = nil }
                if current == nil {
                    tripActionHeight = nil
                    keepsTripSourceHeight = false
                }
                if previous == nil, current != nil {
                    // The hidden search field must not keep taking keystrokes.
                    searchFocused = false
                    if stageSelection == .compact {
                        // A card needs room; the compact dock shows a header only.
                        stageBeforePopup = .compact
                        stageSelection = .medium
                    }
                }
                if previous != nil, current == nil, let before = stageBeforePopup {
                    stageBeforePopup = nil
                    stageSelection = before
                }
            }
            .onChange(of: journeyEditor != nil) { wasEditing, isEditing in
                if !wasEditing, isEditing {
                    // The editor owns its draft and stop identities. Keep its
                    // presenting subtree mounted across layout breakpoints.
                    presentationLayoutMode = layout.mode
                } else if wasEditing, !isEditing, sheet == nil {
                    presentationLayoutMode = nil
                }
            }
            // The system tab bar belongs to the page inside the sheet. iOS 26+
            // draws it as transparent glass over the menu; earlier systems
            // draw a solid bar and keep the page above it. The root proxy
            // only sees the home indicator.
        }
        // Native Duo bars receive the keyboard-reduced proposal; the docked
        // menu retains its own pre-keyboard bounds in DuoWorkspaceShell.
        .ignoresSafeArea(.keyboard, edges: hasHingedDisplay ? [] : .bottom)
        .environment(itineraries)
        .environment(riddenRoutes)
        .environment(\.openShare, OpenShareAction { AnyView(shareComposer($0)) })
        .focusedSceneValue(\.railCommandBridge, railCommands)
        #if targetEnvironment(macCatalyst)
        // Restore only a card left open in this scene. The last viewed route
        // can be warmed even after X, so it cannot identify an open card.
        .onChange(of: itineraries.loaded != nil, initial: true) { _, ready in
            if ready { restoreOpenTrip() }
        }
        .onChange(of: sheet?.id) { _, _ in
            tripUtility = nil
            panelNestedSurface = false
            if case .detail(let id, let fromMap) = sheet {
                openTripStore = sceneStoreID
                openTripFromMap = fromMap
                openTripID = id
                launchBookmark?.remember(.init(id: id, fromMap: fromMap), singleWindow: singleWindow)
            } else {
                openTripID = nil
                launchBookmark?.remember(nil, singleWindow: singleWindow)
            }
        }
        #endif
        #if DEBUG
        .onChange(of: debugPanelState, initial: true) { _, state in
            #if os(iOS) && !targetEnvironment(macCatalyst)
            PanelInspector.shared.state = state
            #endif
            RailEvents.record(.navigation, state)
        }
        .onChange(of: sheet?.id) { previous, current in
            if previous != nil { RailEvents.record(.menu, "closed") }
            if current != nil { RailEvents.record(.menu, "presented") }
        }
        .onChange(of: addTripMenuPresented) { _, active in
            RailTrace.record("addMenu", active ? "open" : "close")
        }
        #endif
        #if DEBUG && os(iOS) && !targetEnvironment(macCatalyst)
        .onReceive(NotificationCenter.default.publisher(for: PanelInspector.command)) { note in
            if let action = note.object as? PanelInspector.Action { debugAction(action) }
        }
        #endif
        .onChange(of: usesTemporaryNetworkSetting, initial: true) { _, active in
            controller.useTemporaryNetworkSetting(active)
        }
        .onChange(of: railCommandRefreshKey, initial: true) { _, _ in
            installRailCommands()
        }
        // Where the map opens: the whole country the reader's first journey is
        // in. One step, and one only.
        //
        // It waits for two things and no more — an `MKMapView` to talk to, and
        // the rides to have been read. Deliberately NOT for the rail packages:
        // ``Region/networkExtent`` is a written-down box precisely so that the
        // opening view does not arrive seconds after the launch it belongs to.
        // See ``RailMapController/frameAtLaunch(_:)`` for what this replaced
        // and for the ways it declines to move a camera somebody else has.
        //
        // **A country, not the journey inside it.** A second step used to
        // follow this one, zooming from the country onto the routes of the
        // soonest upcoming day once their geometry had been read. It is gone,
        // and the argument for removing it is the argument for the whole of
        // this file's camera policy: that frame arrives when a disk read
        // finishes, which is not a moment the reader did anything at, and on a
        // small store it arrived so soon that the country was never on screen
        // at all. The opening view is a country. Everything closer than that
        // is something the reader asks for — a journey tapped, 定位, 自動縮放.
        //
        // Keyed on a cheap summary rather than on `launchExtent` itself: the
        // answer costs a pass over every ride, this key is read on every body
        // evaluation, and a sheet drag is a body evaluation per frame.
        .task(
            id: "\(controller.isMapReady)|\(launchScope)|\(launchScopeRegion)|\(launchFramingKey)"
        ) {
            guard controller.isMapReady, let launchExtent else { return }
            controller.frameAtLaunch(launchExtent)
        }
        // Restored scopes only filter content. Explicit menu picks frame the
        // complete country in selectRegion, including a repeated selection.
        .onChange(of: regionScope) { _, _ in
            controller.cancelAutoFocus()
        }
        .onChange(of: autoFocusZoom) { _, enabled in
            if !enabled { controller.cancelAutoFocus() }
        }
        .task(id: journeySearchRequest) {
            let request = journeySearchRequest
            await journeySearch.search(request, alsoNamed: localization.localizedStationNames(of:))
            if !Task.isCancelled, request.query == pendingSearchFocus, request == journeySearchRequest,
               journeySearch.days.count == 1, let matches = journeySearch.days.first?.trains,
               matches.count == 1, let match = matches.first, journeyEditor == nil, sheet == nil {
                pendingSearchFocus = nil
                #if targetEnvironment(macCatalyst)
                // A unique search result acts like a direct journey pick.
                if selection == .search { controller.requestAutoFocus(.journey(match.id), enabled: true) }
                #else
                controller.requestAutoFocus(.journey(match.id), enabled: autoFocusZoom)
                #endif
            }
        }
        .task { manualDates.load() }
#if DEBUG
        .overlay(alignment: .topLeading) {
            if RouteStressHarness.enabled {
                RouteStressHarnessPanel(itineraries: itineraries, library: library,
                                        controller: controller, selectDate: selectDate)
            }
        }
        // A headless way to put the workspace into its selected state.
        //
        // The journey menu is reached by tapping a row, and a tap is the one thing a
        // screenshot harness driving `simctl` cannot perform — so every state
        // in §5.2, including the ones that only appear when a route fails,
        // would otherwise be unreviewable outside a human session. Same shape,
        // and the same DEBUG-only reach as the other headless tasks here.
        .task(id: "\(itineraries.loaded?.trains.count ?? 0)") {
            guard let wanted = UITestLaunchConfiguration.current[.select],
                  itineraries.selectedTrainID == nil,
                  let trains = itineraries.loaded?.trains, !trains.isEmpty else { return }
            let train: Train?
            if let index = Int(wanted) {
                train = trains[min(max(index, 0), trains.count - 1)]
            } else {
                train = trains.first(where: { $0.id == wanted })
            }
            guard let train else { return }
            if UITestLaunchConfiguration.current[.tab] == nil {
                let inCurrentMapScope: Bool
                switch selection {
                case .upcoming: inCurrentMapScope = upcomingScope.ids.contains(train.id)
                case .stats: inCurrentMapScope = statisticsScope.ids.contains(train.id)
                case .all, .search:
                    let inRegion = selection != .all || regionScope == nil
                        || derived.trainIDs(inRegion: regionScope!, in: trains).contains(train.id)
                    let inDate = !mapFollowsSelectedDate || selectedDate == Dates.allDates
                        || derived.trainIDs(spanning: selectedDate, in: trains).contains(train.id)
                    inCurrentMapScope = inRegion && inDate
                }
                if !inCurrentMapScope {
                    selection = .all
                    if let regionScope,
                       !derived.trainIDs(inRegion: regionScope, in: trains).contains(train.id) {
                        self.regionScope = nil
                    }
                    if mapFollowsSelectedDate, selectedDate != Dates.allDates,
                       !derived.trainIDs(spanning: selectedDate, in: trains).contains(train.id) {
                        selectedDate = Dates.allDates
                    }
                }
            }
            pick(train)
        }
        // Which region the camera starts on, and which sample is loaded —
        // the two things a `simctl` harness cannot tap its way to. The opening
        // camera is chosen from the reader's own rides now, so a harness that
        // has loaded no store at all still opens on the East Asia fallback
        // rather than on the country the shot is meant to be of.
        .task(id: "\(store.lines.count)|\(controller.isMapReady)") {
            guard controller.isMapReady else { return }
            if let camera = UITestLaunchConfiguration.current[.camera] {
                guard !didApplyDebugCamera else { return }
                let values = camera.split(separator: ",").compactMap { Double($0) }
                if values.count == 3 {
                    let productionMove = UITestLaunchConfiguration.current[.cameraProduction] == "1"
                    if productionMove {
                        controller.frameForUITest(MKCoordinateRegion(
                            center: CLLocationCoordinate2D(latitude: values[0], longitude: values[1]),
                            span: MKCoordinateSpan(latitudeDelta: 20, longitudeDelta: 20)
                        ))
                    }
                    do { try await Task.sleep(for: .milliseconds(productionMove ? 5000 : 700)) }
                    catch { return }
                    didApplyDebugCamera = true
                    let region = MKCoordinateRegion(
                        center: CLLocationCoordinate2D(latitude: values[0], longitude: values[1]),
                        span: MKCoordinateSpan(latitudeDelta: values[2], longitudeDelta: values[2])
                    )
                    // Exercise the ordinary camera command after cold-launch LOD loads.
                    if productionMove {
                        controller.fit(region, animated: false)
                    } else {
                        controller.frameForUITest(region)
                    }
                    return
                }
            }
            guard let wanted = UITestLaunchConfiguration.current[.region],
                  let region = Region(rawValue: wanted) else { return }
            let regionalLines = store.lines.filter { $0.region == region }
            let rect = regionalLines.reduce(MKMapRect.null) { partial, line in
                partial.union(line.mapRect)
            }
            guard !rect.isNull else { return }
            // After the app's own opening move, and after the lines this rect
            // is measured from have landed. `frameAtLaunch` will not fire
            // twice, so this is the last word on the camera either way.
            do { try await Task.sleep(for: .milliseconds(700)) }
            catch { return }
            // `controller.framingInsets` rather than a bare margin: on a
            // window wide enough for the docked card this harness's own shot
            // would otherwise land half hidden behind it, the same way any
            // other "frame this" would without the controller's padding.
            controller.frameForUITest(rect)
        }
        // A sheet, for the same reason `RAILMAP_UI_TEST_SELECT` exists: the
        // legend, the importer and the export options are all reached by a tap
        // that a `simctl` harness cannot perform, so their layout would only
        // ever be reviewed by hand.
        .task(id: "\(controller.isMapReady)|\(itineraries.loaded?.trains.isEmpty == false)") {
            guard controller.isMapReady, !didRunDebugSheet,
                  let wanted = UITestLaunchConfiguration.current[.sheet]
            else { return }
            // Editing needs an existing journey; map readiness can precede
            // loading the saved store. Retry when the first journey arrives.
            if wanted == "edit", itineraries.selectedTrain == nil,
               itineraries.loaded?.trains.first == nil { return }
            do { try await Task.sleep(for: .milliseconds(900)) }
            catch { return }
            // A cancelled readiness task must not reload an already presented
            // import and silently replace the input being reviewed.
            guard controller.isMapReady, !didRunDebugSheet else { return }
            didRunDebugSheet = true
            switch wanted {
            case "info": sheet = .mapInfo
            case "import": sheet = .importData
            case "new":
                presentJourneyEditor(JourneyEditorLaunch(
                    train: newJourneyScaffold(in: defaultRegion), isNew: true, originalID: nil))
            case "edit":
                if let train = itineraries.selectedTrain ?? itineraries.loaded?.trains.first {
                    presentJourneyEditor(JourneyEditorLaunch(
                        train: train, isNew: false, originalID: train.id))
                }
            case "detail":
                var train = StoreOperations.createBlankTrain(country: "jp")
                train.number = "Review"
                if let id = itineraries.add(train).outcome { sheet = .detail(id) }
            case "import-truncated":
                importFlow.load(#"{"trains":["#, origin: .pasted)
                sheet = .importData
            case "import-review", "import-reopen":
                // Only the test's in-memory workspace is cleared; saved rides
                // remain untouched so reopening can use the real empty-state door.
                if wanted == "import-reopen" { itineraries.deleteAll() }
                var train = StoreOperations.createBlankTrain(country: "jp")
                train.number = "Import review"
                let document = TrainStore(schemaVersion: TrainValidation.schemaVersion, trains: [train])
                importFlow.load(StoreOperations.stringify(StoreOperations.json(document)), origin: .pasted)
                sheet = .importData
            case "layers": sheet = .mapLayers
            // §4.1's two Utility destinations. Both are reached by a tap on
            // a control the harness cannot press — the data button and the
            // gear — so without these the Data Library and Settings are the
            // only surfaces left that nothing but a hand session ever opens.
            case "data": sheet = .utility(.data)
            case "settings": sheet = .utility(.settings)
            case "station":
                // The station card replaced the map's callout, and a callout
                // was already unreachable from a `simctl` harness — a tap on a
                // bead is still a tap. The station is picked the same way the
                // map would have handed one up: whichever the network store
                // lists first, named and read exactly as the annotation names
                // and reads it.
                if let station = store.mapStations.first ?? store.stations.first {
                    sheet = .station(
                        StationCard(
                            station: station,
                            displayName: localization.stationName(
                                station.name, code: station.id),
                            readings: localization.nameReadingsTyped(
                                station.name, code: station.id).map(\.text)))
                }
            default: break
            }
        }
        // The layer switches, which otherwise need a finger on a checkbox.
        // Same reason as `RAILMAP_UI_TEST_SHEET`: what a filter DOES is only
        // reviewable by turning it off and looking at the map, and a `simctl`
        // harness cannot turn anything off. Names the switches to clear, so
        // `routes,metro` draws the dots without their lines and drops every
        // 地下鐵 stretch.
        // At first appearance rather than when the map is ready: these are
        // the state a reader would have set BEFORE loading anything, and
        // turning 自動縮放 on after a journey is already selected correctly
        // moves nothing — a switch is not a command to jump.
        .task {
            guard let wanted = UITestLaunchConfiguration.current[.layers]
            else { return }
            for key in wanted.split(separator: ",").map(String.init) {
                switch key {
                case "routes": controller.layers.routes = false
                case "stops": controller.layers.stops = false
                case "terminals": controller.layers.terminals = false
                case "pass": controller.layers.passThrough = false
                case "hsr": controller.layers.categories.hsr = false
                case "jr": controller.layers.categories.jr = false
                case "metro": controller.layers.categories.metro = false
                case "priv": controller.layers.categories.priv = false
                case "network": controller.showsNetwork = true
                // Not a layer, but the same problem: 自動縮放 is a stored
                // preference with a switch in the date menu, and a harness
                // cannot open a menu either. Without it every screenshot of
                // the map is taken from the launch camera, which frames a
                // whole country and shows a journey as a few pixels.
                case "focus": autoFocusZoom = true
                default: break
                }
            }
        }
        // The ambiguous-tap chooser, which otherwise needs a finger landing
        // within 18 points of two rides at once. The list it shows is built
        // the same way a real tap builds it — see `RideTapResolver`, whose
        // arithmetic is unit-tested; this only reaches the sheet.
        .task(id: "\(itineraries.loaded?.trains.count ?? -1)") {
            guard let count = UITestLaunchConfiguration.current[.chooser]
                .flatMap(Int.init), let trains = itineraries.loaded?.trains, trains.count >= count
            else { return }
            try? await Task.sleep(for: .milliseconds(1200))
            sheet = .chooseRide(Array(trains.prefix(count)))
        }
        // Seed once after loading. A train-count trigger re-imports deleted
        // trips and can interrupt its own multi-sample merge after each batch.
        .task(id: itineraries.loaded != nil) {
            guard itineraries.loaded != nil, !didSeedDebugFixtures else { return }
            didSeedDebugFixtures = true
            // Explicit synthetic UI input is isolated from production samples.
            // Pending records exercise rendering without claiming rail evidence.
            if let encoded = UITestLaunchConfiguration.current[.storeBase64],
               let data = Data(base64Encoded: encoded),
               let incoming = try? JSONDecoder().decode(TrainStore.self, from: data) {
                do { _ = try await itineraries.merge(incoming, into: library) }
                catch { print("UI test store merge failed: \(error.localizedDescription)") }
                return
            }
            guard let encodedSamples = UITestLaunchConfiguration.current[.sample] else { return }
            for wanted in encodedSamples.split(separator: ",").map({
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }) {
                guard let sample = RideLibrary.Sample.all.first(where: {
                    $0.resource == wanted
                }), let incoming = try? await library.sample(sample.resource) else { continue }
                do { _ = try await itineraries.merge(incoming, into: library) }
                catch { print("UI test store merge failed: \(error.localizedDescription)") }
            }
        }
#if DEBUG
        // What the reader would have typed into the search field.
        //
        // Same reason as every other hook in this block: a `simctl` harness
        // cannot type any more than it can tap, so without this the Search
        // destination is only ever reviewable in its EMPTY state — which is
        // exactly how it shipped with no field on it at all and nothing
        // noticed. The results state is now reachable from a screenshot run.
        .task {
            guard let wanted = UITestLaunchConfiguration.current[.query], !wanted.isEmpty
            else { return }
            query = wanted
        }
        // Test control channel: lend the workspace's own actions (AppControlHost).
        .onAppear { AppControlHost.shared.workspace = appControlHandle }
#endif
#endif
    }

    /// The cleanup after a sheet has gone: the system's dismissal callback for
    /// a system-hosted sheet, the panel's sheet becoming nil for a
    /// panel-hosted one.
    private func sheetDidDismiss() {
        tappedTrip = nil
        linePreview = nil
        // A system sheet replaced by another popup (the trip chooser over a
        // card, a panel card over Map Layers) is not the end of the selection:
        // the popup now open owns the lease and the layout pin.
        if panelSheet != nil { return }
        if case .chooseRide = sheet { return }
        // Expanding during the child's dismissal competes with UIKit's
        // sheet transition. Restore only after that presenter is free.
        workspaceMenuIsSuspended = false
        var presentedDetail: String?
        if case .detail(let id, _)? = sheet { presentedDetail = id }
        if let lease = journeyMenuSelection,
           JourneyCardLease.restoresOnDismiss(
               presentedDetail: presentedDetail, owner: lease.owner,
               editorOpen: journeyEditor != nil)
        {
            journeyMenuSelection = nil
            // Another pick has claimed the selection since the card
            // opened: theirs stands. A successor card owns
            // the lease, so switching cards restores nothing.
            itineraries.restoreSelection(lease.previous, ifUnchangedSince: lease.revision)
        } else if journeyMenuSelection != nil, journeyEditor != nil {
            // Unchanged behaviour: the editor claims the selection.
            journeyMenuSelection = nil
        }
        if journeyEditor == nil { presentationLayoutMode = nil }
    }

    /// Everything this workspace can put OVER itself.
    ///
    /// Applied to the resident sheet's content rather than to the map beneath
    /// it (§9.5.6). A `UIViewController` that is already presenting cannot
    /// present again, and the resident sheet is always presenting — so an
    /// editor attached to the map root would be asking the one controller in
    /// the app that can never take it. Attached here, each of these stacks on
    /// top of the bottom chrome, which is also where the reader asked for it.
    private func withPresentations(_ content: some View) -> some View {
        content
        .modifier(WorkspacePresentations(
            dialog: $dialog, sheet: $sheet,
            layoutMode: renderedLayoutMode, isHinged: hasHingedDisplay,
            onAddDate: { typed in
                guard let added = manualDates.add(typed) else { return }
                selectDate(added)
            },
            onDelete: { train in
                // The confirmation was accepted before PresentationHost's
                // delay; the store decides now whether the delete happens.
                guard let records = itineraries.store?.trains,
                      let index = records.firstIndex(where: { $0.id == train.id }) else { return }
                let deleted = records[index]
                let commit = itineraries.delete(train.id)
                guard commit.outcome, let save = commit.save else { return }
                undoManager?.registerUndo(withTarget: itineraries) { [weak library] store in
                    guard let library else { return }
                    let restored = store.restoreDeleted(deleted, at: index, in: library)
                    if let write = restored.save {
                        Task { @MainActor in
                            let result = await write.value
                            if !result.saved, dialog == nil { dialog = .saveFailed(result.error) }
                        }
                    }
                }
                signal(.deleted)
                Task {
                    let result = await save.value
                    guard !result.saved else { return }
                    // A fast failure can land while the confirmation is still
                    // leaving, and never over a dialog opened since.
                    presentationHost.afterTeardown {
                        if dialog == nil { dialog = .saveFailed(result.error) }
                    }
                }
            },
            onSheetDismiss: sheetDidDismiss,
            sheetContent: presentedSheet))
        // Canvas editing needs the entire window on iPad and expanded Duo too.
        // One presentation owner also keeps resizing from swapping modal hosts.
        .fullScreenCover(item: $shareRequest) { request in
            shareComposer(request)
        }
        .fileImporter(isPresented: $addTripFileImporter, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { addTripFile = url }
        }
        .onOpenURL { url in
            guard url.isFileURL, url.pathExtension.lowercased() == "json",
                  sheet == nil, dialog == nil, shareRequest == nil,
                  !addTripFileImporter, !importFlow.isRunning else { return }
            importFlow.destination = JourneyGroupDestination()
            addTripFile = url
        }
        .task(id: addTripFile) {
            guard let url = addTripFile else { return }
            defer { if addTripFile == url { addTripFile = nil } }
            guard let data = try? await ImportFileReader.read(url) else { return }
            let text = await Task.detached(priority: .userInitiated) {
                String(decoding: data, as: UTF8.self)
            }.value
            guard !Task.isCancelled, sheet == nil, !importFlow.isRunning else { return }
            importFlow.load(text, origin: .file(url.lastPathComponent))
            importFlow.mode = .append
            sheet = .importData
        }
        // §13.2's harmony rule: the tap has to arrive with the change, so it is
        // driven by the same state the view is drawn from rather than by a
        // timer alongside it.
        .sensoryFeedback(trigger: feedback) { _, value in
            switch value?.kind {
            case .saved: .success
            case .deleted: .warning
            case .settled: .impact(flexibility: .soft)
            case nil: nil
            }
        }
        // The sheet settling on a stop. Not while it is dragged — that would be
        // a buzz following the finger; only on the value the system commits to.
        .onChange(of: stageSelection) { _, _ in signal(.settled) }
    }

    private func shareComposer(_ request: ShareRequest) -> some View {
        ShareComposer(
            request: request, localization: localization, network: store,
            itineraries: itineraries, riddenRoutes: riddenRoutes, statistics: statistics,
            statisticsTitle: "\(regionScopeName) · \(statisticsScopeLabel)", colorScheme: colorScheme,
            listTrains: request.list?.trains ?? shareListTrains,
            listTitle: request.list?.title ?? shareListTitle,
            statisticsTrains: request.list == nil ? statisticsScope.trains : [])
    }

    /// Every Share entry goes through here. A card inside a sheet asks while
    /// that sheet still holds the presenter, so the sheet goes first.
    private func openShare(_ request: ShareRequest) {
        guard sheet != nil else {
            shareRequest = request
            return
        }
        sheet = nil
        presentationHost.afterTeardown { shareRequest = request }
    }

    /// The Journeys list as its search and filter currently show it — what
    /// the composer's "Journey list" scope shares.
    private var shareListTrains: [Train] {
        guard let loaded = itineraries.loaded else { return [] }
        let searchQuery = selection == .search ? query : ""
        let list: WorkspaceTab = selection == .stats ? (journeyMode == .all ? .history : .upcoming)
            : listTab(for: selection)
        return partitioned(filteredDays(
            loaded, region: selection == .search ? nil : regionScope,
            query: searchQuery), for: list)
            .flatMap(\.trains)
    }

    private var shareListTitle: String {
        let journeys = panelTitle(for: selection == .stats ? journeyMode : selection)
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if selection == .search, !trimmed.isEmpty { return journeys + " · “" + trimmed + "”" }
        return journeys + " · " + regionScopeName + ", " + dateBucketLabel(selectedDate)
    }

    /// The panel card's back step to the trip card it was opened from, if it has one.
    private func panelBackStep(for presented: WorkspaceSheet) -> PanelCloseAction? {
        guard surfaceHost(of: presented) == .panel, let lease = journeyMenuSelection else { return nil }
        switch presented {
        case .station, .line, .chooseLine:
            return PanelCloseAction(key: "back-\(presented.id)-\(lease.owner)") {
                linePreview = nil
                sheet = .detail(lease.owner)
            }
        default:
            return nil
        }
    }

    private func tripMotion(for panel: WorkspaceSheet?) -> TripCardMotion? {
        guard !reduceMotion, case .detail(let id, _) = panel, let tappedTrip,
              tappedTrip.id == id, let row = tappedTrip.snapshot.frames[.row], !row.isEmpty else { return nil }
        return tappedTrip
    }

    private func slidesOverDock(_ panel: WorkspaceSheet?) -> Bool {
        guard !reduceMotion, case .detail(_, fromMap: true) = panel else { return false }
        return true
    }

    #if DEBUG
    private var debugPanelState: String {
        let menu: String
        if case .utility(let destination) = sheet { menu = destination.rawValue }
        else { menu = sheet?.id.split(separator: ":").first.map(String.init) ?? "list" }
        let page = journeyEditor == nil ? menu : "editor"
        return "\(tabSelection) · \(stageSelection) · \(page)"
    }

    #endif

    #if DEBUG && os(iOS) && !targetEnvironment(macCatalyst)
    private func debugAction(_ action: PanelInspector.Action) {
        guard journeyEditor == nil, dialog == nil, !panelNestedSurface, !addTripMenuPresented else {
            RailEvents.record(.debug, "dismiss active form first", .warning)
            return
        }
        RailEvents.record(.debug, action.rawValue)
        switch action {
        case .open:
            guard sheet == nil, let train = itineraries.loaded?.trains.first else {
                RailEvents.record(.debug, "no available trip", .warning)
                return
            }
            pick(train)
        case .close:
            if case .detail = sheet, let sheet { closeSurface(sheet) }
        case .interrupt:
            PanelInspector.shared.interruptNext.toggle()
        case .groups:
            guard sheet == nil, selection.isJourneyList else {
                RailEvents.record(.debug, "open a trip list first", .warning)
                return
            }
            withAnimation(reduceMotion ? JTMMotion.fade : JTMMotion.layout) { showsGroups.toggle() }
        case .expand, .lower:
            withAnimation(reduceMotion ? nil : RailMotion.gesture) {
                stageSelection = action == .expand ? .expanded : .medium
            }
        case .history, .upcoming, .stats, .reset:
            if case .detail = sheet, let sheet { closeSurface(sheet) }
            if action == .reset {
                PanelInspector.shared.reset()
                stageSelection = .medium
            }
            tabSelection = action == .stats ? .stats : action == .upcoming ? .upcoming : .history
        }
    }
    #endif
    private func closeSurface(_ presented: WorkspaceSheet) {
        #if DEBUG
        RailEvents.record(.menu, "dismiss requested")
        #endif
        guard sheet?.id == presented.id else { return }
        guard let motion = tripMotion(for: panelSheet) else {
            if case .detail = panelSheet {
                withAnimation(reduceMotion ? RailMotion.crossfade : RailMotion.cardReturn) { returnFromTrip() }
            } else {
                sheet = nil
            }
            return
        }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        // Restoring the list detent moves the source row underneath the
        // spring. Slide the lowered card out as a unit instead of targeting
        // a snapshot that becomes stale on the first frame of the resize.
        let slide = tripChooser == nil && stageSelection != .expanded && !keepsTripSourceHeight
        #else
        let slide = false
        #endif
        motion.close(slide: slide) { [weak motion] in
            // A map pick during the spring can already own a different card.
            guard let motion, self.tappedTrip === motion, self.sheet?.id == presented.id else { return }
            #if os(iOS) && !targetEnvironment(macCatalyst)
            // Resize only after the live Trip has slid out, otherwise the
            // native sheet reveals extra timeline rows during the exit.
            var handoff = Transaction(animation: motion.slidingOut ? RailMotion.gesture : nil)
            handoff.disablesAnimations = !motion.slidingOut
            withTransaction(handoff) { self.returnFromTrip() }
            #else
            self.returnFromTrip()
            #endif
        }
    }

    private func presentedSheet(_ presented: WorkspaceSheet) -> some View {
        let host = surfaceHost(of: presented)
        // Closes only its own popup: a save that finishes after another popup
        // opened must not close that one.
        let closePanelSurface: PanelCloseAction? =
            host == .panel
            ? PanelCloseAction(key: "\(presented.id)") {
                closeSurface(presented)
            } : nil
        let panelBackStep = panelBackStep(for: presented)
        return Group {
            switch presented {
            case .detail(let id, _):
                WorkspaceJourneyMenu(
                    trainID: id, itineraries: itineraries, library: library, controller: controller,
                    host: host, panelAtMinimum: stageSelection != .expanded, onClose: {
                        // A pending save may rename the train before persistence answers.
                        guard journeyEditor == nil else { return }
                        closeSurface(presented)
                    },
                    previewGroup: groupPreview?.groupID.flatMap { id in
                        itineraries.orderedJourneyGroups.first { $0.id == id }
                    },
                    presentation: { presentation(for: $0) },
                    onSave: { edited, originalID in
                        editing.replaceAndPersist(edited, replacing: originalID)
                    },
                    onRebuild: rebuildRoute,
                    lowerPanelForFocus: host == .panel && renderedLayoutMode == .compactOverlay
                        && UIDevice.current.userInterfaceIdiom == .phone ? {
                            withAnimation(reduceMotion ? nil : RailMotion.gesture) {
                                keepsTripSourceHeight = false
                                stageSelection = .medium
                            }
                        } : nil,
                    onPrimary: { action, train in
                        // System sheets report their own map obstruction.
                        if action == .locate, host == .systemSheet {
                            stageSelection = .compact
                        }
                        perform(action, on: train)
                    },
                    onSecondary: { action, train in perform(action, on: train) },
                    onEditJourney: { train in
                        #if targetEnvironment(macCatalyst)
                        editorReturnCard = EditorReturnCard(
                            sheet: presented, lease: journeyMenuSelection, revision: itineraries.selectionRevision)
                        #endif
                        if host != .panel { sheet = nil }
                        presentJourneyEditor(JourneyEditorLaunch(
                            train: train, isNew: false, originalID: train.id))
                    })
                    #if targetEnvironment(macCatalyst)
                    // Attach once to the active trip, inside either host. A
                    // departing card cannot present a utility for its successor.
                    .onPreferenceChange(PanelNestedSurfaceKey.self) { nested in
                        if host == .systemSheet, sheet?.id == presented.id {
                            panelNestedSurface = nested
                        }
                    }
                    .sheet(item: Binding(
                        get: { sheet?.id == presented.id ? tripUtility : nil },
                        set: { if sheet?.id == presented.id { tripUtility = $0 } })
                    ) { utility in
                        Group {
                            switch utility {
                            case .settings:
                                UtilityDestinationView(destination: .settings, workspaceScheme: colorScheme,
                                    itineraries: itineraries, library: library, appearance: $appearance,
                                    network: store, controller: controller)
                            case .layers:
                                MapLayersView(controller: controller, classifying: false)
                            case .info:
                                MapInfoView()
                            }
                        }
                        .environment(displaySettings)
                        .environment(store)
                    }
                    #endif
            case .importData:
                DataImportView(flow: importFlow, itineraries: itineraries, library: library)
            case .transferGuide:
                TransferGuideImportView(itineraries: itineraries, library: library, destination: $importFlow.destination)
            case .hideTrips:
                TripHideSheet(filter: tripHide, trains: itineraries.loaded?.trains ?? [])
            case .mapInfo:
                MapInfoView()
            case .mapLayers:
                MapLayersView(controller: controller, classifying: false,
                    classificationFailure: nil)
            case .station(let card):
                StationCardView(card: card, network: store, controller: controller,
                    onLinePreview: { linePreview = $0 })
            case .chooseRide(let trains):
                RideChooserView(trains: trains, showsDate: selectedDate == Dates.allDates,
                                covered: tripChooser != nil) { train, row in
                    guard case .chooseRide = sheet, journeyEditor == nil else { return }
                    if host == .panel {
                        tripChooser = presented
                        pick(train, from: row)
                    } else {
                        sheet = nil
                        presentationHost.afterTeardown { pickMapTrip(train) }
                    }
                }
            case .line(let target):
                NetworkLineSheetView(target: target, network: store, controller: controller,
                    onPreview: { linePreview = $0 })
            case .chooseLine(let targets):
                NetworkLineChooserView(targets: targets) { target in
                    if host == .panel {
                        // Straight swap: a nil step would let the dismissal
                        // hand the selection back.
                        sheet = .line(target)
                    } else {
                        sheet = nil
                        presentationHost.afterTeardown { sheet = .line(target) }
                    }
                }
            case .groupPicker(let id):
                if let train = itineraries.workingTrain(id: id) {
                    JourneyGroupAssignmentView(
                        train: train,
                        groups: itineraries.orderedJourneyGroups,
                        editing: editing)
                }
            case .utility(let destination):
                UtilityDestinationView(destination: destination, workspaceScheme: colorScheme, itineraries: itineraries,
                    library: library, appearance: $appearance, network: store, controller: controller)
            }
        }
        // Catalyst can host a system sheet outside the resident tab tree.
        // Layers and Settings must edit the same object as the live map.
        .environment(displaySettings)
        .environment(store)
        .environment(\.popupHost, host)
        .environment(\.closePanelSurface, closePanelSurface)
        .environment(\.panelBackStep, panelBackStep)
        .scrollContentBackground(.hidden)
    }

    // MARK: - the map, and the resident sheet over it (§9.5.6)

    /// The whole compact interface: one map, and one sheet that never closes.
    ///
    /// The map is the ROOT, not a tab's content — every destination shares it
    /// (§4.2), which is why there is no map inside any of the panels any more.
    /// Everything else the reader touches lives in the sheet: the three
    /// destinations, the destination selector and the `+`.
    private func mapLayout(in geometry: GeometryProxy) -> some View {
        let metrics = chromeMetrics(in: geometry)
        return ResidentMapChrome(
            metrics: metrics,
            viewportHeight: geometry.size.height,
            bottomInset: geometry.safeAreaInsets.bottom,
            selectedStage: stageSelection,
            hidesMenu: hidesWorkspaceMenu,
            measurements: sheetMeasurements,
            morph: panelMorph,
            controller: controller,
            detent: detentBinding(metrics),
            mapContent: map,
            controls: controlStack(),
            menu: withPresentations(workspaceTabs(panelSheet: panelSheet)))
            #if os(iOS) && !targetEnvironment(macCatalyst)
            .onChange(of: controller.tripNotePickTrainID != nil) { _, picking in
                if picking, case .detail = panelSheet {
                    stageBeforeNotePick = stageSelection
                    stageSelection = .compact
                } else if !picking, let stage = stageBeforeNotePick {
                    stageBeforeNotePick = nil
                    if case .detail = panelSheet { stageSelection = stage }
                }
            }
            #endif
            .onAppear { rememberPanelCommand(metrics, docked: false) }
            .onChange(of: metrics) { _, metrics in
                rememberPanelCommand(metrics, docked: false)
            }
    }

    /// The detents, for this window AND this text size.
    private func chromeMetrics(in geometry: GeometryProxy) -> BottomChromeMetrics {
        BottomChromeMetrics(
            screenHeight: geometry.size.height,
            // The tab bar's band does not scale; the title row over it does.
            compactRow: BottomChromeMetrics.compactTabBand + compactHeaderRows,
            isAccessibilitySize: dynamicTypeSize.isAccessibilitySize, tripMinimum: tripMinimum,
            keepsTripSourceHeight: keepsTripSourceHeight)
    }

    /// The bound detent, derived from the stage rather than stored.
    ///
    /// Two of the three detents are `.height()` values computed from the
    /// window, so a STORED detent is a number from whatever the window used to
    /// be — and a detent that is not in the set the sheet was handed is one
    /// SwiftUI quietly replaces with another. Deriving it means the binding is
    /// always a member of `metrics.detents`, at every window size, including
    /// the frame after a rotation.
    private func detentBinding(_ metrics: BottomChromeMetrics) -> Binding<PresentationDetent> {
        Binding(
            get: {
                // Through `available(_:)`: at an accessibility text size there
                // is no half stop, and handing the sheet a detent that is not
                // in the set it was given is one SwiftUI quietly replaces —
                // with no way for this binding to learn what it picked.
                switch metrics.available(stageSelection) {
                case .compact: metrics.compactDetent
                case .medium: metrics.mediumDetent
                case .expanded: .large
                }
            },
            set: { chosen in
                // Once dragged, the measured four-action stop becomes the
                // regular lower detent. Keep the same physical height.
                if metrics.hasTripSourceStop, chosen == metrics.compactDetent {
                    keepsTripSourceHeight = false
                    stageSelection = .medium
                } else if chosen == .large {
                    keepsTripSourceHeight = false
                    stageSelection = .expanded
                } else if chosen == metrics.compactDetent { stageSelection = .compact }
                else { stageSelection = .medium }
            })
    }

    // MARK: - system destinations (§2.2, revised)

    /// Three destinations in the system capsule, with a trailing Search circle.
    ///
    /// `panelSheet` is the popup the docked panel hosts: it fills the panel
    /// and the tabs stay mounted underneath, hidden and inert, so the list
    /// keeps its scroll position for when it closes.
    @ViewBuilder private func workspaceTabs(panelSheet: WorkspaceSheet? = nil) -> some View {
        // Keep the originating card and its source row mounted while editing.
        // A cancelled edit returns to the exact same dock and list position.
        let editingCard = panelSheet != nil && journeyEditor != nil
        if let launch = journeyEditor, !editingCard {
            ArrivingJourneyCard(reduceMotion: reduceMotion) {
                journeyEditorPage(launch)
            }
            .id(launch.id)
        } else if addTripMenuPresented, panelSheet == nil {
            ArrivingJourneyCard(reduceMotion: reduceMotion) { addTripPage }
        } else {
            WorkspaceTabs(selection: workspaceTabSelection) { tab in
                workspacePage(pageTab(tab))
            }
            #if os(iOS) && !targetEnvironment(macCatalyst)
            .environment(\.railTabsCovered, panelSheet != nil)
            #endif
            .modifier(TripListLayer(isTop: panelSheet == nil,
                                    motion: tripChooser == nil ? tripMotion(for: panelSheet) : nil,
                                    slidingMapCard: slidesOverDock(panelSheet)))
            .railLevel(.content)
            .overlay {
                // Keep this List at one structural identity when the detail
                // overlay comes and goes. Its scroll view owns the return row.
                if let chooser = visibleChooser {
                    presentedSheet(chooser)
                        .id(chooser.id)
                        .background {
                            Button("") { closeSurface(chooser) }
                                .keyboardShortcut(.cancelAction)
                                .disabled(tripChooser != nil || panelNestedSurface)
                                .railPassThrough()
                                .opacity(0)
                                .accessibilityHidden(true)
                        }
                        .modifier(TripListLayer(isTop: tripChooser == nil,
                                                motion: tripMotion(for: panelSheet)))
                }
            }
            .overlay {
                if let panelSheet, panelSheet.surfaceKind != .overlappingTripsChooser {
                    Group {
                        if let motion = tripMotion(for: panelSheet) {
                            ExpandingTripCard(motion: motion, dismiss: {
                                if !panelNestedSurface { closeSurface(panelSheet) }
                            }) { presentedSheet(panelSheet) }
                        } else if case .detail(_, fromMap: true) = panelSheet {
                            // A map pick has no source row. The dock clips a
                            // single bottom slide on insertion and removal.
                            presentedSheet(panelSheet)
                                .transition(reduceMotion ? .opacity : .move(edge: .bottom))
                                .zIndex(1)
                        } else {
                            ArrivingJourneyCard(reduceMotion: reduceMotion) { presentedSheet(panelSheet) }
                                .transition(reduceMotion || panelSheet.surfaceKind != .tripCard
                                    ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .id(panelSheet.id)
                    .onPreferenceChange(TripHeaderHeightKey.self) { height in
                        if case .detail = panelSheet, height > 0 { tripHeaderHeight = height }
                    }
                    .onPreferenceChange(TripActionHeightKey.self) { height in
                        // The slide translates the viewport by up to 96 pt.
                        // That motion must never enlarge the resting detent.
                        if case .detail = panelSheet, height > 0,
                           tripMotion(for: panelSheet)?.slidingOut != true {
                            tripActionHeight = height
                        }
                    }
                    .onPreferenceChange(PanelNestedSurfaceKey.self) { panelNestedSurface = $0 }
                    // Trips reserve dismissal for X. Other cards answer Esc and
                    // stand down over a nested surface (details, a note,
                    // a save), which answers Esc itself.
                    .background {
                        Button(localization.text("ios.close", fallback: "Close")) {
                            // A card with a back step steps back first.
                            RailTrace.mark("Button")
                            if let back = panelBackStep(for: panelSheet) { back() } else { closeSurface(panelSheet) }
                        }
                        .keyboardShortcut(.cancelAction)
                        .disabled(panelNestedSurface || panelSheet.surfaceKind == .tripCard)
                        .railPassThrough()
                        .opacity(0)
                        .accessibilityHidden(true)
                    }
                }
            }
            .background { TripFlightAnchor.Probe(anchor: tripPanelAnchor) }
            .coordinateSpace(name: TripFlightSpace.panel)
            .residentLayer(isTop: !editingCard)
            .overlay {
                if editingCard, let launch = journeyEditor {
                    journeyEditorPage(launch).id(launch.id).railLevel(.presentation)
                }
            }
        }
    }

    private func journeyEditorPage(_ launch: JourneyEditorLaunch) -> some View {
        let title = localization.text(
            launch.isNew ? "ios.addTrip.new" : "ios.edit",
            fallback: launch.isNew ? "New" : "Edit")
        return JourneyEditorView(
            train: launch.train,
            isNew: launch.isNew,
            title: title,
            startsWithRouteRepair: launch.repairsRoute,
            mapSelection: $editorMapSelection,
            suggestionTrains: itineraries.loaded?.trains ?? [],
            onCancel: {
                guard journeySaveAttemptID == nil, journeyEditor?.id == launch.id else { return }
                #if targetEnvironment(macCatalyst)
                let origin = editorReturnCard
                #endif
                closeJourneyEditor()
                #if targetEnvironment(macCatalyst)
                // Compact Catalyst windows release their system sheet to edit.
                // Restore only the original card if no other action took over.
                if let origin, case .detail(let id, _) = origin.sheet, id == launch.originalID,
                   itineraries.selectionRevision == origin.revision, dialog == nil,
                   itineraries.workingTrain(id: id) != nil {
                    if sheet == nil {
                        journeyMenuSelection = origin.lease
                        sheet = origin.sheet
                    }
                    if sheet?.id == origin.sheet.id {
                        controller.requestAutoFocus(.journey(id), enabled: true)
                    }
                }
                #endif
            },
            onDraftMap: { snapshot in
                guard controller.acceptsDraftMap, journeyEditor?.id == launch.id else { return }
                let moved = !controller.draftMap.pins.elementsEqual(snapshot.pins) {
                    $0.latitude == $1.latitude && $0.longitude == $1.longitude
                }
                controller.draftMap = snapshot
                if moved {
                    controller.cancelAutoFocus()
                    controller.selectionMapRect = nil
                    if snapshot.pins.contains(where: { $0.latitude != nil && $0.longitude != nil }) {
                        controller.requestAutoFocus(.journey("__draft_preview__"), enabled: true)
                    }
                }
            },
            onDraftPreview: { preview in
                guard controller.acceptsDraftMap, journeyEditor?.id == launch.id else { return }
                controller.draftPreviewTrain = preview
                if let preview {
                    controller.requestAutoFocus(.journey(preview.id), enabled: true)
                }
            },
            compareRoutes: { showComparison($0) },
            onSave: { commitJourneyEditor($0, launch: launch) })
        // A new identity per launch: a second edit never reuses the first draft.
        .id(launch.id)
        .disabled(journeySaveAttemptID != nil)
        .alert(
            localization.journeyText(
                "ios.journey.saveFailedTitle", fallback: "Could not save this journey"),
            isPresented: Binding(
                get: { journeySaveFailureDetail != nil },
                set: { if !$0 { journeySaveFailureDetail = nil } })
        ) {
            Button(localization.text("ios.done", fallback: "Done"), role: .cancel) {
                RailTrace.mark("Button")
                journeySaveFailureDetail = nil
            }
        } message: {
            let kept = localization.journeyText(
                "ios.journey.saveFailedKept", fallback: "Your edits are still open.")
            if let detail = journeySaveFailureDetail, !detail.isEmpty {
                Text("\(kept)\n\n\(detail)")
            } else {
                Text(kept)
            }
        }
    }

    private func presentJourneyEditor(_ launch: JourneyEditorLaunch) {
        preDraftCamera = launch.isNew ? controller.captureDraftCamera() : nil
        addTripMenuPresented = false
        let returningToCard: Bool
        if case .detail(let id, _) = panelSheet {
            returningToCard = !launch.isNew && id == launch.train.id
        } else {
            returningToCard = false
        }
        if !returningToCard {
            journeyMenuSelection = nil
            if panelSheet != nil { sheet = nil }
        }
        sidebarMenuHidden = false
        journeyEditorRecordID = nil
        journeySaveAttemptID = nil
        journeySaveFailureDetail = nil
        controller.acceptsDraftMap = true
        if launch.isNew {
            let selection = $editorMapSelection
            let comparing = $comparison
            let saving = $journeySaveAttemptID
            controller.onDraftPin = { [weak controller] id in
                guard comparing.wrappedValue == nil, saving.wrappedValue == nil,
                      let pin = controller?.draftMap.pins.first(where: { $0.occurrenceID == id }) else { return }
                selection.wrappedValue = .pin(id, pin.name)
            }
        }
        controller.draftMap = DraftMapSnapshot(
            revision: 0, pins: [], networkRideDate: launch.train.date)
        journeyEditor = launch
    }

    private func showComparison(_ value: EditorRouteComparison?) {
        comparisonHits = []
        withAnimation(RailMotion.animation(RailMotion.enter, reduceMotion: reduceMotion)) {
            comparison = value
        }
        if let value {
            if comparisonStage == nil { comparisonStage = stageSelection }
            withAnimation(reduceMotion ? nil : RailMotion.gesture) { stageSelection = .compact }
            if !value.bounds.isNull {
                let rect = value.bounds.insetBy(dx: -value.bounds.width * 0.18, dy: -value.bounds.height * 0.18)
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(360))
                    guard comparison?.entries.first?.id == value.entries.first?.id else { return }
                    controller.fit(rect)
                }
            }
        } else if let stage = comparisonStage {
            comparisonStage = nil
            withAnimation(reduceMotion ? nil : RailMotion.gesture) { stageSelection = stage }
        }
    }

    private func finishComparison(_ id: String?) {
        let current = comparison
        showComparison(nil)
        if let entry = current?.entries.first(where: { $0.id == id }) { current?.choose(entry.index) }
    }

    private func closeJourneyEditor(saved: Bool = false) {
        let restore = !saved && !controller.draftMap.pins.isEmpty ? preDraftCamera : nil
        preDraftCamera = nil
        #if targetEnvironment(macCatalyst)
        editorReturnCard = nil
        #endif
        showComparison(nil)
        controller.cancelAutoFocus()
        controller.selectionMapRect = nil
        controller.acceptsDraftMap = false
        controller.onDraftPin = nil
        editorMapSelection = nil
        controller.draftPreviewTrain = nil
        controller.draftMap = DraftMapSnapshot(revision: 0, pins: [])
        journeyEditorRecordID = nil
        journeySaveAttemptID = nil
        journeySaveFailureDetail = nil
        journeyEditor = nil
        if let restore { controller.restoreDraftCamera(restore) }
    }

    private func commitJourneyEditor(_ train: Train, launch: JourneyEditorLaunch) {
        guard journeySaveAttemptID == nil else { return }
        let train = BundledRegistry.upgrade(train)

        let persistence: Task<RideLibrary.SaveResult, Never>
        let rollback: @MainActor () -> Bool
        if journeyEditorRecordID == nil && launch.isNew {
            guard let attempt = editing.addAndPersist(train) else { return }
            journeyEditorRecordID = attempt.id
            persistence = attempt.persistence
            rollback = attempt.rollback
        } else {
            let attempt = editing.replaceAndPersist(
                train, replacing: journeyEditorRecordID ?? launch.originalID ?? launch.train.id)
            guard let task = attempt.persistence, let undo = attempt.rollback else { return }
            switch attempt.outcome {
            case .saved:
                journeyEditorRecordID = train.id
            case let .savedKeepingID(keptID, _):
                journeyEditorRecordID = keptID
            case .refusedImportRunning, .notFound:
                return
            }
            persistence = task
            rollback = undo
        }

        let attemptID = UUID()
        journeySaveAttemptID = attemptID
        Task { @MainActor in
            let saved = await persistence.value
            guard journeySaveAttemptID == attemptID else { return }
            journeySaveAttemptID = nil
            guard saved.saved else {
                if rollback() { journeyEditorRecordID = nil }
                journeySaveFailureDetail = saved.error ?? ""
                return
            }
            if case .detail(let oldID, _) = panelSheet, let savedID = journeyEditorRecordID, savedID != oldID {
                journeyMenuSelection = JourneyCardLease(
                    owner: savedID, previous: journeyMenuSelection?.previous, revision: itineraries.selectionRevision)
                sheet = .detail(savedID)
            }
            if launch.isNew { signal(.saved) }
            closeJourneyEditor(saved: true)
        }
    }

    /// One destination's page, as a view of its own.
    ///
    /// `tabPage` composes the page; this is what MOUNTS it, and the two are
    /// separate for a reason that is not style. `TabView`'s builder folds its
    /// four `Tab`s into one value, and each one is built on top of the last —
    /// so the four pages accumulate on the main thread's stack, and the tab
    /// bar's own type names all four of them at once. That type is deep enough
    /// that instantiating its metadata recurses about forty frames on its own.
    ///
    /// Measured on an iPhone 16 Pro, whose main thread has 1,008 KB of stack:
    /// the first page reached its header row with 94 KB left, the second with
    /// 91, the third with 54, and the fourth with 13 — and the frame after
    /// that walked into the guard page. `EXC_BAD_ACCESS`, "Could not determine
    /// thread index for stack guard region", every time. Rotating is what made
    /// it certain rather than occasional: the docked card builds the same
    /// four pages INLINE in `body` (the sheet hosts them in a controller of
    /// its own, which is a stack of its own), and UIKit's rotation runs that
    /// body nested inside thirty-odd frames of its own transition machinery.
    ///
    /// None of this is reproducible in the simulator, where the main thread is
    /// a macOS main thread with 8 MB: twenty scenarios across iOS 26.5 and
    /// 27.0 — rotation, landscape launch, every tab, every sheet, the whole
    /// network drawn over Tokyo — all passed while the device failed on every
    /// single rotation.
    ///
    /// Erasing the page's type is what ends the accumulation. The tab bar's
    /// type stops naming the pages, and each page's content is built when
    /// SwiftUI asks THIS view for its body — from the graph's own stack, not
    /// from inside the pages built before it. The erased type is the same
    /// concrete type on every update, so the subtree keeps its identity, its
    /// scroll offsets and its focus.
    private func page<Content: View>(
        _ tab: PrimaryTab,
        @ViewBuilder content: @escaping () -> Content
    ) -> WorkspacePage {
        WorkspacePage {
            AnyView(tabPage(tab, content: content))
        }
    }

    private func tabPage<Content: View>(
        _ tab: PrimaryTab,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        WorkspacePanelPage {
            PanelHeader(
                title: panelTitle(for: tab),
                tabHeadings: PrimaryTab.allCases.map {
                    WorkspacePanelHeading(
                        title: panelTitle(for: $0),
                        hasSubtitle: !(panelSubtitle(for: $0)?
                            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true),
                        actionCount: $0.headerActionCount)
                },
                subtitle: panelSubtitle(for: tab)
            ) {
                panelActions(for: tab)
            }
        } content: {
            content()
        }
    }


    /// §5.3's scope, and the same answer as a set of ids for the map filter.
    ///
    /// Memoised together because the two are the same pass: `mapRides` used to
    /// rebuild the id set out of this list on every body evaluation, which on
    /// the Passport destination made a sheet drag a per-frame scan of every
    /// journey. See ``WorkspaceDerived``.
    ///
    /// Three filters, not two. A journey the record does not say was ridden is
    /// not in the numbers (see ``RailCore/RideLedger``), so it must not
    /// be on the coverage map either: §5.3.2 draws "the same records the
    /// numbers counted, and only those", and a line under a percentage that
    /// does not include it is the map contradicting the figure above it.
    private var statisticsScope: (trains: [Train], ids: Set<String>) {
        let trains = scopedTrains
        let date = statistics.selectedDate
        let region = regionScope
        let members = statistics.areaMemberIDs(statisticsArea)
        return derived.statisticsScope(
            trains: trains, region: region, date: date, year: statistics.selectedYear,
            groupID: statistics.selectedJourneyGroupID, dates: statistics.dateSelection,
            areaKey: statisticsArea?.rawValue ?? "", memberIDs: members
        )
    }

    private func openData() {
        presentationHost.afterTeardown { sheet = .utility(.data) }
    }

    private func openSettings() {
        presentationHost.afterTeardown { sheet = .utility(.settings) }
    }

    /// §5.3's Passport, by its plainer name. The coverage map it used to draw
    /// inside itself is the root map now — one basemap for all three
    /// destinations, which is what stopped this screen from being a second
    /// `MKMapView` over the first one.
    /// The statistics destination's own presentation anchor — the first sheet
    /// in this app that is not raised through `WorkspaceSheet`.
    ///
    /// `WorkspaceSheet`'s note says why there is normally one anchor: four
    /// `isPresented` bindings racing for it is how a "Delete" dialog swallows
    /// the editor opening behind it. That is about four bindings on ONE view.
    /// `.utility`'s note states the other half — the shell cannot present these
    /// at all, because it is already presenting the resident sheet and one
    /// controller cannot present two.
    ///
    /// Neither says a destination inside that sheet may not have an anchor of
    /// its own, and it can: `ConsoleSweepTests.walkStatisticsShare` opens this
    /// one and then walks the shared anchor's sheets in the same run, with
    /// nothing in the console about presenting twice. What makes it safe is
    /// that the destinations are mutually exclusive — only the tab on screen
    /// can be trying to present.
    @State private var statisticsScopePresented = false
    /// The one share composer (pass 3): every Share entry sets this.
    @State private var shareRequest: ShareRequest?

    private func showGroupStatistics(_ id: String?) {
        regionScope = nil
        statisticsArea = nil
        statistics.selectYear(nil)
        statistics.selectJourneyGroup(id)
    }

    private var statisticsPanel: some View {
        PassportWorkspaceView(
            itineraries: itineraries,
            statistics: statistics,
            region: $regionScope,
            area: statisticsArea,
            derived: derived,
            selectGroup: showGroupStatistics,
            openJourney: { train, row in
                // Statistics opens a record without changing map selection.
                guard journeyEditor == nil, sheet == nil else { return }
                prepareTripMotion(train, from: row, fromMap: false)
                sheet = .detail(train.id)
            })
        .accessibilityHidden(statisticsScopePresented)
    }

    // MARK: - the panel header (§9.5.6: 左上大标题, 右上功能按钮)

    /// The title changes with the destination or selected journey, never its height.
    private func panelTitle(for tab: PrimaryTab) -> String {
        if showsGroups && tab.isJourneyList { return localization.text("ios.journeyGroup.groups") }
        return switch tab {
        case .stats:
            localization.text("nav.stats", fallback: "Stats")
        case .upcoming, .all, .search:
            localization.text(
                listTab(for: tab) == .history ? "ios.tab.history" : "ios.tab.upcoming",
                fallback: listTab(for: tab) == .history ? "History" : "Upcoming")
        }
    }

    private func panelSubtitle(for tab: PrimaryTab) -> String? {
        if showsGroups && tab.isJourneyList { return nil }
        switch tab {
        case .stats:
            // Nothing. §5.3.1's Scope is the pair of capsules in the action
            // row beside this title — always visible, at every sheet stop —
            // and the subtitle used to spell the date one of them already
            // states. One value, one place it is written.
            return nil
        case .upcoming, .all:
            guard let loaded = itineraries.loaded else { return nil }
            let days = journeyDays(loaded, list: listTab(for: tab), query: "")
            let journeys = days.reduce(0) { $0 + $1.trains.count }
            return selectedDate == Dates.allDates
                ? localization.journeyText(
                    "ios.journey.listSummary",
                    [
                        "journeys": .number(Double(journeys)),
                        "days": .number(Double(days.count)),
                    ],
                    fallback: "{journeys} journeys · {days} days")
                : localization.journeyText(
                    "ios.journey.daySummary",
                    ["journeys": .number(Double(journeys))],
                    fallback: "{journeys} journeys")
        case .search:
            let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !needle.isEmpty, let loaded = itineraries.loaded else { return nil }
            let journeys = journeyDays(loaded, list: listTab(for: tab), query: needle)
                .reduce(0) { $0 + $1.trains.count }
            return localization.journeyText(
                "ios.journey.daySummary",
                ["journeys": .number(Double(journeys))],
                fallback: "{journeys} journeys")
        }
    }

    /// The function buttons, top right.
    ///
    /// The row is the destination's own scope and its own verb, then the
    /// Utility entry §4.1 requires in one place on every surface.
    ///
    /// ## The two scope buttons (§5.1, §5.3.1)
    ///
    /// Upcoming, All Journeys and 統計 each carry a round DATE button and a
    /// round REGION button, in that order, and they are the same two controls
    /// on all three. The date filter used to be a submenu inside the gear —
    /// the reader's own report is that a filter is not a setting, and a scope
    /// that has to be found under 設定 is one nobody finds. The region used to
    /// exist on 統計 alone, as a capsule wide enough to spell its value.
    ///
    /// Round and unlabelled, both of them state their value the only way a
    /// glyph can: ``SheetIconLabel/isActive`` tints the button when the scope
    /// is narrowed. What they are scoped TO is one tap away, and the menu
    /// marks it.
    ///
    /// Search keeps its date filter in the gear. It is the one destination
    /// whose question is the query, and its header already carries the `+`.
    private func panelActions(for tab: PrimaryTab) -> some View {
        return WorkspacePanelActions(
            tab: tab,
            scopeFilter: {
                if tab.isJourneyList {
                    Button {
                        RailTrace.mark("Button")
                        searchFocused = false
                        if !showsGroups, stageSelection == .compact { performTogglePanel() }
                        withAnimation(RailMotion.animation(RailMotion.spring, reduceMotion: reduceMotion)) {
                            showsGroups.toggle()
                        }
                    } label: {
                        SheetIconLabel(systemImage: showsGroups ? "list.bullet" : "folder",
                                       isActive: showsGroups || itineraries.groupVisibility.active)
                            .railSymbolChange()
                    }
                    .accessibilityLabel(localization.text(showsGroups ? "ios.journeyGroup.trips" : "ios.journeyGroup.groups"))
                    .accessibilityIdentifier("journeyGroupsButton")
                    journeyFilterMenu
                } else { statisticsFilterMenu }
            },
            share: {
                if tab.isJourneyList { journeysShareButton } else { statisticsShareButton }
            },
            destinationMenu: {
                WorkspaceUtilityMenuItems(onOpenData: openData, onOpenSettings: openSettings)
            })
    }

    // The gear (in `panelActions` above) holds the two utilities only: the
    // date filter lives in the Journeys filter button on every list mode,
    // "Clear selection" is the journey card's own close button, and
    // Save/Restore my rides are in Data Library. Legend and sources are map
    // chrome on every layout now, the Duo toolbar included.

    /// The regions the globe menu offers: the ones this store has journeys in.
    ///
    /// Never date-filtered and never scope-filtered, or choosing a region
    /// would empty the menu that chose it — the same rule ``statisticsDates``
    /// keeps for the calendar beside it. Ridden or not, planned or past: a
    /// journey on record in a region is a reason that region can be scoped to,
    /// and the three destinations that share this control each answer a
    /// different question about that record.
    private var scopableRegions: [Region] {
        derived.regions(in: scopedTrains)
    }

    /// What the scope control reads, 全部 included.
    private var regionScopeName: String {
        if selection == .stats, let statisticsArea {
            return localization.text(
                statisticsArea.localizationKey, fallback: statisticsArea.fallbackName)
        }
        guard let regionScope else {
            return localization.text("ios.region.all", fallback: "All regions")
        }
        return localization.text(
            regionScope.localizationKey, fallback: regionScope.fallbackName)
    }

    /// §5.3.1's date Scope, in the header row rather than in a card.
    ///
    /// It used to live inside 當日統計, where the numbers it scopes are — a
    /// reasonable place for it while the daily block was its own card. The
    /// daily block is now a stamp inside the passport page, and a control
    /// buried a scroll into the panel cannot be found from the top of it.
    /// Here it is the neighbour of the region button, which is the other half
    /// of the same scope, and both are on screen at every sheet stop.
    ///
    /// It changes the statistics only. §5.3.1: "Passport 的日期 Scope 独立于
    /// Journeys 筛选，切换后不扰动旅程列表" — ``journeyFilterMenu`` is the
    /// other tabs' filter and is a different value with a different owner.
    ///
    /// Pass 3: the period and the region are one control, the same filter
    /// button Journeys has. The region value is shared with Journeys; the
    /// period stays the statistics' own (§5.3.1), so it opens the existing
    /// period and group picker from the menu.
    private var statisticsFilterMenu: some View {
        Menu {
            Section(localization.countryText("country.label", fallback: "Region")) {
                regionMenuItems
            }
            Section(localization.text("ios.stats.scope")) {
                Button {
                    RailTrace.mark("Button")
                    presentationHost.afterTeardown { statisticsScopePresented = true }
                } label: {
                    Label(
                        localization.text("ios.stats.periodItem", fallback: "Period and groups…"),
                        systemImage: "calendar")
                }
                .accessibilityIdentifier("statisticsPeriodItem")
            }
            hideTripsSection
        } label: {
            SheetIconLabel(
                systemImage: "line.3.horizontal.decrease",
                isActive: regionScope != nil || !statistics.dateSelection.isEmpty
                    || statistics.selectedJourneyGroupID != nil || tripHide.isActive,
                badge: tripHide.activeCount)
        }.railTraceTap("Menu")
        .popover(isPresented: $statisticsScopePresented) {
            StatisticsScopePicker(
                statistics: statistics,
                availableDates: statisticsDates,
                groups: statisticsJourneyGroups,
                region: regionScope,
                selectGroup: showGroupStatistics)
                .presentationCompactAdaptation(.sheet)
        }
        .accessibilityLabel(Text(localization.text("ios.stats.filter", fallback: "Statistics filter")))
        .accessibilityValue(Text("\(regionScopeName), \(statisticsScopeLabel)"))
        .accessibilityIdentifier("statisticsFilterButton")
    }

    private var statisticsJourneyGroups: [JourneyGroup] { itineraries.orderedJourneyGroups }

    private var statisticsScopeLabel: String {
        if let groupID = statistics.selectedJourneyGroupID {
            return statisticsJourneyGroups.first { $0.id == groupID }?.name
                ?? localization.text("ios.journeyGroup.all")
        }
        return localization.statisticsDateScopeLabel(statistics.dateSelection)
    }

    /// Choice availability ignores the active date and group filter, so
    /// switching classification always offers all ridden days in this region/year.
    private var statisticsDates: [String] {
        guard let loaded = itineraries.loaded else { return [] }
        let visible = scopedLoaded(loaded)
        return derived.scopedDates(
            trains: visible.trains, days: visible.days, region: regionScope,
            year: statistics.selectedYear,
            scopeKey: statisticsArea?.rawValue ?? "",
            memberIDs: statistics.areaMemberIDs(statisticsArea))
    }

    /// The Journeys list's one scope control: region and date in a single
    /// menu. Stats has the same control (``statisticsFilterMenu``) with the
    /// same region section; its period stays its own (§5.3.1). The region
    /// section offers Japan's areas only on Stats: the list has no way to
    /// place a journey in an island without its solved route.
    private var journeyFilterMenu: some View {
        Menu {
            Section(localization.countryText("country.label", fallback: "Region")) {
                regionMenuItems
            }
            if let loaded = itineraries.loaded {
                Section(localization.journeyText("ios.journey.dateFilter", fallback: "Date filter")) {
                    dateFilterMenuContent(loaded, dates: journeyDates(for: selection, in: loaded))
                }
            }
            hideTripsSection
        } label: {
            SheetIconLabel(
                systemImage: "line.3.horizontal.decrease",
                isActive: regionScope != nil || selectedDate != Dates.allDates || tripHide.isActive,
                badge: tripHide.activeCount)
        }.railTraceTap("Menu")
        .accessibilityLabel(Text(localization.text("ios.journey.filter", fallback: "Filter")))
        .accessibilityValue(Text("\(regionScopeName), \(dateBucketLabel(selectedDate))"))
        .accessibilityIdentifier("journeyFilterButton")
    }

    /// The filter's second half on every tab: hide whole regions, years or
    /// months (``TripHideFilter``), and the one reset.
    @ViewBuilder
    private var hideTripsSection: some View {
        Section {
            Button {
                RailTrace.mark("Button")
                presentationHost.afterTeardown { sheet = .hideTrips }
            } label: {
                Label(
                    tripHide.isActive
                        ? localization.text("ios.hide.menuActive", params: ["n": .number(Double(tripHide.activeCount))],
                                            fallback: "Show regions and months… (\(tripHide.activeCount) hidden)")
                        : localization.text("ios.hide.menu", fallback: "Show regions and months…"),
                    systemImage: tripHide.isActive ? "eye.slash" : "eye")
            }
            .accessibilityIdentifier("tripHideMenuItem")
            if tripHide.isActive {
                Button {
                    RailTrace.mark("Button")
                    tripHide.showAll()
                } label: {
                    Label(localization.text("ios.hide.showAll", fallback: "Show all"), systemImage: "eye")
                }
                .accessibilityIdentifier("tripHideShowAllMenuItem")
            }
        }
    }

    /// §5.3.1's region scope. It is the Region section of both destinations'
    /// filter button, which is TINTED whenever the scope is narrowed.
    ///
    /// ## Only the regions the reader has been to
    ///
    /// The menu lists the regions this store actually holds journeys in, not
    /// the catalog's five. A scope that can only ever produce an empty list is
    /// not a choice — 澳門 offered to somebody who has never ridden there is a
    /// button whose whole effect is to blank the screen they were reading, and
    /// they then have to work out which of the six entries undoes it.
    ///
    /// 全部地區 is always there, and it is the reason this can be safe to
    /// narrow: it is the absence of the scope rather than a sixth region, so
    /// the way back is on the menu whatever the store contains. A reader whose
    /// last journey in a region is deleted while scoped to it keeps that scope
    /// — the list says it is empty and 全部地區 is one tap away — rather than
    /// having the app silently move them somewhere they did not ask to be.
    @ViewBuilder
    private var regionMenuItems: some View {
            // 全部 first, and above a divider: it is not a sixth region, it is
            // the absence of the scope the other five apply.
            Button {
                RailTrace.mark("Button")
                regionScope = nil
                statisticsArea = nil
            } label: {
                Label(
                    localization.text("ios.region.all", fallback: "All regions"),
                    systemImage: regionScope == nil ? "checkmark" : "globe.asia.australia")
            }
            if !scopableRegions.isEmpty { Divider() }
            ForEach(scopableRegions) { candidate in
                if selection == .stats, candidate == .jp {
                    japanAreaMenu
                } else {
                    Button {
                        RailTrace.mark("Button")
                        selectRegion(candidate)
                    } label: {
                        Label(
                            localization.text(
                                candidate.localizationKey, fallback: candidate.fallbackName),
                            systemImage: candidate == regionScope ? "checkmark" : "map")
                    }
                }
            }
    }

    private func selectRegion(_ region: Region) {
        if region != .jp { statisticsArea = nil }
        regionScope = region
        controller.cancelAutoFocus()
        controller.fit(region.completeNetworkExtent)
    }

    /// Japan expands into island and Honshu choices only on the statistics tab.
    private var japanAreaMenu: some View {
        Menu {
            Button {
                RailTrace.mark("Button")
                selectStatisticsArea(nil)
            } label: {
                Label(
                    localization.text("ios.area.japanAll", fallback: "Japan (all)"),
                    systemImage: regionScope == .jp && statisticsArea == nil ? "checkmark" : "map")
            }
            Divider()
            areaButton(.hokkaido)
            Menu {
                Button {
                    RailTrace.mark("Button")
                    selectStatisticsArea(.honshu)
                } label: {
                    Label(
                        localization.text("ios.area.honshuAll", fallback: "Honshu (all)"),
                        systemImage: statisticsArea == .honshu ? "checkmark" : "map")
                }
                Divider()
                ForEach(StatisticsArea.honshuAreas) { area in areaButton(area) }
            } label: {
                Label(
                    localization.text(StatisticsArea.honshu.localizationKey,
                                      fallback: StatisticsArea.honshu.fallbackName),
                    systemImage: StatisticsArea.honshu.systemImage)
            }.railTraceTap("Menu")
            areaButton(.shikoku)
            areaButton(.kyushu)
            areaButton(.okinawa)
        } label: {
            Label(
                localization.text(Region.jp.localizationKey, fallback: Region.jp.fallbackName),
                systemImage: regionScope == .jp ? "checkmark" : "map")
        }.railTraceTap("Menu")
    }

    private func areaButton(_ area: StatisticsArea) -> some View {
        Button { RailTrace.mark("Button"); selectStatisticsArea(area) } label: {
            Label(
                localization.text(area.localizationKey, fallback: area.fallbackName),
                systemImage: statisticsArea == area ? "checkmark" : area.systemImage)
        }
    }

    private func selectStatisticsArea(_ area: StatisticsArea?) {
        regionScope = .jp
        statisticsArea = area
        controller.cancelAutoFocus()
        if let area, let extent = JapanAreaGrid.shared.extent(of: area.leaves) {
            controller.fit(extent)
        } else {
            controller.fit(Region.jp.completeNetworkExtent)
        }
    }

    /// §5.3.5's share, for the numbers.
    ///
    /// A picture is what somebody actually posts at the end of a year of
    /// travelling. It sits in the header for the reason the two scope buttons
    /// do: it is a thing this destination can do, and §9.5.6 gives every
    /// destination one row for exactly those.
    ///
    /// The composer owns rendering and its independent date scope; this button
    /// only opens it once the current figures are available to seed it.
    private var journeysShareButton: some View {
        Menu {
            let trains = scopedTrains
            let ahead = aheadIDs
            let current = shareListTrains
            Button {
                RailTrace.mark("Button")
                shareJourneys(current, title: shareListTitle)
            } label: {
                Label(localization.text("ios.share.currentList"), systemImage: "list.bullet")
            }
            .disabled(current.isEmpty)
            Section {
                let upcoming = localization.text("ios.tab.upcoming")
                let history = localization.text("ios.tab.history")
                Button {
                    RailTrace.mark("Button")
                    shareJourneys(trains.filter { ahead.contains($0.id) }, title: upcoming)
                } label: {
                    Label(upcoming, systemImage: "calendar")
                }
                .disabled(!trains.contains { ahead.contains($0.id) })
                .accessibilityIdentifier("shareUpcoming")
                Button {
                    RailTrace.mark("Button")
                    shareJourneys(trains.filter { !ahead.contains($0.id) }, title: history)
                } label: {
                    Label(history, systemImage: "clock.arrow.circlepath")
                }
                .disabled(!trains.contains { !ahead.contains($0.id) })
                .accessibilityIdentifier("shareHistory")
            }
            let groups = JourneyGroupCatalog.groups(in: trains)
            Menu {
                if groups.isEmpty {
                    Text(localization.text("ios.journeyGroup.noGroups"))
                }
                ForEach(groups) { group in
                    Button(group.name) {
                        RailTrace.mark("Button")
                        shareJourneys(trains.filter { $0.belongs(to: group.id) }, title: group.name)
                    }
                    .accessibilityIdentifier("shareGroup-\(group.id)")
                }
            } label: {
                Label(localization.text("ios.journeyGroup.groups"), systemImage: "folder")
            }.railTraceTap("Menu")
        } label: {
            SheetIconLabel(systemImage: "square.and.arrow.up")
        }.railTraceTap("Menu")
        .accessibilityLabel(Text(localization.text("ios.share.listButton", fallback: "Share journeys")))
        .accessibilityIdentifier("journeysShareButton")
    }

    private func shareJourneys(_ trains: [Train], title: String) {
        guard !trains.isEmpty else { return }
        openShare(ShareRequest(scope: .list, list: (trains, title)))
    }

    private var statisticsShareButton: some View {
        Button {
            RailTrace.mark("Button")
            openShare(ShareRequest(scope: .statistics))
        } label: {
            SheetIconLabel(systemImage: "square.and.arrow.up")
        }
        .accessibilityLabel(Text(localization.text("ios.stats.shareImage")))
        #if targetEnvironment(macCatalyst)
        .accessibilityAction(.default) {
            guard statistics.view != nil else { return }
            openShare(ShareRequest(scope: .statistics))
        }
        #endif
        .disabled(statistics.view == nil)
        .accessibilityIdentifier("statisticsShareButton")
    }

    // MARK: - §5.1 (new): what is coming

    /// The journeys that have not happened yet, soonest first.
    ///
    /// "Not yet" is decided by the record, not by a live service: §1.1
    /// forbids implying departures, delays or operation. A trip is filed
    /// under Upcoming or past once, when it is added, and stays there until
    /// the reader moves it — see `TripListRules`. A record from before that
    /// field keeps the date rule: dated on or after today is upcoming; an
    /// undated one is not — it has no position on a calendar to be ahead of,
    /// and putting it here would be claiming one.
    ///
    /// **Today is the ride's, not the device's.** With four networks in one
    /// store there are five answers to "what day is it" at any instant, and
    /// the one that decides whether a journey is still ahead is the one where
    /// the journey is: a Tokyo ride dated 2026-08-27 stopped being upcoming
    /// when Japan reached the 28th, not when London did six hours later. One
    /// `Date()` for all four, so that two rides in one region cannot land on
    /// different days by being asked a millisecond apart.
    private var upcomingScope: WorkspaceDerived.Upcoming {
        let today = todayByRegion()
        let trains = scopedTrains
        let region = regionScope
        let scopedDate = selectedDate
        return derived.upcoming(
            trains: trains, today: today, region: region, date: scopedDate
        ) {
            WorkspaceJourneyRules.upcomingScope(
                trains: trains, regionCode: region?.code, selectedDate: scopedDate,
                todayByRegion: Dictionary(uniqueKeysWithValues: today.map { ($0.key.code, $0.value) }),
                rule: Region.scopeRule)
        }
    }

    /// Today, on each of the four clocks.
    ///
    /// One `Date()` for all of them, so that two rides in one region cannot
    /// land on different days by being asked a millisecond apart — and one
    /// owner, so that "is this ahead of me", "is this behind me" and "may the
    /// statistics count this yet" cannot come to answer against different
    /// todays. See ``RegionToday``, which is that owner.
    ///
    /// Nothing about the STATISTICS is asked of it. What the passport counts
    /// is a stated fact on the record, not a date — see
    /// ``RailCore/RideLedger``.
    private func todayByRegion() -> [Region: String] {
        RegionToday.byRegion()
    }

    // MARK: - where the map opens

    /// The box the map opens on, once something can answer for it.
    ///
    /// Two of the three modes answer immediately, because neither depends on
    /// the rides: a reader who has said 全球, or named a country, gets it in
    /// the same breath as the map. Only 自動 waits, and it waits on the rides
    /// rather than on the rail packages — see the framing task above.
    private var launchExtent: MKCoordinateRegion? {
        // An unrecognised stored value is `auto`, not a crash: preferences
        // outlive the builds that wrote them.
        switch LaunchMapScope(rawValue: launchScope) ?? .auto {
        case .world:
            return Region.everyNetworkExtent
        case .region:
            let region = Region(rawValue: launchScopeRegion) ?? .jp
            return region.isEnabled ? region.networkExtent : Region.eastAsiaNetworkExtent
        case .auto:
            switch itineraries.state {
            case .idle, .loading:
                return nil
            case .failed:
                return Region.eastAsiaNetworkExtent
            case .loaded(let loaded):
                let today = todayByRegion()
                guard let first = LaunchJourneySelector.first(
                    in: loaded.trains,
                    today: { train in today[Region.resolved(train)] }
                ) else {
                    // A route-only sample is not a journey. In particular, a
                    // loaded Macao network demonstration must not turn the
                    // neutral empty-store view into a Macao launch.
                    return Region.eastAsiaNetworkExtent
                }
                return Region.resolved(first).networkExtent
            }
        }
    }

    /// What the opening move is waiting on, as something cheap to compare.
    ///
    /// `LoadState` is not `Equatable` and ``launchExtent`` can cost a pass over
    /// every ride; this is read on every body evaluation, so it is neither.
    private var launchFramingKey: String {
        switch itineraries.state {
        case .idle: "idle"
        case .loading: "loading"
        case .failed: "failed"
        case .loaded(let loaded): "loaded:\(loaded.trains.count)"
        }
    }

    private func emptyJourneyList(upcoming: Bool) -> some View {
        VStack(spacing: RailSpacing.s12) {
            Image(systemName: upcoming ? "calendar" : "tram")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(upcoming
                ? localization.journeyText("ios.journey.noUpcoming", fallback: "No upcoming journeys.")
                : localization.journeyText("ios.journey.emptyTitle", fallback: "No journeys yet"))
                .font(.headline)
                .multilineTextAlignment(.center)
            HStack(spacing: RailSpacing.s12) {
                Button {
                    RailTrace.mark("Button")
                    perform(JourneyPresentation.PrimaryAction.add, on: nil)
                } label: {
                    Label(localization.text("ios.addTrip.new", fallback: "New trip"), systemImage: "plus")
                }
                .buttonStyle(.railSecondary)
                Button {
                    RailTrace.mark("Button")
                    if upcoming { selection = .all }
                    else { perform(SecondaryAction.importData, on: nil) }
                } label: {
                    Text(upcoming ? localization.text("ios.tab.history", fallback: "History")
                         : localization.countryText("ios.journey.importJSON", fallback: "Import JSON"))
                        .frame(minWidth: RailSize.touch, minHeight: RailSize.touch)
                        .contentShape(.rect)
                }
                .buttonStyle(RailPressStyle())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, RailSpacing.s24)
        .padding(.top, RailSpacing.s24)
        // Scrollable so it survives the compact stop and an accessibility
        // text size, where an empty state can be taller than the panel.
        .modifier(ScrollableIfNeeded())
    }

    // MARK: - the wide-window workspace

    /// The docked card's own margin from the window's edges. Read from
    /// `WorkspaceLayoutPolicy` rather than restated as a local 16, because
    /// `mode`'s own breakpoint now spends that same number twice deciding
    /// whether a window is wide enough to dock a card at all — a local
    /// constant here could drift from the one the policy actually measured
    /// against.
    private static let dockTabLift: CGFloat = 2
    private static let dockInset = CGFloat(WorkspaceLayoutPolicy.dockInset)

    /// The one wide-window composition: a full-window map with the same menu
    /// the phone presents as a resident sheet, docked as a floating card on
    /// the leading edge instead.
    ///
    /// This used to be two shapes — a two-column split for medium windows and
    /// a native three-column `NavigationSplitView` with its own `List`
    /// sidebar above 1,180 pt — and the wider of the two is gone. It drew
    /// iPadOS's own top tab capsule where the phone and the two-column
    /// composition both drew a bottom tab bar, so which of the reader's four
    /// destinations was a tap away, and which chrome was even on screen,
    /// depended on a window's WIDTH rather than on what the reader was doing.
    /// One docked card covers normal windows from 692 pt up and landscape
    /// windows from 632 pt up, on iPad and Mac Catalyst alike, and it is a
    /// function of window size the same way
    /// `mapLayout` is: no idiom check, no Catalyst check.
    ///
    /// The card now retracts and expands between the phone sheet's own three
    /// stops — compact, half, full — instead of always drawing expanded.
    /// There is no system sheet here to measure a fraction of the window and
    /// hand back a height, so its room determines `BottomChromeMetrics` and
    /// the selected stop determines the card's height. The adjacent toggle
    /// changes that stop; the title remains an ordinary header.
    /// Both Duo displays keep navigation and map controls in the same right
    /// rail. The card stays mounted when hidden, preserving tabs and drafts.
    @available(iOS 27.1, *)
    private func hingedWorkspaceLayout(expandedDisplay: Bool, containerWidth: CGFloat) -> some View {
        withPresentations(DuoWorkspaceShell(selection: Binding(
            get: { tabSelection },
            set: { tab in
                guard journeyEditor == nil, tab != tabSelection else { return }
                tabSelection = tab
                sidebarMenuHidden = false
                if stageSelection == .compact { stageSelection = .medium }
            }), map: {
                map
            }, usesKeyboardMenu: !expandedDisplay && searchFocused,
               preservesMenuBounds: searchFocused, containerWidth: containerWidth,
               panel: { tab, size, safe in
                hingedCardLayout(size: size, safe: safe, expandedDisplay: expandedDisplay,
                                 tab: pageTab(tab))
            }, controls: {
                DuoMapToolbar(controller: controller, onLayers: { openMapPanel(info: false) },
                        onInfo: { openMapPanel(info: true) },
                        isMenuHidden: sidebarMenuHidden,
                        onToggleMenu: expandedDisplay ? { sidebarMenuHidden.toggle() } : nil,
                        onSelectPage: !expandedDisplay && searchFocused ? { tab in
                            guard journeyEditor == nil else { return }
                            workspaceTabSelection.wrappedValue = tab
                            searchFocused = false
                            if stageSelection == .compact { stageSelection = .medium }
                        } : nil)
            }))
            .overlay(alignment: .topTrailing) {
                MapLocationRefusal(controller: controller).padding(RailSpacing.mapChromeInset)
            }
            .onChange(of: expandedDisplay) { _, expanded in
                if !expanded { sidebarMenuHidden = false }
            }
    }

    private func hingedCardLayout(size: CGSize, safe: EdgeInsets, expandedDisplay: Bool,
                                  tab: PrimaryTab) -> some View {
        let inset: CGFloat = 12
        // The native tab/navigation host has already inset this overlay.
        // Deducting its safe areas again separates the card from the sidebar.
        let width = max(0, size.width)
        let height = max(0, size.height)
        let panelWidth = max(0, min(380, width - inset * 2))
        let room = max(0, height - inset * 2)
        let header = WorkspaceMenuMetrics.headerContentHeight(
            titleRow: headerTitleRow, stacked: false, drawsSubtitle: true)
            + WorkspaceMenuMetrics.topInset + WorkspaceMenuMetrics.bottomInset
        let metrics = BottomChromeMetrics(
            screenHeight: room, compactRow: header,
            isAccessibilitySize: dynamicTypeSize.isAccessibilitySize,
            minimumStage: expandedDisplay ? .medium : .compact, compactFloor: header)
        let showsMenu = (!expandedDisplay || !sidebarMenuHidden) && !hidesWorkspaceMenu
        let cardHeight = metrics.height(of: metrics.available(stageSelection))
        let bottom: CGFloat = 0
        let obstruction = safe.trailing + inset
            + (showsMenu && bottom == 0 ? panelWidth + inset : WorkspaceMenuMetrics.touchSide)

        return ZStack(alignment: .bottomTrailing) {
            DockedCard(
                    content:
                        hingedWorkspacePage(tab)
                            .environment(\.horizontalSizeClass, .compact)
                            .environment(\.railOnDockSurface, true)
                            .environment(\.railPanelHeaderStacksActions, false)
                            .environment(\.railSheetStageAction, RailSheetStageAction(
                                move: { settleDock(at: $0, metrics: metrics) }, stages: metrics.stages)),
                    width: panelWidth, room: room, metrics: metrics,
                    settledStage: metrics.available(stageSelection), morph: panelMorph,
                    headerDragHeight: header,
                    headerDragTop: max(0, height - inset * 2) - cardHeight,
                    onStageChange: { applyDockStage($0, metrics: metrics) })
                    .scaleEffect(showsMenu || reduceMotion ? 1 : RailMotion.arrivalScale, anchor: .bottomTrailing)
                    .opacity(showsMenu ? 1 : 0)
                    .allowsHitTesting(showsMenu)
                    .accessibilityHidden(!showsMenu)
                    .railAnimation(RailMotion.card, value: showsMenu, reduceMotion: reduceMotion)
                    .animation(reduceMotion ? nil : RailMotion.gesture, value: stageSelection)
            .environment(panelMorph)
        }
        .frame(width: max(0, width - inset * 2), height: max(0, height - inset * 2),
               alignment: .bottomTrailing)
        .coordinateSpace(name: DockedCardDragSpace.container)
        .padding(inset)
        .onChange(of: showsMenu) { _, visible in
            if !visible { searchFocused = false }
        }
        .onAppear {
            guard tab == selection else { return }
            syncDuoObstruction(trailing: obstruction, bottom: bottom)
            rememberPanelCommand(metrics, docked: true)
        }
        .onChange(of: obstruction) { _, _ in
            if tab == selection { syncDuoObstruction(trailing: obstruction, bottom: bottom) }
        }
        .onChange(of: bottom) { _, _ in
            if tab == selection { syncDuoObstruction(trailing: obstruction, bottom: bottom) }
        }
        .onChange(of: metrics) { _, metrics in
            if tab == selection { rememberPanelCommand(metrics, docked: true) }
        }
        .onDisappear {
            guard tab == selection else { return }
            controller.trailingObstruction = 0
            controller.bottomObstruction = 0
            controller.dockedBottomMargin = nil
        }
    }

    @ViewBuilder private func hingedWorkspacePage(_ tab: PrimaryTab) -> some View {
        if let launch = journeyEditor, tab == selection {
            journeyEditorPage(launch)
        } else if addTripMenuPresented, tab == selection {
            ArrivingJourneyCard(reduceMotion: reduceMotion) { addTripPage }
        } else {
            workspacePage(tab)
        }
    }

    private func workspacePage(_ tab: PrimaryTab) -> WorkspacePage {
        switch tab {
        case .stats: page(tab) { statisticsPanel }
        case .upcoming, .all, .search: page(tab) {
            if showsGroups {
                JourneyGroupsPanel(itineraries: itineraries, page: $groupPage, didAdd: { group, trip in
                    guard showsGroups, groupPage == .adding(group.id), sheet == nil,
                          !trip.requiresRouteConfirmation, RouteScope(trip).home.isEnabled else { return }
                    latestGroupAddition = trip.id
                    controller.requestAutoFocus(.journey(trip.id), enabled: true)
                }, openTrip: { pick($0, from: $1) }, openStatistics: { group in
                    showGroupStatistics(group.id)
                    selection = .stats
                }, onDelete: { id in
                    if statistics.selectedJourneyGroupID == id { statistics.selectJourneyGroup(nil) }
                })
                .railLevel(.presentation)
                .railPageArrival(RailMotion.anchoredTransition(reduceMotion: reduceMotion, anchor: .topTrailing))
            } else {
                journeysPanel(tab).railLevel(.content).railPageArrival(.opacity)
            }
        }
        }
    }

    // MARK: - two destinations (UI reorganization pass 2)

    /// The page the Journeys list shows when its tab is chosen: the query's
    /// results while there is one, otherwise the remembered list mode.
    private var currentJourneyPage: PrimaryTab {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? journeyMode : .search
    }

    /// The tab bar's value; `tabSelection` and `selection` are kept in step
    /// by the two `onChange` handlers on the workspace root.
    private var workspaceTabSelection: Binding<WorkspaceTab> {
        #if targetEnvironment(macCatalyst)
        // Catalyst can forward native tab selection while a SwiftUI overlay
        // covers the bar. Never let a release under the card trigger Add.
        Binding(get: { tabSelection }, set: { tab in
            guard sheet == nil, journeyEditor == nil else { return }
            tabSelection = tab
        })
        #else
        $tabSelection
        #endif
    }

    /// The page each tab shows. Only the selected list can be searching; the
    /// other list shows itself.
    private func pageTab(_ tab: WorkspaceTab) -> PrimaryTab {
        switch tab {
        case .stats: .stats
        case .upcoming: selection == .search && journeyMode == .upcoming ? .search : .upcoming
        case .history: selection == .search && journeyMode == .all ? .search : .all
        case .add: listTab(for: selection) == .history ? .all : .upcoming
        }
    }

    /// Which tab a page belongs to; a search belongs to the list it searches.
    private func listTab(for page: PrimaryTab) -> WorkspaceTab {
        switch page {
        case .stats: .stats
        case .upcoming: .upcoming
        case .all: .history
        case .search: journeyMode == .all ? .history : .upcoming
        }
    }

    /// The store's trips minus hidden regions, years and months. The SAME
    /// arrays until the store or a choice changes (``TripHideFilter``).
    private var scopedTrains: [Train] {
        itineraries.loaded.map { tripHide.scoped($0).trains } ?? []
    }

    private func scopedLoaded(_ loaded: ItineraryStore.Loaded) -> ItineraryStore.Loaded {
        guard tripHide.needsScoping(loaded) else { return loaded }
        let scoped = tripHide.scoped(loaded)
        var copy = loaded
        copy.trains = scoped.trains
        copy.days = scoped.days
        return copy
    }

    /// Every journey in the Upcoming list (``TripListRules/isUpcoming(_:today:)``:
    /// its stored list, or for a legacy record dated today or later on its
    /// region's clock): the line between Upcoming and History, whatever the
    /// filter says. History is exactly the rest.
    private var aheadIDs: Set<String> {
        let trains = itineraries.loaded?.trains ?? []
        let today = todayByRegion()
        return derived.aheadIDs(trains: trains, today: today) {
            Set(WorkspaceJourneyRules.upcomingScope(
                trains: trains, regionCode: nil, selectedDate: Dates.allDates,
                todayByRegion: Dictionary(uniqueKeysWithValues: today.map { ($0.key.code, $0.value) }),
                rule: Region.scopeRule).map(\.id))
        }
    }

    /// Keep only the days' journeys that belong to `list`.
    private func partitioned(
        _ days: [ItineraryStore.Loaded.Day], for list: WorkspaceTab
    ) -> [ItineraryStore.Loaded.Day] {
        guard list == .upcoming || list == .history else { return days }
        return derived.listDays(days, ahead: aheadIDs, wantsAhead: list == .upcoming)
    }

    /// Whether the other list has a match for a query this list has none
    /// for. Only asked once this list's search came back empty.
    private func otherListMatches(_ query: String, in list: WorkspaceTab) -> Bool {
        guard itineraries.loaded != nil else { return false }
        let ahead = aheadIDs
        return scopedTrains.contains { train in
            ahead.contains(train.id) == (list == .upcoming)
                && JourneySearchMatcher.matches(
                    train, query: query, alsoNamed: localization.localizedStationNames(of:))
        }
    }

    /// Under the search field: recent searches and the most ridden stations in
    /// an empty box; with text, the top completion and, for a query this list
    /// has no match for, up to three of the engine's corrections drawn from
    /// this list's journeys only (see ``journeySearchRequest``).
    @ViewBuilder
    private var journeySuggestionLines: some View {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        // Keep the completion with the visible result snapshot during a
        // background refresh. Removing it shifts the card's landing row.
        let completed = journeySearch.completed
        let current = completed == journeySearchRequest
        let refreshingResults = !needle.isEmpty && !journeySearch.days.isEmpty
            && completed?.query == needle && completed?.date == selectedDate
        if selection == .search, current || refreshingResults {
            if needle.isEmpty {
                SearchSuggestionChips(chips: recentJourneySearches.map { .init(kind: .recent, label: $0, text: $0) },
                                      identifierPrefix: "journeySearchRecent") { query = $0.text }
                SearchSuggestionChips(chips: journeySearch.frequentNames.map { .init(kind: .frequent, label: $0, text: $0) },
                                      identifierPrefix: "journeySearchFrequent") { query = $0.text }
            } else {
                SearchSuggestionChips(chips: journeyTypingChips(for: needle),
                                      identifierPrefix: "journeySearchSuggestion") { query = $0.text }
                    .allowsHitTesting(current)
                    .accessibilityHidden(!current)
            }
        }
    }

    private func journeyTypingChips(for needle: String) -> [SearchSuggestionChips.Chip] {
        var chips = journeySearch.days.isEmpty
            ? SearchSuggestionChips.chips(corrections: journeySearch.corrections) : []
        if let completion = journeySearch.completion, completion != needle {
            chips.insert(.init(kind: .completion, label: completion, text: completion), at: 0)
        }
        return chips
    }

    private var journeySearchRegionCode: String { regionScope?.code ?? "all" }

    private var recordGateState: RecentSearchRecordGate.State {
        .init(query: query, isSearchTab: selection == .search,
              isCurrent: journeySearch.completed == journeySearchRequest,
              hasResults: !journeySearch.days.isEmpty)
    }

    private func commitRecentJourneySearch() {
        recentJourneySearches = RecentSearchStore.record(
            query.trimmingCharacters(in: .whitespacesAndNewlines), box: .journeys,
            regionCode: journeySearchRegionCode, defaults: searchPreferences)
    }

    /// Return pressed: records now, or as soon as the debounced search catches up.
    private func submitJourneySearch() {
        if recordGate.submit(recordGateState) { commitRecentJourneySearch() }
    }

    // MARK: - Add trip (pass 3)

    /// Import JSON can resume a reviewed document. Starting a fresh paste
    /// via Add trip resets its text, region and destination.
    private func presentImport() {
        guard sheet == nil, journeyEditor == nil, importFlow.report != nil else {
            presentAddTrip()
            return
        }
        searchFocused = false
        sheet = .importData
    }

    /// The tab bar's Add trip button. Its menu is the one home for adding
    /// trips; the empty state and ⌘N are its shortcuts.
    private func presentAddTrip() {
        guard journeyEditor == nil, sheet?.surfaceKind != .tripCard else { return }
        importFlow.destination = JourneyGroupDestination()
        searchFocused = false
        sidebarMenuHidden = false
        if stageSelection == .compact { stageSelection = .medium }
        if sheet != nil {
            sheet = nil
            presentationHost.afterTeardown { addTripMenuPresented = true }
        } else {
            addTripMenuPresented = true
        }
    }

    private var addTripPage: some View {
        AddTripMenu(destination: $importFlow.destination, groups: itineraries.orderedJourneyGroups,
                    cancel: { addTripMenuPresented = false }, choose: openTripChoice)
    }

    private func openTripChoice(_ choice: AddTripMenu.Choice) {
        addTripMenuPresented = false
        switch choice {
        case .new:
            var train = newJourneyScaffold(in: defaultRegion)
            train.journeyGroup = importFlow.destination.group(in: itineraries.orderedJourneyGroups)
            presentJourneyEditor(JourneyEditorLaunch(train: train, isNew: true, originalID: nil))
        case .file:
            addTripFileImporter = true
        case .paste:
            importFlow.load("", origin: .pasted)
            sheet = .importData
        case .guide:
            sheet = .transferGuide
        }
    }

    private func syncDuoObstruction(trailing: CGFloat, bottom: CGFloat) {
        controller.leadingObstruction = 0
        controller.dockedMenuEdge = nil
        controller.bottomObstruction = bottom
        controller.dockedBottomMargin = bottom > 0 ? bottom : nil
        controller.trailingObstruction = trailing
    }

    private func sideBySideLayout(in geometry: GeometryProxy, panelWidth: CGFloat) -> some View {
        let safeAreaLeading = geometry.safeAreaInsets.leading
        // Kept out of `applyDockObstruction`'s inputs on purpose: the covered
        // strip is a function of the card's WIDTH, not its height, so the
        // camera does not get reframed every time the card breathes between
        // its stops — only when the window itself, or the card's width in
        // it, actually changes.
        // The card's bottom margin is measured from the window's edge, not
        // from the home indicator's safe area (see the padding below).
        let safeAreaBottom = geometry.safeAreaInsets.bottom
        let dockBottomGap = max(Self.dockInset, safeAreaBottom)
        let room = geometry.size.height + safeAreaBottom - Self.dockInset - dockBottomGap
        let metrics = BottomChromeMetrics(
            screenHeight: room,
            compactRow: BottomChromeMetrics.compactTabBand + compactHeaderRows,
            isAccessibilitySize: dynamicTypeSize.isAccessibilitySize,
            tripMinimum: tripMinimum.map { min(room, $0 + Self.dockTabLift) },
            keepsTripSourceHeight: keepsTripSourceHeight)
        return ZStack(alignment: .bottomLeading) {
            wideMapSurface(in: geometry, panelWidth: panelWidth)
            HStack(alignment: .top, spacing: RailSpacing.s8) {
                DockedCard(
                    content: dockedMenuContent(metrics: metrics),
                    width: panelWidth,
                    room: room,
                    metrics: metrics,
                    settledStage: metrics.available(stageSelection),
                    morph: panelMorph,
                    headerDragHeight: tripHeaderHeight,
                    headerDragTop: room - metrics.height(of: metrics.available(stageSelection)),
                    onStageChange: tripMinimum != nil && !panelNestedSurface
                        ? { applyDockStage($0, metrics: metrics) } : nil)
                dockPanelToggle(metrics: metrics)
            }
            .frame(height: room, alignment: .bottomLeading)
            .coordinateSpace(name: DockedCardDragSpace.container)
            .animation(reduceMotion ? nil : RailMotion.gesture, value: metrics.tripMinimum)
            .environment(panelMorph)
            .animation(reduceMotion ? nil : RailMotion.gesture, value: stageSelection)
                // Inside the safe area, not clipped to it: the phone sheet
                // reaches the same clearance from the status bar and the home
                // indicator by riding the safe area rather than padding past
                // it, and a card floating over a full-window map needs the
                // same margin for the same reason — the window's own chrome,
                // not this view's.
                .padding([.top, .horizontal], Self.dockInset)
                // …except the bottom, which is measured from the window's
                // edge: `dockInset`, or the home-indicator inset where that is
                // larger. Padding inside the safe area put the iPad card
                // 16 + 20 pt off the bottom against 16 pt on the leading side.
                // It cannot go below the indicator's inset either: once the
                // card overlaps that zone SwiftUI hands its tab controller the
                // whole 20 pt inset, and UIKit's floating bar then drops flush
                // onto the card's bottom edge.
                .padding(.bottom, dockBottomGap - safeAreaBottom)
        }
        .onAppear {
            applyDockObstruction(panelWidth, safeAreaLeading: safeAreaLeading)
            applyDockLogoMargin(bottomGap: dockBottomGap, safeAreaBottom: safeAreaBottom)
            rememberPanelCommand(metrics, docked: true)
        }
        .onChange(of: metrics) { _, metrics in
            rememberPanelCommand(metrics, docked: true)
        }
        .onChange(of: dockBottomGap) { _, gap in
            applyDockLogoMargin(bottomGap: gap, safeAreaBottom: safeAreaBottom)
        }
        .onChange(of: panelWidth) { _, width in
            applyDockObstruction(width, safeAreaLeading: safeAreaLeading)
        }
        .onChange(of: safeAreaLeading) { _, leading in
            applyDockObstruction(panelWidth, safeAreaLeading: leading)
        }
        // The card is only real while this composition is mounted. Without
        // this, a resize down to `.compactOverlay` would leave the map
        // framing and MapKit's own Legal label shifted off a card that no
        // longer exists — `mapLayout`'s own `.onAppear` is the other half of
        // this handoff.
        .onDisappear {
            controller.leadingObstruction = 0
            controller.dockedMenuEdge = nil
            controller.dockedBottomMargin = nil
        }
    }

    /// The phone's own menu, unmodified apart from the size class it reads.
    /// This is the STORED content `DockedCard` hosts as its shell — the
    /// frame and surface live there; the adjacent toggle owns resizing.
    ///
    /// `workspaceTabs` is what `mapLayout` puts inside the resident sheet —
    /// same four tabs, same pages, same resident-layer state. The only
    /// difference here is `.horizontalSizeClass`: a docked card is between
    /// 300 and 440 pt wide, which is a compact width whatever the surrounding
    /// window is, and forcing the environment to say so is what keeps its
    /// `TabView` drawing the phone's bottom tab bar instead of iPadOS's top
    /// tab capsule, which is what a `.regular` class would otherwise draw
    /// once the window itself is wide enough to be `.sideBySide` at all.
    ///
    /// Applied INSIDE `withPresentations` rather than around this whole
    /// function's result, so a sheet or confirmation dialog presented from
    /// the card keeps the WINDOW's own size class — full-width on iPad,
    /// exactly as `mapLayout`'s sheets already are — rather than inheriting a
    /// forced-compact presentation style meant only for the tab bar.
    ///
    /// `stageSelection` is shared with the phone sheet's own state — a
    /// rotation between the two compositions keeps the reader's stop instead
    /// of resetting it, the same way `detentBinding(_:)` keeps it for a
    /// rotation that stays on the phone.
    private func dockedMenuContent(metrics: BottomChromeMetrics) -> some View {
        withPresentations(
            workspaceTabs(panelSheet: panelSheet)
                .environment(\.horizontalSizeClass, .compact)
                .environment(\.railOnDockSurface, true)
                // The system bar sits 2 pt closer to the card's bottom than to
                // its sides; lifting it by that much makes all three gaps
                // 11.5 pt.
                .padding(.bottom, Self.dockTabLift)
                // Expose the same panel sizes to assistive technology as the
                // adjacent toggle offers to touch and keyboard users.
                .environment(
                    \.railSheetStageAction,
                    RailSheetStageAction(
                        move: { requested in
                            settleDock(at: requested, metrics: metrics)
                        },
                        stages: metrics.stages)
                )
                // The tab pages (the journey rows) ask where their popups go.
                .environment(\.presentGroupPicker, groupPickerPresenter)
        )
    }

    /// Non-nil when the policy gives the group picker to the panel.
    private var groupPickerPresenter: PanelGroupPickerAction? {
        let host = WorkspaceSurfacePolicy.host(
            for: .groupPicker, mode: renderedLayoutMode, isHinged: hasHingedDisplay)
        guard host == .panel else { return nil }
        return PanelGroupPickerAction(key: "panel") { id in self.sheet = .groupPicker(id) }
    }

    /// Beside the card so narrow windows retain the phone header's reading
    /// width. ⌘⌥S is the scene command, so this button is only the pointer.
    private func dockPanelToggle(metrics: BottomChromeMetrics) -> some View {
        PanelStageReader { stage in
            let next = dockToggleTarget(from: stage, metrics: metrics, docked: true)
            let label = dockToggleLabel(from: stage, metrics: metrics, docked: true)
            let pointsDown = dockToggleSymbol(from: stage, metrics: metrics, docked: true) == "chevron.down"
            Button {
                RailTrace.mark("Button")
                settleDock(at: next, metrics: metrics)
            } label: {
                Image(systemName: pointsDown ? "chevron.down" : "chevron.up")
                    .railGlyph(.control)
                    .railSymbolChange()
                    .foregroundStyle(.primary)
                    .railAnimation(RailMotion.replace, value: pointsDown, reduceMotion: reduceMotion)
                    .railMinimumTouchTarget()
            }
            .buttonStyle(.plain)
            .dynamicTypeSize(AppTypographyPolicy.supportedSizes)
            .railGlass(in: Circle(), interactive: true)
            .accessibilityLabel(Text(label))
            .help(label)
            .accessibilityIdentifier("dockPanelToggle")
            .accessibilityValue(Text(String(describing: stage)))
        }
    }

    /// iPad and Catalyst docks walk compact → half → full → compact, so a
    /// pointer can reach the stop VoiceOver already offers. A phone keeps the
    /// two-position toggle, including a landscape window wide enough to dock.
    /// An accessibility size that has no half stop wraps compact → full.
    private var dockChevronCyclesStops: Bool {
        #if targetEnvironment(macCatalyst)
        true
        #else
        UIDevice.current.userInterfaceIdiom == .pad
        #endif
    }

    private func dockToggleTarget(
        from stage: SheetStage, metrics: BottomChromeMetrics, docked: Bool
    ) -> SheetStage {
        if docked && dockChevronCyclesStops {
            let current = metrics.available(stage)
            let stages = metrics.stages
            guard let index = stages.firstIndex(of: current) else {
                return stages.first ?? .compact
            }
            return stages[(index + 1) % stages.count]
        }
        // Accessibility layouts can omit the medium stop. Reopening must
        // choose an offered open stop, never resolve back to compact.
        let openStage = metrics.stages.contains(lastOpenDockStage)
            && lastOpenDockStage != .compact ? lastOpenDockStage : .expanded
        return stage == .compact ? openStage : .compact
    }

    private func dockToggleLabel(
        from stage: SheetStage, metrics: BottomChromeMetrics, docked: Bool
    ) -> String {
        let next = dockToggleTarget(from: stage, metrics: metrics, docked: docked)
        if docked && dockChevronCyclesStops {
            switch next {
            case .compact:
                return localization.text("ios.sheet.collapse", fallback: "Collapse panel")
            case .medium:
                return localization.text("ios.sheet.half", fallback: "Half-height panel")
            case .expanded:
                return localization.text("ios.sheet.expand", fallback: "Expand panel")
            }
        }
        return stage == .compact
            ? localization.text("ios.panel.reopen", fallback: "Expand panel")
            : localization.text("ios.sheet.collapse", fallback: "Collapse panel")
    }

    private func dockToggleSymbol(
        from stage: SheetStage, metrics: BottomChromeMetrics, docked: Bool
    ) -> String {
        if docked && dockChevronCyclesStops {
            let next = dockToggleTarget(from: stage, metrics: metrics, docked: docked)
            return next == .compact ? "chevron.down" : "chevron.up"
        }
        return stage == .compact ? "chevron.up" : "chevron.down"
    }

    private func rememberPanelCommand(_ metrics: BottomChromeMetrics, docked: Bool) {
        panelCommandContext = PanelCommandContext(metrics: metrics, isDocked: docked)
        installRailCommands()
    }

    private func performTogglePanel() {
        guard let context = panelCommandContext else { return }
        let stage = context.metrics.available(stageSelection)
        settleDock(
            at: dockToggleTarget(from: stage, metrics: context.metrics, docked: context.isDocked),
            metrics: context.metrics)
    }

    /// The journey editor (and the search sheets it presents, including
    /// local fill and the timetable picker) and the import sheet own their
    /// own fields. Workspace ⌘N / ⌘F would land underneath them.
    private var presentedEditorOwnsShortcuts: Bool {
        if journeyEditor != nil || dialog != nil || tripUtility != nil { return true }
        #if targetEnvironment(macCatalyst)
        if case .detail = sheet { return true }
        #endif
        switch sheet {
        case .importData, .transferGuide:
            return true
        case .detail, .hideTrips, .mapInfo, .mapLayers, .station, .chooseRide, .line, .chooseLine, .groupPicker, .utility, nil:
            return false
        }
    }

    private var canOpenSettings: Bool {
        guard journeyEditor == nil, dialog == nil else { return false }
        #if targetEnvironment(macCatalyst)
        if case .detail = sheet { return !panelNestedSurface && tripUtility == nil && shareRequest == nil }
        #else
        if case .detail = panelSheet { return !panelNestedSurface && tripUtility == nil }
        #endif
        return sheet == nil
    }

    private func openMapPanel(info: Bool) {
        #if targetEnvironment(macCatalyst)
        guard canOpenSettings else { return }
        if case .detail = sheet {
            tripUtility = info ? .info : .layers
            return
        }
        #endif
        guard sheet?.surfaceKind != .tripCard else { return }
        sheet = info ? .mapInfo : .mapLayers
    }

    private func installRailCommands() {
        railCommands.canOpenSettings = canOpenSettings
        railCommands.canPerform = true
        railCommands.canCreateOrSearch = !presentedEditorOwnsShortcuts
        railCommands.canPresentPanels = journeyEditor == nil && sheet == nil && dialog == nil
        railCommands.newJourneyTitle = localization.text(
            "ios.newJourney", fallback: "New journey")
        railCommands.searchTitle = localization.text("ios.tab.search")
        railCommands.settingsTitle = localization.text("ios.settings") + "…"
        railCommands.performSettings = {
            guard self.canOpenSettings else { return }
            #if targetEnvironment(macCatalyst)
            if case .detail = self.sheet {
                self.tripUtility = .settings
                return
            }
            #else
            if case .detail = self.panelSheet { self.sheet = nil }
            #endif
            self.openSettings()
        }
        railCommands.zoomInTitle = localization.text("ios.zoomIn", fallback: "Zoom in")
        railCommands.zoomOutTitle = localization.text("ios.zoomOut", fallback: "Zoom out")
        railCommands.toggleNetworkTitle = localization.text(
            "ios.network.toggle", fallback: "Toggle railway network")
        railCommands.previousDateTitle = localization.text(
            "ios.date.previous", fallback: "Previous date")
        railCommands.nextDateTitle = localization.text(
            "ios.date.next", fallback: "Next date")
        railCommands.routesTitle = localization.countryText("map.routes", fallback: "Train routes")
        railCommands.stationsTitle = localization.text("ios.layers.networkStations", fallback: "Stations")
        railCommands.stationNamesTitle = localization.text(
            "ios.layers.networkStationNames", fallback: "Station names")
        railCommands.layersTitle = localization.text("map.layers", fallback: "Map layers")
        railCommands.addDateTitle = localization.countryText("btn.addDate", fallback: "Add date")
        railCommands.allDatesTitle = localization.countryText("date.all", fallback: "All dates")
        railCommands.followDateTitle = localization.journeyText(
            "toggle.currentDate", fallback: "Map shows the selected date only")
        railCommands.mapMenuTitle = localization.text("ios.keyboard.map", fallback: "Map")
        railCommands.dateMenuTitle = localization.text("ios.keyboard.date", fallback: "Date")
        railCommands.northUpTitle = localization.text("ios.keyboard.northUp", fallback: "North up")
        railCommands.fitSelectionTitle = localization.text(
            "ios.keyboard.fitSelection", fallback: "Fit selected route")
        railCommands.fitNetworkTitle = localization.text(
            "ios.keyboard.fitNetwork", fallback: "Fit railway network")
        railCommands.panLeftTitle = localization.text("ios.keyboard.panLeft", fallback: "Pan left")
        railCommands.panRightTitle = localization.text("ios.keyboard.panRight", fallback: "Pan right")
        railCommands.panUpTitle = localization.text("ios.keyboard.panUp", fallback: "Pan up")
        railCommands.panDownTitle = localization.text("ios.keyboard.panDown", fallback: "Pan down")
        railCommands.canStepDate = itineraries.loaded.map { availableDates($0).count > 0 } ?? false
        if let context = panelCommandContext {
            let stage = context.metrics.available(stageSelection)
            railCommands.togglePanelTitle = dockToggleLabel(
                from: stage, metrics: context.metrics, docked: context.isDocked)
        } else {
            railCommands.togglePanelTitle = localization.text(
                "ios.panel.reopen", fallback: "Expand panel")
        }
        railCommands.performNewJourney = {
            guard !self.presentedEditorOwnsShortcuts else { return }
            self.presentJourneyEditor(JourneyEditorLaunch(
                train: self.newJourneyScaffold(in: self.defaultRegion),
                isNew: true, originalID: nil))
        }
        railCommands.performSearch = {
            guard !self.presentedEditorOwnsShortcuts, self.panelSheet == nil else { return }
            self.sidebarMenuHidden = false
            if self.selection == .stats { self.selection = self.currentJourneyPage }
            if self.stageSelection == .compact { self.performTogglePanel() }
            Task { @MainActor in
                await Task.yield()
                self.searchFocused = true
            }
        }
        railCommands.performZoomIn = { self.controller.zoomIn() }
        railCommands.performZoomOut = { self.controller.zoomOut() }
        railCommands.performTogglePanel = { self.performTogglePanel() }
        railCommands.performToggleNetwork = { self.controller.showsNetwork.toggle() }
        railCommands.performPreviousDate = { self.stepSelectedDate(-1) }
        railCommands.performNextDate = { self.stepSelectedDate(1) }
        railCommands.performToggleRoutes = { self.controller.layers.routes.toggle() }
        railCommands.performToggleStations = { self.controller.layers.networkStations.toggle() }
        railCommands.performToggleStationNames = { self.controller.layers.networkStationNames.toggle() }
        railCommands.performShowLayers = {
            #if targetEnvironment(macCatalyst)
            self.openMapPanel(info: false)
            #else
            guard self.journeyEditor == nil, self.sheet == nil, self.dialog == nil else { return }
            self.sheet = .mapLayers
            #endif
        }
        railCommands.performResetNorth = { self.controller.resetNorth() }
        railCommands.performFitSelection = { self.controller.fitToSelection() }
        railCommands.performFitNetwork = { self.controller.fitToNetwork() }
        railCommands.performPan = { self.controller.pan(horizontal: $0, vertical: $1) }
        railCommands.performAddDate = {
            guard self.journeyEditor == nil, self.sheet == nil, self.dialog == nil else { return }
            self.dialog = .addDate
        }
        railCommands.performAllDates = { self.selectDate(Dates.allDates) }
        railCommands.performToggleDateFollow = { self.mapFollowsSelectedDate.toggle() }
    }

    /// One small value replaces seven generic observer layers on the already
    /// large workspace body. Every field is one of the former observer inputs,
    /// so command titles, availability and handlers refresh at the same times.
    private var railCommandRefreshKey: RailCommandRefreshKey {
        RailCommandRefreshKey(
            stage: stageSelection,
            language: localization.language,
            journeyEditorPresented: journeyEditor != nil,
            sheetID: sheet?.id,
            settingsEnabled: canOpenSettings,
            dialogPresented: dialog != nil,
            selectedDate: selectedDate,
            loadedDates: itineraries.loaded?.days.map(\.date) ?? [],
            manualDates: manualDates.dates)
    }

    private func stepSelectedDate(_ delta: Int) {
        guard let loaded = itineraries.loaded else { return }
        let dates = [Dates.allDates] + availableDates(loaded)
        guard dates.count > 1 else { return }
        let current = dates.firstIndex(of: selectedDate) ?? 0
        selectDate(dates[min(max(0, current + delta), dates.count - 1)])
    }

    private func settleDock(at requested: SheetStage, metrics: BottomChromeMetrics) {
        withAnimation(RailMotion.animation(RailMotion.gesture, reduceMotion: reduceMotion)) {
            applyDockStage(requested, metrics: metrics)
        }
    }

    // Header releases already have a velocity-tracked transaction from
    // DockedCard. Keep its translation reset and stage change in that spring.
    private func applyDockStage(_ requested: SheetStage, metrics: BottomChromeMetrics) {
        // The source height is only a landing pad for the list morph.
        // Once the user leaves it, medium denotes the four-action stop.
        if metrics.hasTripSourceStop, requested != .medium {
            keepsTripSourceHeight = false
        }
        // A card in the panel needs room: the dock does not drop to compact.
        let target = metrics.available(panelSheet != nil && requested == .compact ? .medium : requested)
        if target == .compact, stageSelection != .compact {
            lastOpenDockStage = stageSelection
        } else if target != .compact {
            lastOpenDockStage = target
        }
        stageSelection = target
        panelMorph.update(
            stage: target,
            expansion: metrics.headerExpansionProgress(for: metrics.height(of: target)))
    }

    /// Tell the controller how much of the map's leading edge the card is
    /// covering, so both halves of §9.5.6's clearance rule — "frame this"
    /// and MapKit's own Legal label — read the strip the reader can actually
    /// see rather than the strip behind the card.
    ///
    /// `bottomObstruction` is reset to zero rather than left alone: nothing
    /// in this composition sits over the map's bottom edge, and a window that
    /// crossed into `.sideBySide` FROM `.compactOverlay` would otherwise carry
    /// the phone sheet's last reported height in ``RailMapController`` forever.
    ///
    /// `safeAreaLeading` accounts for a gap the root `GeometryReader` does
    /// not: it reports the safe-area-INSET size, but the map itself
    /// `.ignoresSafeArea()`, so on a notched phone in landscape the card's
    /// `.padding(Self.dockInset)` lands `safeAreaInsets.leading` further from
    /// the map's own left edge than `panelWidth + 2 × dockInset` alone would
    /// say — the card's trailing edge sits over map content this number
    /// leaves unaccounted for otherwise.
    /// Puts the bottom of MapKit's Apple Maps logo on the bottom of the
    /// card's tab bar. That bar sits 12 pt inside the card on every side (the
    /// system bar with `dockedMenuContent`'s lift, and the Mac's own bar), so
    /// its bottom is `bottomGap + 12` above the window's edge. MapKit measures
    /// its layout margin from the safe area, and the logo's glyphs sit 11 pt
    /// above that margin.
    private func applyDockLogoMargin(bottomGap: CGFloat, safeAreaBottom: CGFloat) {
        let barBottom = bottomGap + RailSpacing.s12
        let logoGlyphPadding: CGFloat = 11
        controller.dockedBottomMargin = max(0, barBottom - safeAreaBottom - logoGlyphPadding)
    }

    private func applyDockObstruction(_ panelWidth: CGFloat, safeAreaLeading: CGFloat) {
        controller.leadingObstruction = panelWidth + Self.dockInset * 2 + safeAreaLeading
        // The card's own far edge, for the focus fit's free area
        // (`FocusFramePolicy`). Stored, not acted on: a fit reads it when one
        // is requested, so this never moves the camera.
        controller.dockedMenuEdge = panelWidth + Self.dockInset + safeAreaLeading
        controller.bottomObstruction = 0
    }

    /// One map composition for the wide workspace. Kept separate from
    /// ``sideBySideLayout(in:panelWidth:)`` so the docked card's own
    /// `ZStack` reads as "map, then card" rather than as one long body.
    private func wideMapSurface(in geometry: GeometryProxy, panelWidth: CGFloat) -> some View {
        let railPresent = geometry.size.height >= railHeight + RailSpacing.s24
        return WorkspaceMapChrome(
            placement: .sideBySide(
                railPresent: railPresent),
            map: map,
            controls: controlStack())
        // Floating controls align to the actual viewport.
        .frame(width: geometry.size.width, height: geometry.size.height,
               alignment: .bottomTrailing)
        .onPreferenceChange(RailControlHeightKey.self) { height in
            if abs(height - railHeight) > 0.5 { railHeight = height }
        }
    }

    /// Which layer is on top. §4.4: closing a journey is returning to the list,
    /// and it does not clear the date filter.
    private var selectedTrain: Train? {
        guard let id = itineraries.selectedTrainID else { return nil }
        return itineraries.loadedTrain(id: id)
    }

    // MARK: - shared parts

    /// Withheld until the map exists: `MKCompassButton` cannot be built
    /// without an `MKMapView`, and showing the stack without it would leave a
    /// gap that fills in a frame later.
    @ViewBuilder
    private func controlStack() -> some View {
        controlStackBody
    }

    @ViewBuilder
    private var controlStackBody: some View {
        if controller.isMapReady, let mapView = controller.mapView {
            MapControlBar(
                mapView: mapView, controller: controller,
                onLayers: { openMapPanel(info: false) },
                onInfo: { openMapPanel(info: true) })
            // The buttons' real frame, for the focus fit's free area
            // (`FocusFramePolicy`): measured on the bar itself, inside the
            // bleed padding and the offset below, so it is where the buttons
            // are drawn. Stored only; a fit reads it when one is requested.
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { frame in
                controller.controlColumnFrame = frame
            }
            // The native interactive glass grows beyond its resting shape on
            // touch-down. This is drawing room, not a clipping viewport.
            .padding(MapControlBar.interactionBleed)
            // Keep the resting buttons at their original 12 pt screen margin
            // after adding the interaction bleed.
            .offset(x: MapControlBar.interactionBleed)
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    /// §11.2's answer for one journey. The only caller of the resolver in the
    /// journey surfaces, so the priority order lives in one tested place.
    private func presentation(for train: Train) -> JourneyPresentation {
        JourneyPresentationResolver.selected(
            train: train,
            route: JourneyBridge.routeState(
                for: train.id, routes: riddenRoutes,
                pendingConfirmationIDs: itineraries.pendingConfirmationIDs,
                localization: localization))
    }

    // MARK: - §5.1 the journey list

    private func journeyDays(
        _ loaded: ItineraryStore.Loaded, list: WorkspaceTab, query: String
    ) -> [JourneyDay] {
        // Upcoming includes overnight rides on their second day when filtered.
        let days: [JourneyDay]
        if list == .upcoming && query.isEmpty {
            days = upcomingScope.days
        } else {
            let matches = filteredDays(loaded, region: query.isEmpty ? regionScope : nil, query: query)
            days = partitioned(matches, for: list)
        }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        if let id = itineraries.groupVisibility.solo {
            return days.compactMap { day in
                let members = day.trains.filter { $0.belongs(to: id) }
                return members.isEmpty ? nil : JourneyDay(date: day.date, trains: members)
            }
        }
        #endif
        return days
    }

    /// The Journeys destination: its own search field, the list mode and the list.
    ///
    /// The field is drawn here rather than left to `.searchable`, and that is
    /// the fix rather than a preference. `.searchable` was attached to the
    /// `TabView`, which on iOS 26 hands the field to the semantic Search role —
    /// and the role presents it by MORPHING THE TAB BAR, which this app has
    /// switched off: `railPersistentTabBar()` sets
    /// `tabBarMinimizeBehavior(.never)` so the bar stays positionally
    /// continuous across Docked / Half / Full (§14.3). The two requirements are
    /// in direct conflict, and the bar won, silently — the search destination
    /// shipped with nothing on it that could be typed into, at every stop.
    ///
    /// It was never only an iOS 26 problem, which is what settles the choice:
    /// `legacyWorkspaceTabs` has no search role at all, so on iOS 17–25 the
    /// same `.searchable` had no field to give either. A destination whose
    /// whole job is a query cannot depend on machinery that only one OS
    /// version has and this app has disabled there.
    private func journeysPanel(_ page: PrimaryTab) -> some View {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let list = listTab(for: page)
        return VStack(spacing: 0) {
            JourneySearchField(query: $query, onSubmit: submitJourneySearch, isFocused: $searchFocused,
                               isWorkspaceSearch: true)
            if page == .search { journeySuggestionLines }
            #if os(iOS) && !targetEnvironment(macCatalyst)
            if let id = itineraries.groupVisibility.solo,
               let group = itineraries.orderedJourneyGroups.first(where: { $0.id == id }) {
                Button { RailTrace.mark("Button"); itineraries.groupVisibility.isolate(id) } label: {
                    Label(group.name, systemImage: "xmark.circle.fill").lineLimit(1)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(RailPalette.accent.opacity(0.12), in: Capsule())
                }
                .buttonStyle(JTMButtonStyle())
                .accessibilityLabel(localization.text("ios.journeyGroup.restore") + " " + group.name)
                .accessibilityIdentifier("clearSoloGroup")
            }
            #endif
            journeyListState(searchQuery: page == .search ? needle : "", partition: list)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        #if targetEnvironment(macCatalyst)
        .onKeyPress(.escape) {
            guard sheet == nil, journeyEditor == nil, dialog == nil,
                  !searchFocused, itineraries.selectedTrainID != nil else { return .ignored }
            RailMotion.withoutAnimation { selectFromMap([]) }
            return .handled
        }
        #else
        .background { keyboardShortcuts.railPassThrough() }
        #endif
        .task(id: journeySearchRegionCode) {
            recentJourneySearches = RecentSearchStore.load(
                .journeys, regionCode: journeySearchRegionCode, defaults: searchPreferences)
        }
        .onChange(of: journeySearch.completed) { _, _ in
            if recordGate.completed(recordGateState) { commitRecentJourneySearch() }
        }
        .onChange(of: query) { _, _ in recordGate.queryChanged() }
    }

    private func journeyList(_ days: [JourneyDay], grouped: Bool, overdueAt now: Date? = nil) -> some View {
        List {
            ForEach(days) { day in
                if grouped {
                    JourneyDayDivider(date: day.date, count: day.trains.count)
                }
                ForEach(day.trains, id: \.id) { train in
                    journeyRow(train, overdueAt: now)
                }
            }
        }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        .railAnimation(JTMMotion.layout, value: itineraries.groupVisibility.solo, reduceMotion: reduceMotion)
        #endif
        .listStyle(.plain)
        .listSectionSpacing(.custom(2))
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder
    private func journeyListState(searchQuery: String, partition: WorkspaceTab) -> some View {
        switch itineraries.state {
        case .idle, .loading:
            workspaceStatus(JourneyPresentationResolver.workspace(phase: .loading))
        case .failed(let message):
            workspaceUnavailable(
                JourneyPresentationResolver.workspace(phase: .failed(.load(message))),
                systemImage: "exclamationmark.triangle")
        case .loaded(let loaded) where !loaded.days.isEmpty && tripHide.needsScoping(loaded)
                && tripHide.scoped(loaded).days.isEmpty:
            // Every trip is in a hidden region or month: say so, with the reset.
            VStack(spacing: RailSpacing.s8) {
                Image(systemName: "eye.slash").font(.largeTitle).foregroundStyle(.tertiary)
                Text(localization.text("ios.hide.allHidden", fallback: "All trips are hidden by the filter."))
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button(localization.text("ios.hide.showAll", fallback: "Show all")) { RailTrace.mark("Button"); tripHide.showAll() }
                    .buttonStyle(.railSecondary)
                    .accessibilityIdentifier("tripHideEmptyShowAll")
            }
            .frame(maxWidth: .infinity).padding(.top, RailSpacing.s24)
        case .loaded where partition == .upcoming && searchQuery.isEmpty && upcomingScope.days.isEmpty:
            emptyJourneyList(upcoming: true)
        case .loaded(let loaded):
            let days = journeyDays(loaded, list: partition, query: searchQuery)
            let grouped = selectedDate == Dates.allDates || !searchQuery.isEmpty
            Group {
                if partition == .upcoming {
                    TimelineView(.everyMinute) { context in
                        journeyList(days, grouped: grouped, overdueAt: context.date)
                    }
                } else {
                    journeyList(days, grouped: grouped)
                }
            }
            .overlay {
                // The spinner is for "nothing to show yet" only: `days` is
                // empty AND the in-flight search (if any) hasn't produced a
                // result — never merely "a newer query is still running",
                // since `days` keeps showing the previous completed results
                // through that window (see `filteredDays`).
                if !searchQuery.isEmpty && days.isEmpty
                    && journeySearch.completed != journeySearchRequest {
                    ProgressView()
                } else if days.isEmpty, !searchQuery.isEmpty,
                          partition != .stats,
                          case let other = (partition == .upcoming ? WorkspaceTab.history : WorkspaceTab.upcoming),
                          otherListMatches(searchQuery, in: other) {
                    // Pass 3: each list searches itself. When the other list
                    // has the match, say so and offer it, keeping the query.
                    VStack(spacing: RailSpacing.s8) {
                        Text(localization.text("ios.search.noneHere", fallback: "No matches in this list."))
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button(localization.text(other.tabLocalizationKey, fallback: other.tabFallbackName)) {
                            RailTrace.mark("Button")
                            tabSelection = other
                        }
                        .buttonStyle(.railSecondary)
                        .accessibilityIdentifier("searchOtherList")
                    }
                    .padding(.top, RailSpacing.s24)
                } else if days.isEmpty, partition == .history, searchQuery.isEmpty,
                          selectedDate == Dates.allDates {
                    emptyJourneyList(upcoming: false)
                } else if days.isEmpty {
                    // §13.1: three empty states, three different single primary
                    // actions — and the search text is kept, not cleared.
                    workspaceUnavailable(
                        JourneyPresentationResolver.workspace(
                            phase: .empty,
                            hasSearchQuery: !searchQuery.isEmpty,
                            hasDateFilter: selectedDate != Dates.allDates),
                        systemImage: "magnifyingglass")
                }
            }
        }
    }

    /// Escape stays on a hidden button (§10.3).
    ///
    /// Escape clears the journey selection the way a tap on empty map does.
    /// New Journey, Search, zoom, and the panel toggle are scene commands
    /// on iPad and Mac. On iPhone those commands never become key commands, so
    /// `phoneKeyboardShortcuts` on the workspace layout carries them, and only
    /// on iPhone — a copy here would run the action twice. It stays hidden
    /// from VoiceOver.
    @ViewBuilder
    private var keyboardShortcuts: some View {
        // §10.3: Escape clears the journey selection and leaves the reader's
        // date filter and search where they are — the same rule as a tap on
        // empty map (§4.4), and the same code.
        Button(localization.text("ios.cancel", fallback: "Cancel")) {
            RailTrace.mark("Button")
            guard sheet == nil, journeyEditor == nil, dialog == nil else { return }
            RailMotion.withoutAnimation { selectFromMap([]) }
        }
        .keyboardShortcut(.escape, modifiers: [])
        .frame(width: 0, height: 0)
        .clipped()
        .allowsHitTesting(false)
        .disabled(sheet != nil || journeyEditor != nil || dialog != nil)
        .opacity(0)
        .accessibilityHidden(true)

    }

    /// ⌘N, ⌘F, ⌘+/⌘− and ⌥⌘S for an iPhone hardware keyboard.
    ///
    /// `RailMapCommands` owns these on iPad and Mac. SwiftUI scene commands do
    /// not install key commands on iPhone, so the same actions are hidden
    /// buttons here, and only when the idiom is phone — a second button on
    /// iPad or Mac would run the action twice. Gating matches the command
    /// items: `canPerform` for every action, and `canCreateOrSearch` for New
    /// Journey and Search.
    @ViewBuilder
    private var phoneKeyboardShortcuts: some View {
        if UIDevice.current.userInterfaceIdiom == .phone {
            Button(railCommands.newJourneyTitle) { RailTrace.mark("Button"); railCommands.newJourney() }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(!railCommands.canPerform || !railCommands.canCreateOrSearch)
                .opacity(0)
                .accessibilityHidden(true)
            Button(railCommands.searchTitle) { RailTrace.mark("Button"); railCommands.search() }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(!railCommands.canPerform || !railCommands.canCreateOrSearch)
                .opacity(0)
                .accessibilityHidden(true)
            Button(railCommands.zoomInTitle) { RailTrace.mark("Button"); railCommands.zoomIn() }
                .keyboardShortcut("+", modifiers: .command)
                .disabled(!railCommands.canPerform)
                .opacity(0)
                .accessibilityHidden(true)
            Button(railCommands.zoomInTitle) { RailTrace.mark("Button"); railCommands.zoomIn() }
                .keyboardShortcut("=", modifiers: .command)
                .disabled(!railCommands.canPerform)
                .opacity(0)
                .accessibilityHidden(true)
            Button(railCommands.zoomOutTitle) { RailTrace.mark("Button"); railCommands.zoomOut() }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(!railCommands.canPerform)
                .opacity(0)
                .accessibilityHidden(true)
            Button(railCommands.togglePanelTitle) { RailTrace.mark("Button"); railCommands.togglePanel() }
                .keyboardShortcut("s", modifiers: [.command, .option])
                .disabled(!railCommands.canPerform)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    /// One row of the journey list — see ``JourneyListRow``, which is where the
    /// row's own 78 lines and its context menu went.
    ///
    /// What stays here is only what the row cannot know: which journey the
    /// playhead is on, where a detail sheet is presented, and which dialog the
    /// workspace raises for a delete.
    ///
    /// `overdueAt` is the instant the Upcoming list checks overdue trips
    /// against; the other lists pass `nil` and mark nothing.
    private func journeyRow(
        _ train: Train, overdueAt now: Date?
    ) -> some View {
        JourneyListRow(
            train: train,
            showsDate: true,
            editing: editing,
            tracksExpansion: !reduceMotion && surfaceHost(of: .detail(train.id)) == .panel,
            select: { pick(train, from: $0) },
            setRidden: { setRidden(train, $0) },
            confirmDelete: {
                presentationHost.present(closing: sheet == nil ? nil : { sheet = nil }) {
                    dialog = .delete(train)
                }
            },
            isUpcoming: now != nil,
            isOverdue: now.map { TripListRules.isOverdue(train, clock: Region.resolved(train).clock, now: $0) } ?? false,
            setUpcoming: { setListMembership(train, $0 ? .upcoming : .past) },
            edit: { perform(SecondaryAction.edit, on: train) })
    }

    /// File a trip under Upcoming or past — the reader's decision, which the
    /// clock never makes for them. One verified commit through `replace`,
    /// like ``setRidden(_:_:)``.
    private func setListMembership(_ train: Train, _ membership: TripListMembership) {
        guard train.listMembership != membership else { return }
        var filed = train
        filed.listMembership = membership
        _ = itineraries.replace(filed, replacing: train.id)
        signal(.saved)
    }

    /// Say whether a journey was ridden, and write it down.
    ///
    /// Goes through `replace` — the one verified commit every other edit takes
    /// — rather than a store transition of its own, because that is all this
    /// is: the record's own `ride_segment` flags, set across the whole journey.
    /// See ``RailCore/RideLedger``.
    private func setRidden(_ train: Train, _ ridden: Bool) {
        guard RideLedger.hasBeenRidden(train) != ridden else { return }
        _ = itineraries.replace(RideLedger.setRidden(train, ridden), replacing: train.id)
        signal(.saved)
    }

    // MARK: - workspace-level states (§13.1, §13.2, §13.3)

    // Both drawn by ``JourneyWorkspaceStates``. These stay as the injection
    // point: the views are pure functions of a resolved presentation, and the
    // one thing they cannot be pure about — what a chosen action DOES — is
    // this workspace's `perform`.

    private func workspaceStatus(_ presentation: JourneyPresentation) -> some View {
        WorkspaceStatusView(presentation: presentation)
    }

    private func workspaceUnavailable(
        _ presentation: JourneyPresentation,
        systemImage: String,
        description: String? = nil
    ) -> some View {
        WorkspaceUnavailableView(
            presentation: presentation,
            systemImage: systemImage,
            description: description,
            perform: { perform($0, on: nil) },
            performSecondary: { perform($0, on: nil) })
    }

    // MARK: - what a resolved action actually does (§8)

    private func perform(_ action: JourneyPresentation.PrimaryAction, on train: Train?) {
        switch action {
        case .add:
            presentJourneyEditor(JourneyEditorLaunch(
                train: newJourneyScaffold(in: defaultRegion), isNew: true, originalID: nil))
        case .importData:
            presentImport()
        case .locate:
            // Fitting the open card is not a new selection. X still owes
            // the list its pre-card selection, including no highlight.
            if journeyMenuSelection?.owner != train?.id { journeyMenuSelection = nil }
            if let train { itineraries.selectedTrainID = train.id }
            if let id = train?.id ?? itineraries.selectedTrainID {
                controller.requestAutoFocus(.journey(id), enabled: true)
            } else {
                controller.fitToSelection()
            }
        case .showOnMap:
            guard let train else { return }
            _ = itineraries.toggleVisibility(train.id)
        case .rebuildRoute:
            guard let train else { return }
            _ = rebuildRoute(train)
        case .repairRoute:
            // Repair is a route choice on the editor's map, saved like any edit.
            guard let train else { return }
            presentJourneyEditor(JourneyEditorLaunch(
                train: train, isNew: false, originalID: train.id, repairsRoute: true))
        case .save:
            // §8.3: the draft and its atomic commit belong to the editor.
            if let train {
                presentJourneyEditor(JourneyEditorLaunch(
                    train: train, isNew: false, originalID: train.id))
            }
        case .retry:
            itineraries.load(from: library)
        case .clearSearch:
            query = ""
        }
    }

    private func perform(_ action: SecondaryAction, on train: Train?) {
        switch action {
        case .edit:
            if let train {
                presentJourneyEditor(JourneyEditorLaunch(
                    train: train, isNew: false, originalID: train.id))
            }
        case .duplicate:
            guard let train else { return }
            if let id = itineraries.duplicate(train.id).outcome,
               let copy = itineraries.workingTrain(id: id) {
                pick(copy)
            }
        case .hide, .show:
            guard let train else { return }
            _ = itineraries.toggleVisibility(train.id)
        case .delete:
            if let train {
                presentationHost.present(closing: sheet == nil ? nil : { sheet = nil }) {
                    dialog = .delete(train)
                }
            }
        case .inspectDetails:
            if let train { sheet = .detail(train.id) }
        case .rebuildRoute:
            guard let train else { return }
            _ = rebuildRoute(train)
        case .cancel:
            itineraries.selectedTrainID = nil
        case .importData:
            presentImport()
        case .add:
            presentJourneyEditor(JourneyEditorLaunch(
                train: newJourneyScaffold(in: defaultRegion), isNew: true, originalID: nil))
        }
    }

    /// §8.4: rebuilding regenerates route sections from the stops. It never
    /// deletes the journey, and a section that still cannot be solved stays
    /// undrawn rather than being straightened.
    @discardableResult
    private func rebuildRoute(_ train: Train) -> Int? {
        itineraries.rebuildRoute(train.id, routes: riddenRoutes)?.sections
    }

    /// The journeys the list shows, after every filter the header applies.
    ///
    /// `region` is passed rather than read off ``regionScope`` because the two
    /// destinations that use this do not want the same answer: the log and its
    /// summary are scoped to the region the globe button names, and Search is
    /// deliberately not — a query that silently skipped four networks would be
    /// a search that reports "no results" for a journey the reader can see two
    /// taps away. `nil` is every region.
    private func filteredDays(
        _ loaded: ItineraryStore.Loaded,
        region: Region?,
        query searchQuery: String = ""
    ) -> [ItineraryStore.Loaded.Day] {
        // Hidden regions and months are out of every list (TripHideFilter).
        let loaded = scopedLoaded(loaded)
        if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // `journeySearch.days` already holds exactly "the last completed
            // result": a cancelled search (superseded by a newer keystroke)
            // never touches it — see `JourneySearch.search`'s `catch {}` — so
            // it is always either this query's own answer or the previous
            // query's. Blanking here on every keystroke (while
            // `completed != journeySearchRequest`) was the bug: the 150 ms
            // debounce plus an off-main filter pass emptied the list on every
            // character typed. The matching "nothing to show yet" spinner is
            // the overlay in `journeyListState(searchQuery:partition:)`, keyed off this same array
            // being empty rather than off `completed`.
            return journeySearch.days
        }
        // Empty-query date/region filtering is cheap and memoized for the
        // header and list. Nonempty queries read only the
        // completed background result above.
        return derived.days(
            of: loaded, selectedDate: selectedDate, region: region,
            query: searchQuery,
            naming: localization.stationNamingGeneration
        ) {
            computeFilteredDays(loaded, region: region)
        }
    }

    private func computeFilteredDays(
        _ loaded: ItineraryStore.Loaded,
        region: Region?
    ) -> [ItineraryStore.Loaded.Day] {
        WorkspaceJourneyRules.filteredDays(
            loaded.days, selectedDate: selectedDate, regionCode: region?.code,
            rule: Region.scopeRule)
    }

    /// The search runs over the current LIST's journeys only, so its results
    /// and its "Did you mean" suggestion never name a trip from the other one.
    private var journeySearchRequest: JourneySearch.Request {
        let all = itineraries.loaded.map { tripHide.scoped($0).days } ?? []
        let list = listTab(for: selection)
        let days = list == .stats ? all
            : derived.listDays(all, ahead: aheadIDs, wantsAhead: list == .upcoming)
        return .init(days: days, date: selectedDate,
            query: selection == .search ? query.trimmingCharacters(in: .whitespacesAndNewlines) : "",
            naming: localization.stationNamingGeneration, wantsFrequent: selection == .search)
    }

    private func journeyDates(
        for tab: PrimaryTab, in loaded: ItineraryStore.Loaded
    ) -> [String] {
        let list = listTab(for: tab)
        return WorkspaceJourneyRules.journeyDates(
            trains: scopedTrains, regionCode: regionScope?.code, upcoming: list == .upcoming,
            history: list == .history,
            todayByRegion: Dictionary(
                uniqueKeysWithValues: todayByRegion().map { ($0.key.code, $0.value) }),
            manualDates: manualDates.dates, rule: Region.scopeRule)
    }

    /// The entries both spellings of the date filter show.
    ///
    /// The dates are passed in rather than derived here: the two destinations
    /// offer different slices of the calendar (see ``journeyDates(for:in:)``),
    /// and everything below the divider is the same everywhere.
    @ViewBuilder
    private func dateFilterMenuContent(
        _ loaded: ItineraryStore.Loaded, dates: [String]
    ) -> some View {
        Button {
            RailTrace.mark("Button")
            selectDate(Dates.allDates)
        } label: {
            Label(
                localization.countryText("date.all", fallback: "All dates"),
                systemImage: selectedDate == Dates.allDates ? "checkmark" : "calendar")
        }
        ForEach(dates, id: \.self) { date in
            Button {
                RailTrace.mark("Button")
                selectDate(date)
            } label: {
                Label(
                    dateBucketLabel(date),
                    systemImage: selectedDate == date ? "checkmark" : "calendar")
            }
        }
        Group {
            Divider()
            Button {
                RailTrace.mark("Button")
                presentationHost.present(closing: sheet == nil ? nil : { sheet = nil }) {
                    dialog = .addDate
                }
            } label: {
                Label(
                    localization.countryText("btn.addDate", fallback: "Add date"),
                    systemImage: "calendar.badge.plus")
            }
            Button(role: .destructive) {
                RailTrace.mark("Button")
                manualDates.prune(keeping: Set(loaded.days.map(\.date)))
                if selectedDate != Dates.allDates,
                    !availableDates(loaded).contains(selectedDate)
                {
                    selectDate(Dates.allDates)
                }
            } label: {
                Label(
                    localization.journeyText(
                        "btn.removeEmptyDates", fallback: "Remove empty dates"),
                    systemImage: "calendar.badge.minus")
            }
            .disabled(manualDates.isEmpty)
            Toggle(
                localization.journeyText(
                    "toggle.currentDate", fallback: "Map shows the selected date only"),
                isOn: ($mapFollowsSelectedDate).railTraced("Toggle"))
            // Beside the date filter because they are the same kind of
            // decision — what the MAP does when the list's scope
            // changes — and the web app keeps its own 自動縮放 button in the
            // date bar for the same reason.
            Toggle(autoFocusLabel, isOn: ($autoFocusZoom).railTraced("Toggle"))
        }
    }

    /// A date bucket as the reader reads it — the two sentinels need a word,
    /// a real day labels itself.
    private func dateBucketLabel(_ date: String) -> String {
        TripDateLabel.label(date, .compact, language: localization.language)
    }

    /// 自動縮放, without the separator the web app's button needs.
    ///
    /// `btn.autoFocus` is "自動フォーカス：" — a label that expects `state.on`
    /// or `state.off` to be appended, because in the browser it is one button
    /// that reports its own state. A `Toggle` reports its state itself, so the
    /// separator is trimmed rather than a fifth translation of the same two
    /// words being introduced to carry the string without it.
    private var autoFocusLabel: String {
        localization.countryText("btn.autoFocus", fallback: "Auto-focus")
            .trimmingCharacters(in: CharacterSet(charactersIn: ": \u{FF1A}\u{3000}"))
    }

    private func availableDates(_ loaded: ItineraryStore.Loaded) -> [String] {
        Dates.availableDates(loaded.trains, manualDates: manualDates.dates)
    }

    /// The same buckets, narrowed to one region.
    ///
    /// The manual dates are not narrowed: a bucket the reader created by hand
    /// belongs to no region, and dropping it under a region scope would make
    /// the empty day they just added impossible to reach.
    private func availableDates(
        _ loaded: ItineraryStore.Loaded, region: Region?
    ) -> [String] {
        guard let region else { return availableDates(loaded) }
        let trains = loaded.trains.filter { Region.resolved($0) == region }
        return Dates.availableDates(trains, manualDates: manualDates.dates)
    }


    /// New journey — and, because there is no active region any more, which
    /// region it starts in.
    ///
    /// Start with the chosen network, without carrying sample stations or routes.
    private func newJourneyScaffold(in region: Region) -> Train {
        Train(
            id: "journey_" + UUID().uuidString.replacingOccurrences(of: "-", with: ""),
            number: "", origin: "", destination: "", visible: true,
            stops: [
                Stop(name: "", stopType: "origin", rideSegment: true),
                Stop(name: "", stopType: "destination", rideSegment: true),
            ],
            region: region.code)
    }

    /// Which region a new journey starts in when the reader just taps `+`:
    /// the one they are looking at, then the one they have most rides in,
    /// then Japan.
    private var defaultRegion: Region {
        let code = WorkspaceJourneyRules.defaultRegion(
            selectedTrain: itineraries.selectedTrain, trains: itineraries.loaded?.trains ?? [],
            orderedRegionCodes: Region.enabledOrdered.map(\.code), rule: Region.scopeRule)
        return Region(rawValue: code) ?? .jp
    }

    private var editing: JourneyEditing {
        JourneyEditing(itineraries: itineraries, library: library)
    }

    // Treat nested previews as part of the same session so opening a card
    // or comparing routes preserves a manual change to the switch.
    private var usesTemporaryNetworkSetting: Bool {
        journeyEditor?.isNew == true || groupPreview != nil
            || comparison != nil || controller.tripNotePickTrainID != nil
    }

    private var groupPreview: JourneyGroupPreview? {
        guard showsGroups, selection.isJourneyList else { return nil }
        switch groupPage {
        case .library: return nil
        case .naming: return JourneyGroupPreview(groupID: nil)
        case .detail(let id), .adding(let id):
            // The workspace can restore a previously selected train after a
            // card closes. Only the current card may reveal a non-member.
            if case .detail(let cardID, _) = sheet {
                return JourneyGroupPreview(groupID: id, cardID: cardID)
            }
            return JourneyGroupPreview(groupID: id)
        }
    }

    private var mapSelectionID: String? {
        if let groupPreview { return groupPreview.cardID }
        if selection == .search, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let id = itineraries.selectedTrainID, journeyMenuSelection == nil,
           !journeySearch.days.contains(where: { $0.trains.contains(where: { $0.id == id }) }) { return nil }
        if selection == .stats, let id = itineraries.selectedTrainID,
           !statisticsScope.ids.contains(id) { return nil }
        return itineraries.selectedTrainID
    }

    #if os(iOS)
    @State private var noteRides: [RiddenRouteStore.DrawnRide] = []

    private var noteTrains: [Train] {
        if let id = controller.tripNotePickTrainID {
            return itineraries.workingTrain(id: id).map { [$0] } ?? []
        }
        let counts = controller.tripNoteMap.noteCounts
        guard !counts.isEmpty else { return [] }
        return metalTripTrains.filter { counts[$0.id] != nil }
    }
    #else
    private var noteRides: [RiddenRouteStore.DrawnRide] { [] }
    #endif

    private func publishTripNoteMap() {
        let trains = groupPreview == nil
            ? (itineraries.loaded?.trains ?? []).filter(itineraries.groupVisibility.includes)
            : scopedMapTrains
        let next = TripNoteMapSnapshot(trains: trains, selectedTrainID: mapSelectionID)
        if controller.tripNoteMap != next { controller.tripNoteMap = next }
    }

    /// The one basemap all three destinations share (§9.5.6, and the reader's
    /// own "需要三个 tab 都共用一个底图").
    ///
    /// One `MKMapView`, at the root, under the sheet. What changes between
    /// destinations is not the map but the QUESTION being asked of it, so what
    /// varies here are its inputs: which rides are drawn, and whether the
    /// complete network is on.
    private var map: some View {
        RailMapView(
            rides: noteRides,
            pickableRides: noteRides,
            tripTrains: comparison?.entries.map { $0.train } ?? metalTripTrains,
            comparingRoutes: comparison != nil,
            previewingRoutes: groupPreview != nil || journeyEditor != nil,
            tripsAreLoading: tripsAreLoading,
            workingSetTrainIDs: comparison == nil ? itineraries.trainIDs : nil,
            selectedTrainID: comparison == nil
                ? ((journeyEditor != nil ? controller.draftPreviewTrain?.id : nil) ?? mapSelectionID) : nil,
            selectedDate: comparison == nil && groupPreview == nil ? selectedDate : Dates.allDates,
            showsNetwork: controller.networkVisible(temporary: usesTemporaryNetworkSetting),
            controller: controller,
            onSelectRide: { selectFromMap($0) },
            onSelectStation: { card in
                guard comparison == nil else { return }
                if journeyEditor?.isNew == true {
                    if journeySaveAttemptID == nil, card.stationCode != nil { editorMapSelection = .station(card) }
                    return
                }
                guard mapTapAnswer(.station) == .proceed else { return }
                linePreview = nil
                sheet = .station(card)
            }
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(localization.text("ios.map", fallback: "Map")))
        .accessibilityIdentifier("railwayMap")
        #if os(iOS)
        .task(id: noteTrains) {
            let trains = noteTrains
            guard !trains.isEmpty else {
                if !noteRides.isEmpty { noteRides = [] }
                return
            }
            let prepared = await NoteRideGeometry.prepare(trains)
            guard !Task.isCancelled else { return }
            noteRides = prepared
        }
        #endif
        // A memory-warning trim protects what is on screen, not only the last
        // built rect.
        .onAppear { [weak controller] in
            store.visibleRectProvider = { [weak controller] in controller?.mapView?.visibleMapRect }
        }
        .accessibilityValue(Text(mapRouteLoadStatus))
        .ignoresSafeArea()
        // The trip cap, said once and quietly: tap to narrow the scope.
        .overlay(alignment: .top) { mapCapNotice }
        .overlay(alignment: .topTrailing) {
            ZStack(alignment: .topTrailing) {
                if let comparison {
                    EditorMapLegend(comparison: comparison, hits: comparisonHits, select: finishComparison)
                        .railLevel(.chrome)
                        .transition(RailMotion.anchoredTransition(reduceMotion: reduceMotion, anchor: .topTrailing))
                }
            }
            .railAnimation(RailMotion.card, value: comparison != nil, reduceMotion: reduceMotion)
        }
        // The one place the setting crosses from SwiftUI into the controller.
        //
        // `RailMapController` is not a `View`, so it cannot read
        // `@Environment` itself — its own note says the value is "pushed in
        // from the view", and until now nothing pushed it: the property held
        // its `false` default for the app's whole life, which made
        // `RailMotion.cameraAnimated(reduceMotion:)` a constant `true` at all
        // six camera call sites. Every zoom, every reset-north and every
        // "frame this" flew the camera with Reduce Motion on.
        //
        // Attached to `map` rather than to either layout, because both the
        // sheet layout and the docked-card layout mount it and the controller
        // must not depend on which one the window is in. `initial: true` is
        // what covers a reader who already had the setting on at launch.
        .onChange(of: reduceMotion, initial: true) { _, reduced in
            controller.reduceMotion = reduced
        }
        // Trip notes for the map: counts for every trip, the notes of the
        // selected one. `[Train]` compares by buffer first, so an unchanged
        // store costs nothing here.
        .onChange(of: itineraries.loaded?.trains, initial: true) { _, _ in
            publishTripNoteMap()
        }
        .onChange(of: groupPreview) { old, new in
            publishTripNoteMap()
            if old?.cardID != nil && new?.cardID == nil { controller.cancelAutoFocus() }
        }
        .onChange(of: itineraries.groupVisibility) { _, _ in
            #if DEBUG
            RailEvents.record(.group, "visibility changed")
            #endif
            publishTripNoteMap()
        }
        .onChange(of: itineraries.selectedTrainID) { _, _ in
            publishTripNoteMap()
        }
#if DEBUG
        .overlay(alignment: .topLeading) {
            if UITestLaunchConfiguration.current[.journeyInventory] == "1" {
                Text(debugJourneyInventory)
                    .font(.caption)
                    .foregroundStyle(.clear)
                    .frame(width: 1, height: 1)
                    .clipped()
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("journeyLoadInventory")
            }
        }
#endif
    }

    private var mapRouteLoadStatus: String {
        if riddenRoutes.isLoading {
            return localization.text("ios.map.routesLoading", fallback: "Loading routes")
        }
        if itineraries.loaded != nil {
            return localization.text("ios.map.routesLoaded", fallback: "Routes loaded")
        }
        return localization.text("ios.map.routesIdle", fallback: "Routes not loaded")
    }
#if DEBUG
    private var debugJourneyInventory: String {
        let phase = riddenRoutes.isLoading ? "loading" : (itineraries.loaded != nil ? "loaded" : "idle")
        let registered = itineraries.loaded?.trains.count ?? 0
        let drawable = metalTripTrains.count
        return "registered:\(registered);phase:\(phase);drawable:\(drawable)"
    }
#endif

    /// §4.4: a tap on empty map clears the journey selection, and nothing else.
    ///
    /// It used to be a two-rung ladder — the selection first, then the date
    /// filter — and that second rung was the other half of a coupling this
    /// workspace no longer has. Picking a ride does not move the date filter
    /// (see ``pick(_:)``), so a date on screen is one the reader chose from
    /// the filter menu, and a tap on the sea is not an answer to that
    /// question. It also cost the reader a state they never asked to be in:
    /// clearing the selection left the ladder standing on that ride's day, so
    /// choosing another journey meant tapping empty water first to get back
    /// out of a day nobody had picked. Two states, two controls — the map
    /// clears what the map selected.
    ///
    /// A tap that lands on SEVERAL rides asks instead of choosing. That is the
    /// web app's `handleDeckRouteChoices`, and its reason is the same: a
    /// finger has no hover stage, so picking the nearest line silently selects
    /// a journey the reader may not have been pointing at — and where two
    /// rides run the same corridor, "nearest" is decided by a fraction of a
    /// point.
    private func selectFromMap(_ ids: [String]) {
        if let comparison {
            let hits = Set(ids).intersection(comparison.entries.map(\.id))
            if hits.count == 1 { finishComparison(hits.first) }
            else { comparisonHits = hits }
            return
        }
        let trains = ids.compactMap { id in
            itineraries.loadedTrain(id: id)
        }
        // A tap that hit rides (the line preview is drawn as one) is never an
        // empty tap, even when none of them is a loaded journey.
        if trains.isEmpty, !ids.isEmpty { return }
        switch mapTapAnswer(trains.isEmpty ? .empty : .trips) {
        case .blocked:
            return
        case .clearSelection:
            itineraries.selectedTrainID = nil
        case .clearSelectionAndCloseCard:
            // In this order: the lease goes first so closing the card has
            // nothing to hand back, then the selection, preview and card.
            journeyMenuSelection = nil
            itineraries.selectedTrainID = nil
            linePreview = nil
            if let sheet { closeSurface(sheet) }
        case .proceed:
            if trains.count == 1 {
                pickMapTrip(trains[0])
            } else {
                // Several trips under the finger ask, with a trip card open or
                // not: a tap that hit something answers.
                linePreview = nil
                sheet = .chooseRide(trains)
            }
        }
    }

    /// The tap rules of ``WorkspaceSurfacePolicy/mapTapAnswer`` with this
    /// workspace's state.
    private func mapTapAnswer(_ tap: MapTapKind) -> MapTapCardAnswer {
        // Route comparison is handled before this gate. Ordinary trip taps
        // must not install a picker or card over an unfinished draft.
        if journeyEditor != nil { return .blocked }
        if case .detail = sheet { return .blocked }
        return WorkspaceSurfacePolicy.mapTapAnswer(
            tap, cardHost: sheet.map(surfaceHost(of:)), leaseHeld: journeyMenuOwnsSelection,
            linePreviewShown: linePreview != nil, editorOpen: journeyEditor != nil,
            nestedSurfaceUp: panelNestedSurface)
    }

    /// Preserve the origin across window-size changes. Compact layouts
    /// present the native sheet; wide layouts slide inside the existing dock.
    private func pickMapTrip(_ train: Train) {
        pick(train, fromMap: true)
    }

    private func prepareTripMotion(_ train: Train, from row: TripRowMeasurements?, fromMap: Bool) {
        row?.panel = tripPanelAnchor
        tappedTrip = row.map { TripCardMotion(id: train.id, row: $0) }
        // A new action-row measurement must not shrink the dock around
        // a flying card, moving both its source and the tab bar.
        keepsTripSourceHeight = stageSelection == .medium && !reduceMotion
            && (row != nil || (fromMap && renderedLayoutMode == .sideBySide))
    }

    private func pick(_ train: Train, from row: TripRowMeasurements? = nil, fromMap: Bool = false) {
        guard journeyEditor == nil else { return }
        // A second queued tap must not replace the active card's motion.
        if row != nil, case .detail(let current, _) = sheet, current == train.id { return }
        #if DEBUG
        RailEvents.record(.trip, "selected")
        #endif
        prepareTripMotion(train, from: row, fromMap: fromMap)
        linePreview = nil
        if RecentSearchRecordGate.recordsOnPick(recordGateState) { commitRecentJourneySearch() }
        let previous: String?
        if let lease = journeyMenuSelection, itineraries.selectionRevision == lease.revision {
            previous = lease.previous
        } else {
            previous = itineraries.selectedTrainID
        }
        pendingSearchFocus = nil
        itineraries.selectedTrainID = train.id
        journeyMenuSelection = JourneyCardLease(
            owner: train.id, previous: previous, revision: itineraries.selectionRevision)
        controller.requestAutoFocus(.journey(train.id), enabled: true)
        let destination = WorkspaceSheet.detail(train.id, fromMap: fromMap)
        if fromMap, surfaceHost(of: destination) == .panel {
            withAnimation(reduceMotion ? RailMotion.crossfade : RailMotion.cardReturn) {
                sheet = destination
            }
        } else {
            sheet = destination
        }
    }

    private func selectDate(_ date: String) {
        selectedDate = date
        controller.requestAutoFocus(
            .date(date), enabled: autoFocusZoom && date != Dates.allDates)
    }

    /// Every visible ride, INCLUDING the ones outside the selected date.
    ///
    /// This used to drop off-date rides. That is not what the web app does and
    /// it is not what `DisplaySettings.dimOpacity` is for: an off-date ride is
    /// drawn faint so the reader can see the day in the context of the trip,
    /// and removing it makes the slider a control over nothing. The renderer
    /// is handed `selectedDate` and decides.
    ///
    /// `map-date-filter` (`mapFollowsSelectedDate`) is the reader asking for
    /// the harder version — only this date on the map — so that one still
    /// filters here.
    ///
    /// ## What the destination narrows it to (§4.2)
    ///
    /// One basemap, three questions. The destination on top does not change
    /// how a ride is DRAWN — every switch under 已乘坐線路 in `MapLayers`
    /// still owns that, for what is ahead exactly as for what is behind, so
    /// there is no second set of switches for a second kind of line — it
    /// changes only WHICH rides are handed over:
    ///
    ///   - **Upcoming** — the journeys still ahead, and only those. The
    ///     destination's question is what is coming, and a map carrying the
    ///     whole log underneath that list answers a different one.
    ///   - **Passport** — the records the numbers counted, and only those
    ///     (§5.3.2). A map showing four networks under a Japanese percentage
    ///     invites the reader to read the percentage as covering all of them.
    ///   - **All journeys**, and Search — everything on record, which is what
    ///     those two destinations list.
    /// How many trips the scope would draw without the cap.
    private var mapTripTotal: Int { scopedMapTrains.count }

    @ViewBuilder
    private var mapCapNotice: some View {
        let total = mapTripTotal
        if total > MapTripCap.limit {
            Button {
                RailTrace.mark("Button")
                presentationHost.afterTeardown { sheet = .hideTrips }
            } label: {
                Label(localization.text(
                    "ios.hide.capNotice",
                    params: ["shown": .number(Double(MapTripCap.limit)), "total": .number(Double(total))],
                    fallback: "Showing \(MapTripCap.limit) of \(total) trips. Narrow by country or month."),
                      systemImage: "line.3.horizontal.decrease")
                    .font(.footnote.weight(.medium)) // ui-token-ok: floating notice capsule
                    .padding(.horizontal, RailSpacing.s12)
                    .padding(.vertical, RailSpacing.s8)
                    .railGlass(in: Capsule(), interactive: true)
            }
            .buttonStyle(RailPressStyle(dims: false))
            .railMinimumTouchTarget()
            .padding(.top, 54) // ui-token-ok: below status bar and map controls
            .padding(.horizontal, RailSpacing.screenInset)
            .accessibilityIdentifier("mapTripCapNotice")
        }
    }

    /// Scoped trains for Metal trip display: destination, trip-hide, region,
    /// and date scoping memoised in `WorkspaceDerived` so sheet drags keep
    /// identical array storage and hit `ArrayGeneration.same` O(1).
    private var scopedMapTrains: [Train] {
        if let groupPreview {
            // Use the live membership snapshot, without waiting for the
            // asynchronous date regroup or changing any saved map switches.
            return derived.previewTrains(itineraries.store?.trains ?? [], scope: groupPreview)
        }
        if selection == .search, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return journeySearch.days.flatMap(\.trains)
        }
        // A folder can span past and upcoming journeys across several regions.
        if showsGroups && selection.isJourneyList { return scopedTrains }
        switch selection {
        case .upcoming:
            return upcomingScope.trains
        case .stats:
            return statisticsScope.trains
        case .all, .search:
            break
        }
        let trains = scopedTrains
        var ids: Set<String>?
        if tripHide.isActive { ids = derived.ids(of: trains) }
        if selection == .all, let region = regionScope {
            let inRegion = derived.trainIDs(inRegion: region, in: trains)
            ids = ids.map { $0.intersection(inRegion) } ?? inRegion
        }
        if mapFollowsSelectedDate, selectedDate != Dates.allDates {
            let dated = derived.trainIDs(spanning: selectedDate, in: trains)
            ids = ids.map { $0.intersection(dated) } ?? dated
        }
        guard let ids else { return trains }
        return derived.trains(trains, scopedTo: ids)
    }

    /// What the Metal host compiles trips from: `scopedMapTrains` through
    /// the ride-side gates and the one trip cap, in the ride path's order
    /// — per-trip visibility (`visibleRides`), pending confirmation
    /// (`DrawnRide.packInput` was nil for those), the solver's
    /// enabled-scope gate (rides were only ever built for enabled scope
    /// homes), then `MapTripCap` exactly as `mapRides` applies it.
    /// Reuse the scoped array while the sheet moves.
    private var metalTripTrains: [Train] {
        let base = scopedMapTrains
        let visibility = itineraries.groupVisibility
        let activePreview = journeyEditor != nil ? controller.draftPreviewTrain : nil
        let selectedID = activePreview?.id ?? mapSelectionID
        let preview = groupPreview
        let capPriorityID = selectedID ?? (preview == nil ? nil : latestGroupAddition)
        if activePreview == nil, metalTripMemo.visibility == visibility,
           metalTripMemo.preview == preview, let source = metalTripMemo.source,
           ArrayGeneration.same(source, base) || source == base {
            if metalTripMemo.capPriorityID == capPriorityID, metalTripMemo.selectedID == selectedID {
                return metalTripMemo.value
            }
            // A selection outside the scope must still pass the ordinary
            // lookup below. Never cache that addition as part of the scope.
            if let ranking = metalTripMemo.ranking,
               selectedID.map(ranking.contains) ?? true {
                metalTripMemo.capPriorityID = capPriorityID
                metalTripMemo.selectedID = selectedID
                metalTripMemo.value = ranking.capped(selectedID: capPriorityID)
                return metalTripMemo.value
            }
        }
        var appendedSelection = false
        var eligible = base.filter {
            (preview != nil || visibility.includes($0)) && !$0.requiresRouteConfirmation
                && RouteScope($0).home.isEnabled
        }
        if let activePreview {
            if let editingID = journeyEditor?.train.id {
                eligible.removeAll { $0.id == editingID }
            }
            eligible.removeAll { $0.id == activePreview.id }
            eligible.append(activePreview)
        } else if preview == nil, let selectedID,
           !eligible.contains(where: { $0.id == selectedID }),
           let selectedTrain = itineraries.loadedTrain(id: selectedID),
           visibility.includes(selectedTrain), !selectedTrain.requiresRouteConfirmation,
           RouteScope(selectedTrain).home.isEnabled {
            eligible.append(selectedTrain)
            appendedSelection = true
        }
        let ranking = eligible.count > MapTripCap.limit
            ? MapTripCap.Ranking(eligible, id: \.id, dates: MapTripCap.dates(itineraries.loaded?.trains ?? []))
            : nil
        let value = ranking?.capped(selectedID: capPriorityID) ?? eligible
        if activePreview == nil {
            metalTripMemo.ranking = appendedSelection ? nil : ranking
            metalTripMemo.preview = preview
            metalTripMemo.capPriorityID = capPriorityID
            metalTripMemo.visibility = visibility
            metalTripMemo.source = base
            metalTripMemo.selectedID = selectedID
            metalTripMemo.value = value
        }
        return value
    }

    /// The train store's loading gate for Metal trip inputs: true only
    /// while itineraries are (re)loading, when `scopedMapTrains` is empty
    /// and the host must keep its held mesh instead of clearing it.
    private var tripsAreLoading: Bool {
        if case .loading = itineraries.state { return true }
        return false
    }
}

/// Which layout the scene's Toggle Panel command should resize, and with
/// which detent math. The phone sheet and the dock do not share a height.
private struct PanelCommandContext: Equatable {
    var metrics: BottomChromeMetrics
    var isDocked: Bool
}

private struct RailCommandRefreshKey: Equatable {
    var stage: SheetStage
    var language: Localization.Language
    var journeyEditorPresented: Bool
    var sheetID: String?
    var settingsEnabled: Bool
    var dialogPresented: Bool
    var selectedDate: String
    var loadedDates: [String]
    var manualDates: [String]
}

#Preview {
    @Previewable @State var selection = PrimaryTab.all
    @Previewable @State var region: Region? = .jp
    RailWorkspaceView(
        store: RailNetworkStore(),
        itineraries: ItineraryStore(),
        library: RideLibrary(),
        riddenRoutes: RiddenRouteStore(),
        controller: RailMapController(),
        statistics: MileageStatisticsStore(),
        regionScope: $region,
        statisticsArea: .constant(nil),
        selection: $selection,
        appearance: .constant("system")
    )
    .environment(AppLocalization())
    .environment(PresentationHost())
    .environment(DisplaySettings())
    .environment(TripHideFilter())
}

#if DEBUG
extension RailWorkspaceView {
    /// The workspace's own actions, for the test control channel. Each closure
    /// is the code path a tap takes; see `AppControlHost`.
    var appControlHandle: AppControlWorkspaceHandle {
        AppControlWorkspaceHandle(
            selectTrip: { pick($0) },
            focusTrip: { id in
                controller.requestAutoFocus(.journey(id), enabled: true)
            },
            presentEditor: { presentJourneyEditor($0) },
            newTripScaffold: { newJourneyScaffold(in: $0) },
            closeEditor: { closeJourneyEditor() },
            editorState: {
                AppControlWorkspaceHandle.EditorState(
                    open: journeyEditor != nil, isNew: journeyEditor?.isNew ?? false,
                    trainID: journeyEditor?.train.id, recordID: journeyEditorRecordID,
                    saving: journeySaveAttemptID != nil, saveFailure: journeySaveFailureDetail)
            },
            sheetID: { sheet?.id },
            sheetHost: {
                guard let presented = sheet else { return nil }
                return surfaceHost(of: presented) == .panel ? "panel" : "systemSheet"
            },
            drawableRideCount: { metalTripTrains.count },
            scopedRideCount: { scopedMapTrains.count },
            scopeReady: {
                guard selection == .stats else { return true }
                if case .loaded = statistics.state { return true }
                return false
            },
            stage: { "\(stageSelection)" },
            tab: { selection.rawValue })
    }
}
#endif

import Combine
import RailCore
import SwiftUI

/// What a share is about.
enum ShareScope: String, CaseIterable, Identifiable {
    /// One journey: the card's own.
    case journey
    /// The Journeys list exactly as its search and filter show it.
    case list
    /// The statistics composer's cards.
    case statistics

    var id: String { rawValue }
    var localizationKey: String { "ios.share.scope." + rawValue }
}

/// One request to open the composer: where it was opened from decides the
/// scope it starts on; the reader can change it inside.
struct ShareRequest: Identifiable {
    let id = UUID()
    var scope: ShareScope
    /// The journey in context, when the composer was opened from one.
    var journey: Train?
    /// Keep the same explicit selection for the card, map and exported text.
    var list: (trains: [Train], title: String)?
}

/// Builds the one share composer. The workspace supplies it, so a journey
/// card anywhere in the hierarchy (resident panel, detail sheet, Duo)
/// presents the same composer over itself — and the card, with its
/// selection, is still there when the composer closes.
struct OpenShareAction {
    let composer: (ShareRequest) -> AnyView
}

extension EnvironmentValues {
    @Entry var openShare: OpenShareAction?
}

/// One preview and export path for journey timelines, route posters and statistics.
/// The poster uses a single full-resolution Apple snapshot for preview and export.
struct ShareComposer: View {
    let request: ShareRequest
    @Bindable var itineraries: ItineraryStore
    @Bindable var riddenRoutes: RiddenRouteStore
    let statistics: MileageStatisticsStore
    /// The statistics scope in words (region · period), the card's title.
    let statisticsTitle: String
    let colorScheme: ColorScheme
    /// The Journeys list as currently filtered, and the words for that filter.
    let sourceList: [Train]
    let sourceStatistics: [Train]
    @State private var independentListRegion: ShareRegion = .all
    private var listRegion: ShareRegion {
        request.scope == .statistics ? statsRegion : independentListRegion
    }
    @State private var stationTicket = false
    @State private var stationNames: ShareStationNames = .translated
    @State private var ticketTitle = ""
    @State private var ticketNote = ""
    @State private var statsRegion: ShareRegion = .all
    @State private var listIndex: JapanAreaIndex?
    @State private var statsIndex: JapanAreaIndex?
    @State private var filteredStats: MileageStatisticsStore?

    private var source: [Train] { scope == .statistics ? sourceStatistics : sourceList }
    private var regions: [Region] {
        let available = Set(source.map { Region.resolved($0) })
        return Region.enabledOrdered.filter { available.contains($0) }
    }
    private var listTrains: [Train] { listRegion.filter(sourceList, index: listIndex) }
    private var activeStatistics: MileageStatisticsStore? {
        if scope != .statistics || statsRegion == .all { return statistics }
        return preparedKey == routeKey ? filteredStats : nil
    }
    let listTitle: String

    let localization: AppLocalization
    @Environment(\.dismiss) private var dismiss
    @Namespace private var previewSpace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scope: ShareScope
    @AppStorage("journeyShare.aspect") private var aspect: ShareCardAspect = .story
    @State private var look: ColorScheme
    @State private var stopsMode: ShareStopsMode = .key
    let network: RailNetworkStore
    @State private var showNetwork = false
    @State private var showLineNames = true
    @State private var timeline: ShareTimeline?
    @State private var journeyContent: ShareCardContent?

    private struct TimelineKey: Equatable {
        let routes: RouteKey
        let badges: RouteBadgeIndex?
        let look: ColorScheme
        let language: Localization.Language
    }

    private func updateJourney() {
        guard scope == .journey, let train = request.journey, let timeline else { return }
        journeyContent = builder.journey(train, stops: stopsMode, timeline: timeline, showLineNames: showLineNames)
    }
    /// One export-scale snapshot for the thumbnail, live zoom and PNG.
    @State private var mapImage: UIImage?
    @State private var pendingMap: (key: PreviewKey, task: Task<UIImage?, Never>)?
    @State private var geometry = StatisticsMapSnapshot.Geometry()
    @State private var preparedKey: RouteKey?

    private struct RouteKey: Equatable {
        let scope: ShareScope
        let trains: [Train]
        let revision: Int
        let region: ShareRegion
    }

    private var routeKey: RouteKey {
        let trains: [Train] = switch scope {
        case .journey: request.journey.map { [$0] } ?? []
        case .list: listTrains
        case .statistics: statsRegion.filter(sourceStatistics, index: statsIndex)
        }
        return RouteKey(scope: scope, trains: trains, revision: riddenRoutes.reloadsFinished,
                        region: scope == .statistics ? statsRegion : listRegion)
    }
    @State private var exporting = false
    @State private var exportFailed = false
    @State private var sharedFile: SharedFile?
    // One composer-local bitmap. The route snapshot key alone cannot
    // distinguish ticket edits, timeline details or changing statistics.
    private struct BitmapKey: Equatable {
        let card: ShareCardContent
        let layout: PreviewKey
        let map: ObjectIdentifier?
        let footer: String
        let ticketTitle: String
        let ticketNote: String
        let stationTicket: Bool
        let language: Localization.Language
    }

    @State private var preparedZoom: (key: BitmapKey, image: UIImage)?

    private func bitmapKey(_ card: ShareCardContent) -> BitmapKey {
        BitmapKey(card: card, layout: previewKey, map: mapImage.map(ObjectIdentifier.init),
                  footer: card.isJourney ? "" : footer, ticketTitle: ticketTitle,
                  ticketNote: ticketNote, stationTicket: stationTicket, language: localization.language)
    }

    /// Keep the presentation identity stable as route geometry and the
    /// map image arrive. Only a matching bitmap can replace the live card.
    @MainActor @Observable fileprivate final class ZoomSession<Key>: Identifiable {
        var bitmap: (key: Key, image: UIImage)?
        init(_ bitmap: (key: Key, image: UIImage)?) { self.bitmap = bitmap }
    }
    @State private var zoomSession: ZoomSession<BitmapKey>?

    struct SharedFile: Identifiable {
        let url: URL
        let text: String
        var id: URL { url }
    }

    init(
        request: ShareRequest, localization: AppLocalization, network: RailNetworkStore,
        itineraries: ItineraryStore, riddenRoutes: RiddenRouteStore,
        statistics: MileageStatisticsStore, statisticsTitle: String, colorScheme: ColorScheme,
        listTrains: [Train], listTitle: String, statisticsTrains: [Train] = []
    ) {
        self.request = request
        self.localization = localization
        self.network = network
        self.itineraries = itineraries
        self.riddenRoutes = riddenRoutes
        self.statistics = statistics
        self.statisticsTitle = statisticsTitle
        self.colorScheme = colorScheme
        // From Stats both previews describe the same dated or grouped rides.
        // The previously active journey tab may even be Upcoming.
        self.sourceList = request.scope == .statistics ? statisticsTrains : listTrains
        self.sourceStatistics = statisticsTrains
        self.listTitle = request.scope == .statistics ? statisticsTitle : listTitle
        _scope = State(initialValue: request.scope)
        let savedLook = UserDefaults.standard.string(forKey: "journeyShare.look")
        _look = State(initialValue: savedLook == "dark" ? .dark : savedLook == "light" ? .light : colorScheme)
    }

    /// The scopes this opening can offer: the journey only when there is one.
    private var scopes: [ShareScope] {
        if request.list != nil { return [.list] }
        return ShareScope.allCases.filter { $0 != .journey || request.journey != nil }
    }

    private var builder: ShareCardBuilder {
        ShareCardBuilder(
            localization: localization,
            passport: activeStatistics?.passport.flatMap { $0.isEmpty ? nil : $0 },
            drawnKm: geometry.distances, stationNames: stationNames)
    }

    private var content: ShareCardContent? {
        switch scope {
        case .journey: journeyContent
        case .list: listTrains.isEmpty ? nil : builder.list(listTrains, title: listRegion == .all ? listTitle : listRegion.title(localization))
        case .statistics:
            activeStatistics.flatMap {
                builder.statistics(store: $0, scopeTitle: statsRegion == .all ? statisticsTitle : statsRegion.title(localization))
            }
        }
    }

    private var showsMap: Bool { scope == .list || (scope == .journey && !geometry.routes.isEmpty) }

    private var journeyMetrics: [Double?] {
        guard scope == .journey, let id = request.journey?.id else { return [] }
        return [statistics.passport?.journeyKm[id], statistics.passport?.journeyMinutes[id]]
    }

    private var footer: String {
        StatisticsFormat.ticketIssued(
            region: scope == .journey ? request.journey.map(Region.resolved) : nil,
            localization: localization)
    }

    var body: some View {
        NavigationStack {
            imageComposer
                .background {
                    ZStack {
                        if let mapImage {
                            Image(uiImage: mapImage).resizable().scaledToFill()
                                .containerRelativeFrame([.horizontal, .vertical])
                                .clipped()
                        }
                        Rectangle().fill(.regularMaterial)
                    }
                    .railPassThrough()
                    .ignoresSafeArea()
                }
            .navigationTitle(localization.text("ios.share.title", fallback: "Share"))
            .railInlineNavigation()
            .toolbar {
                RailEditingToolbar(
                    cancelTitle: Text(localization.text("ios.cancel", fallback: "Cancel")),
                    cancelID: "shareCloseButton",
                    onCancel: { dismiss() })
            }
        }
        .tint(RailPalette.accent)
        .disabled(exporting)
        .railMenuPresentationBackground()
        .accessibilityIdentifier("shareComposerRoot")
        .onChange(of: look) { _, value in
            UserDefaults.standard.set(value == .dark ? "dark" : "light", forKey: "journeyShare.look")
        }
        #if DEBUG
        .onChange(of: scope, initial: true) { _, value in RailTrace.record("share.scope", value.rawValue) }
        .onChange(of: aspect) { _, value in RailTrace.record("share.aspect", value.rawValue) }
        .onChange(of: stopsMode) { _, value in RailTrace.record("share.stops", value.rawValue) }
        #endif
        .task(id: scope) {
            guard scope != .journey, regions.contains(.jp) else { return }
            let isStats = scope == .statistics
            if (isStats ? statsIndex : listIndex) != nil { return }
            let index = try? await JapanAreaIndex.build(trains: source)
            guard !Task.isCancelled else { return }
            if isStats { statsIndex = index } else { listIndex = index }
        }
        .task(id: routeKey) {
            let key = routeKey
            preparedKey = nil
            mapImage = nil
            geometry = StatisticsMapSnapshot.Geometry()
            if key.scope == .statistics {
                guard key.region != .all else { return }
                let result = MileageStatisticsStore()
                result.selectYear(statistics.selectedYear)
                await result.load(region: key.region.country, area: nil, trains: key.trains, reload: key.revision)
                guard !Task.isCancelled else { result.cancelAll(); return }
                filteredStats = result
                preparedKey = key
                return
            }
            let result = await StatisticsMapSnapshot.geometry(for: key.trains, poster: key.scope == .list)
            guard !Task.isCancelled else { return }
            geometry = result
            preparedKey = key
            updateJourney()
        }
        .task(id: TimelineKey(routes: routeKey, badges: network.badges, look: look, language: localization.language)) {
            timeline = nil
            journeyContent = nil
            guard scope == .journey, let train = request.journey else { return }
            let result = await ShareTimeline.prepare(train, badges: network.badges, dark: look == .dark)
            guard !Task.isCancelled else { return }
            timeline = result
            updateJourney()
        }
        .onChange(of: journeyMetrics) { updateJourney() }
        .onChange(of: stopsMode) { updateJourney() }
        .onChange(of: stationNames) { updateJourney() }
        .onChange(of: localization.stationNamingGeneration) { updateJourney() }
        .onChange(of: showLineNames) { updateJourney() }
        .task(id: previewKey) {
            let key = previewKey
            // Keep a compatible route visible during an aspect change. The
            // previous key remains distinct so export waits for the new crop.
            if !key.canReuseMap(from: displayedKey) {
                displayedKey = nil
                mapImage = nil
            }
            guard showsMap, preparedKey == routeKey else { return }
            if key.routes?.scope == .journey, let recent = Self.recentJourneyMap,
               recent.owner === riddenRoutes, key.canReuseMap(from: recent.key) {
                mapImage = recent.image
                displayedKey = recent.key
                if key == recent.key { return }
            }
            let layout = scope == .list ? JourneyPoster(
                geometry: geometry, badges: network.badges, dark: look == .dark,
                localization: localization, stationNames: stationNames) : nil
            let snapshot = Task { await renderMap(scale: ShareCardAspect.exportScale, poster: layout) }
            pendingMap = (key, snapshot)
            let image = await withTaskCancellationHandler {
                await snapshot.value
            } onCancel: {
                snapshot.cancel()
            }
            guard !Task.isCancelled else { return }
            pendingMap = nil
            renderedPoster = layout
            mapImage = image
            displayedKey = key
            if key.routes?.scope == .journey, let image {
                Self.recentJourneyMap = RecentMap(owner: riddenRoutes, key: key, image: image)
            }
        }
        #if !targetEnvironment(macCatalyst)
        .sheet(item: $sharedFile) { file in
            ActivitySheet(items: [file.url, file.text])
        }
        #endif
        .fullScreenCover(item: $zoomSession) { session in
            #if os(iOS) && !targetEnvironment(macCatalyst)
            if #available(iOS 18, *), !reduceMotion {
                zoomCover(session).navigationTransition(.zoom(sourceID: "sharePreview", in: previewSpace))
            } else {
                zoomCover(session)
            }
            #else
            zoomCover(session)
            #endif
        }
    }

    private func openZoom() {
        guard let content, zoomSession == nil else { return }
        let initial = preparedZoom?.key == bitmapKey(content) ? preparedZoom : nil
        var transaction = Transaction()
        transaction.disablesAnimations = reduceMotion
        withTransaction(transaction) { zoomSession = ZoomSession(initial) }
    }

    /// A cold tap can still arrive before the map or bitmap is ready.
    private func zoomCover(_ session: ZoomSession<BitmapKey>) -> some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let content {
                let image = session.bitmap?.key == bitmapKey(content) ? session.bitmap?.image : nil
                SharePreviewZoom(image: image, canvas: poster?.size ?? content.canvas(aspect, showsMap: showsMap),
                                 card: card(content, map: mapImage),
                                 accessibilityLabel: localization.text("ios.journeyShare.preview"),
                                 accessibilityValue: spokenPreview(content))
                    .ignoresSafeArea()
            } else {
                ContentUnavailableView(localization.text("ios.journeyShare.failed"), systemImage: "photo")
            }
        }
        .overlay(alignment: .topTrailing) {
            SheetCloseButton(accessibilityLabel: Text(localization.text("ios.close", fallback: "Close"))) {
                var transaction = Transaction()
                transaction.disablesAnimations = reduceMotion
                withTransaction(transaction) { zoomSession = nil }
            }
            .accessibilityIdentifier("sharePreviewCloseButton")
            .padding(RailSpacing.s16)
        }
        // A second pinch below the minimum belongs to UIScrollView's
        // rubber band, not the system zoom presentation's dismiss gesture.
        .interactiveDismissDisabled()
        .environment(\.colorScheme, .dark)
        .task(id: content.map(bitmapKey)) {
            guard let content, scope != .journey || preparedKey == routeKey else { return }
            let key = bitmapKey(content)
            if session.bitmap?.key == key, !showsMap || mapImage != nil { return }
            // Let the native presentation finish before rasterizing. The
            // live card is already visible and accepts pinch and pan.
            if !reduceMotion { try? await Task.sleep(for: .milliseconds(450)) }
            guard !Task.isCancelled, let image = await shareImage(content),
                  !Task.isCancelled, zoomSession === session, self.content.map(bitmapKey) == key else { return }
            session.bitmap = (key, image)
        }
    }

    private func spokenPreview(_ content: ShareCardContent) -> String {
        ([content.spokenText] + (poster.map { card in
            geometry.terminals.names.map { card.label(for: $0) }
        } ?? [])).joined(separator: "\n")
    }

    private struct PreviewKey: Equatable {
        let routes: RouteKey?
        let aspect: ShareCardAspect
        let look: ColorScheme
        let network: Bool
        let naming: StationNamingGeneration
        let stationNames: ShareStationNames
        let badges: RouteBadgeIndex?

        func canReuseMap(from other: Self?) -> Bool {
            guard let other, routes?.scope == .journey else { return false }
            return routes == other.routes && network == other.network && look == other.look
                && naming == other.naming && stationNames == other.stationNames
        }
    }

    // Bound reuse to a single journey snapshot. No multi-journey reports.
    private struct RecentMap {
        weak var owner: RiddenRouteStore?
        let key: PreviewKey
        let image: UIImage
    }
    @MainActor private static var recentJourneyMap: RecentMap?
    @State private var displayedKey: PreviewKey?
    private var previewKey: PreviewKey {
        PreviewKey(routes: preparedKey, aspect: aspect, look: look,
                   network: showNetwork && scope == .journey, naming: localization.stationNamingGeneration,
                   stationNames: scope == .list ? stationNames : .original,
                   badges: scope == .list ? network.badges : nil)
    }

    // Keep the label layout with its matching snapshot while editing the ticket.
    @State private var renderedPoster: JourneyPoster?
    private var poster: JourneyPoster? { scope == .list ? renderedPoster : nil }

    // MARK: image

    private var imageComposer: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 760
            let regionHeight: CGFloat = scope == .journey || regions.isEmpty ? 0 : 58
            let scopeHeight: CGFloat = scopes.count > 1 ? 56 : 0
            let ticketHeight: CGFloat = scope == .list ? 172 : 0
            let stageHeight = max(250, proxy.size.height - (wide ? 48 : 270 + regionHeight + scopeHeight + ticketHeight))
            let canvas = scope == .list ? JourneyPoster.canvas : aspect.size
            let ideal = scope == .journey ? 450 : stageHeight * canvas.width / canvas.height
            let stageWidth = wide ? min(620, max(390, ideal), proxy.size.width - ShareTheme.rail - 92)
                                  : proxy.size.width - 32
            if wide {
                HStack(spacing: 36) {
                    ScrollView {
                        stage(width: stageWidth, height: stageHeight)
                            .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                    }
                    .frame(width: stageWidth)
                    VStack(spacing: ShareTheme.padding) {
                        ViewThatFits(in: .vertical) {
                            settings(wide: true).fixedSize(horizontal: false, vertical: true)
                            ScrollView { settings(wide: true) }
                        }
                        shareAction
                    }
                    .frame(width: ShareTheme.rail, alignment: .leading)
                    .padding(.vertical, 24)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    if scopes.count > 1 { pickers.padding(.bottom, 12) }
                    ScrollView {
                        VStack(spacing: scope == .list ? 10 : 18) {
                            if scope == .journey { settings(wide: false) }
                            stage(width: stageWidth, height: stageHeight)
                            if scope != .journey { settings(wide: false) }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                    }
                    shareAction.padding(.horizontal, 16).padding(.vertical, 10)
                }
            }
        }
    }

    @ViewBuilder private func stage(width: CGFloat, height: CGFloat) -> some View {
        if (scope == .list && listTrains.isEmpty) || (scope == .statistics && statsRegion != .all && routeKey.trains.isEmpty) {
            ContentUnavailableView(localization.text("ios.journey.emptyTitle"), systemImage: "tram")
        } else if scope == .statistics, let failure = activeStatistics?.failureMessage, content == nil {
            ContentUnavailableView(failure, systemImage: "chart.bar")
        } else if scope == .list && displayedKey == previewKey && mapImage == nil {
            ContentUnavailableView(localization.text("ios.journeyShare.failed"), systemImage: "map")
        } else if let content, scope != .list || (preparedKey == routeKey && displayedKey == previewKey) {
            let size = poster?.size ?? content.canvas(aspect, showsMap: showsMap)
            let fit = min(width, height * size.width / size.height)
            let target = content.isJourney ? min(width, 450) : fit
            preview(content, size: size, width: max(1, target))
        } else {
            ProgressView(localization.text("ios.stats.calculating"))
                .tint(ShareTheme.action)
                .frame(width: max(1, width), height: height)
        }
    }

    private func settings(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: wide ? ShareTheme.gap : 10) {
            if wide, scopes.count > 1 { pickers }
            if let content {
                VStack(alignment: .leading, spacing: 5) {
                    if wide {
                        if let subtitle = content.subtitle {
                            Text(subtitle).font(.subheadline).foregroundStyle(ShareTheme.muted)
                        }
                        Text(content.title).font(.largeTitle.bold()).fixedSize(horizontal: false, vertical: true)
                    }
                    let canvas = scope == .list ? JourneyPoster.canvas : content.canvas(aspect, showsMap: showsMap)
                    let scale = scope == .list ? JourneyPoster.scale : ShareCardAspect.exportScale
                    let factor = content.isJourney ? min(scale, 15_360 / canvas.height) : scale
                    ShareResolution(size: CGSize(width: ceil(canvas.width * factor), height: ceil(canvas.height * factor)))
                        .padding(.top, wide ? 12 : 0)
                }
            }
            options(compact: !wide || scope == .list)
                .padding(.horizontal, ShareTheme.padding)
                .padding(.vertical, wide ? ShareTheme.padding : 9)
                .railGlass(in: RoundedRectangle(cornerRadius: ShareTheme.radius))
        }
        .frame(maxWidth: 480, alignment: .leading)
    }

    private var shareAction: some View {
        VStack(spacing: 8) {
            if exportFailed {
                Text(localization.text("ios.journeyShare.failed")).railText(.secondary)
            }
            Button {
                RailTrace.mark("Button")
                Task { await export() }
            } label: {
                if exporting {
                    ProgressView()
                } else {
                    Label(localization.text("ios.share.shareImage", fallback: "Share image"),
                          systemImage: "square.and.arrow.up")
                }
            }
            .buttonStyle(ShareActionStyle())
            .disabled(content == nil || exporting || (scope != .statistics && preparedKey != routeKey)
                      || (scope == .list && (displayedKey != previewKey || mapImage == nil)))
            .accessibilityIdentifier("shareImageButton")
            #if targetEnvironment(macCatalyst)
            .popover(item: $sharedFile, attachmentAnchor: .rect(.bounds)) { file in
                ActivitySheet(items: [file.url, file.text])
            }
            #endif
        }
        .frame(maxWidth: 480)
    }

    /// Scale the export view without reflowing the ticket or the map labels.
    @ViewBuilder private func preview(_ content: ShareCardContent, size: CGSize, width: CGFloat) -> some View {
        let button = Button(action: { [perform = openZoom] in RailTrace.mark("Button"); perform() }) {
            card(content, map: mapImage)
                .scaleEffect(width / size.width, anchor: .topLeading)
                .frame(width: width, height: width * size.height / size.width, alignment: .topLeading)
                .clipped()
                .overlay(alignment: .topTrailing) {
                    if scope != .list { Rectangle().strokeBorder(ShareTheme.rule) }
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(.black.opacity(0.6), in: Circle())
                        .padding(8)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .railAnimation(RailMotion.card, value: aspect, reduceMotion: reduceMotion)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(localization.text("ios.journeyShare.preview"))
        .accessibilityValue(spokenPreview(content))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("sharePreview")
        .task(id: bitmapKey(content)) {
            let key = bitmapKey(content)
            guard preparedZoom?.key != key else { return }
            preparedZoom = nil
            // Never start a second map request, retain a very tall timeline
            // or render on every keystroke while editing a poster ticket.
            guard !showsMap || displayedKey == key.layout || (scope == .journey && mapImage == nil),
                  scope != .journey || preparedKey == routeKey else { return }
            let scale = scope == .list ? JourneyPoster.scale : ShareCardAspect.exportScale
            guard size.width * size.height * scale * scale <= 10_000_000 else { return }
            try? await Task.sleep(for: .milliseconds(scope == .list ? 220 : 80))
            guard !Task.isCancelled, zoomSession == nil, !exporting,
                  key == bitmapKey(content),
                  let image = rasterize(content, map: mapImage) else { return }
            // ImageRenderer and UIGraphicsImageRenderer produce bitmap-backed
            // images. Keep that raster directly, without PNG encode/decode.
            preparedZoom = (key, image)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            preparedZoom = nil
        }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        if #available(iOS 18, *), !reduceMotion {
            button.matchedTransitionSource(id: "sharePreview", in: previewSpace)
        } else {
            button
        }
        #else
        button
        #endif
    }

    @ViewBuilder private func card(_ content: ShareCardContent, map: UIImage?) -> some View {
        if let poster {
            JourneyPosterView(poster: poster, ticket: builder.listTicket(
                listTrains, region: listRegion, terminals: stationTicket ? geometry.terminals : nil,
                customTitle: ticketTitle, customScope: ticketNote), image: map)
                .environment(\.colorScheme, look)
        } else {
            ShareCardView(content: content, aspect: aspect, mapImage: map,
                      footer: content.isJourney ? "" : footer, showsMap: showsMap)
                .environment(\.colorScheme, look)
        }
    }

    private func options(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 5 : RailSpacing.s16) {
            if scope != .journey, !regions.isEmpty {
                ShareRegionPicker(localization: localization, regions: regions,
                                  index: scope == .statistics ? statsIndex : listIndex,
                                  selection: (scope == .statistics || request.scope == .statistics) ? $statsRegion : $independentListRegion)
                ShareTheme.rule.frame(height: 1)
            }
            if scope != .list {
                optionRow(compact: compact, localization.text("ios.share.shape", fallback: "Shape")) {
                    JTMSegments(localization.text("ios.share.shape", fallback: "Shape"), selection: ($aspect).railTraced("JTMSegments"), choices: ShareCardAspect.allCases) { aspect in
                        localization.text(aspect.localizationKey)
                    }
                    .accessibilityIdentifier("shareAspectPicker")
                }
                ShareTheme.rule.frame(height: 1)
            }
            optionRow(compact: compact, localization.text("ios.share.look", fallback: "Look")) {
                JTMSegments(localization.text("ios.share.look", fallback: "Look"), selection: ($look).railTraced("JTMSegments"), choices: [ColorScheme.light, ColorScheme.dark]) { choice in
                    choice == ColorScheme.light ? localization.text("ios.share.look.light", fallback: "Light") : localization.text("ios.share.look.dark", fallback: "Dark")
                }
                .accessibilityIdentifier("shareLookPicker")
            }
            if scope != .statistics {
                ShareTheme.rule.frame(height: 1)
                optionRow(compact: compact, localization.text("ios.journeyShare.names")) {
                    JTMSegments(localization.text("ios.journeyShare.names"), selection: ($stationNames).railTraced("JTMSegments"), choices: [ShareStationNames.translated, ShareStationNames.original]) { choice in
                        choice == ShareStationNames.translated ? localization.text("ios.journeyShare.translated") : localization.text("ios.journeyShare.original")
                    }
                    .accessibilityIdentifier("shareStationNamePicker")
                }
            }
            if scope == .list {
                ShareTheme.rule.frame(height: 1)
                optionRow(compact: compact, localization.text("ios.journeyShare.ticket")) {
                    JTMSegments(localization.text("ios.journeyShare.ticket"), selection: ($stationTicket).railTraced("JTMSegments"), choices: [false, true]) { choice in
                        choice == false ? localization.text("ios.journeyShare.totals") : localization.text("ios.journeyShare.stations")
                    }
                    .accessibilityIdentifier("shareTicketPicker")
                }
                VStack(spacing: 10) {
                    ticketField("ios.journeyShare.titleField", text: $ticketTitle)
                        .accessibilityIdentifier("shareTicketTitle")
                    ticketField("ios.journeyShare.noteField", text: $ticketNote)
                        .accessibilityIdentifier("shareTicketNote")
                }
            }
            if scope == .journey {
                optionRow(compact: compact, localization.text("ios.share.stops", fallback: "Stops")) {
                    JTMSegments(localization.text("ios.share.stops", fallback: "Stops"), selection: ($stopsMode).railTraced("JTMSegments"), choices: ShareStopsMode.allCases) { mode in
                        localization.text(mode.localizationKey)
                    }
                    .accessibilityIdentifier("shareStopsPicker")
                }
                Toggle(localization.text("ios.share.lineNames"), isOn: ($showLineNames).railTraced("Toggle"))
                    .accessibilityIdentifier("shareLineNamesToggle")
                if showsMap {
                    Toggle(localization.text("ios.share.network"), isOn: ($showNetwork).railTraced("Toggle"))
                        .accessibilityIdentifier("shareNetworkToggle")
                }
            }
        }
        .frame(maxWidth: 400)
    }

    private func ticketField(_ key: String, text: Binding<String>) -> some View {
        TextField(localization.text(key), text: (text).railTraced("TextField"))
            .textFieldStyle(.plain)
            .font(.body)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(.background, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
    }

    private func optionRow<Control: View>(compact: Bool, _ title: String,
                                         @ViewBuilder control: () -> Control) -> some View {
        let label = Text(title).font(.caption.weight(.semibold)).foregroundStyle(ShareTheme.muted)
        return ViewThatFits(in: .horizontal) {
            if compact {
                HStack(spacing: 8) {
                    label.fixedSize().frame(minWidth: 48, alignment: .leading)
                    control().frame(minWidth: 220, minHeight: 44)
                }
            }
            VStack(alignment: .leading, spacing: RailSpacing.s4) {
                label
                control().frame(minHeight: 44)
            }
        }
    }

    // MARK: export

    private func renderMap(scale: CGFloat, poster: JourneyPoster? = nil) async -> UIImage? {
        guard !geometry.routes.isEmpty else { return nil }
        if let poster {
            let size = CGSize(width: poster.mapSize.width * JourneyPoster.scale,
                              height: poster.mapSize.height * JourneyPoster.scale)
            return await StatisticsMapSnapshot.render(geometry: geometry, fallback: nil,
                colorScheme: look, size: size, minimumSpan: 30_000, poster: poster)
        }
        let width = aspect.size.width - 44
        return await StatisticsMapSnapshot.render(
            geometry: geometry, fallback: nil, colorScheme: look,
            size: CGSize(width: width * scale, height: aspect.mapHeight * scale),
            minimumSpan: 30_000, routeScale: scale,
            railRegion: scope == .journey && showNetwork ? request.journey.map { RouteScope($0).code } : nil)
    }

    /// The one bitmap the export writes, also shown in the full-screen preview.
    private func shareImage(_ content: ShareCardContent) async -> UIImage? {
        if let preparedZoom, preparedZoom.key == bitmapKey(content),
           !showsMap || (mapImage != nil && displayedKey == previewKey) {
            return preparedZoom.image
        }
        var map = mapImage
        if showsMap, scope != .list, map == nil || displayedKey != previewKey {
            map = nil
            if let pendingMap, pendingMap.key == previewKey, !pendingMap.task.isCancelled {
                map = await pendingMap.task.value
            }
            if map == nil, !Task.isCancelled {
                map = await renderMap(scale: ShareCardAspect.exportScale)
            }
        }
        guard !Task.isCancelled else { return nil }
        return rasterize(content, map: map)
    }

    private func rasterize(_ content: ShareCardContent, map: UIImage?) -> UIImage? {
        let renderer = ImageRenderer(content: card(content, map: map))
        let canvas = poster?.size ?? content.canvas(aspect, showsMap: showsMap)
        let image: UIImage?
        if content.isJourney {
            image = Self.journeyImage(renderer, canvas: canvas)
        } else {
            renderer.scale = scope == .list ? JourneyPoster.scale : ShareCardAspect.exportScale
            renderer.isOpaque = true
            image = renderer.uiImage
        }
        return image
    }

    /// Reuse the exact labelled map displayed in the poster preview.
    private func export() async {
        guard let content, !exporting else { return }
        exporting = true
        exportFailed = false
        #if DEBUG
        let start = ContinuousClock.now
        defer {
            RailTrace.record("share.png", "failed=\(exportFailed) duration=\(start.duration(to: .now))")
        }
        #endif
        defer { exporting = false }
        guard let image = await shareImage(content),
              let url = await ShareArtifactWriter.writePNG(image, kind: scope == .statistics ? .statistics : .journey)
        else {
            exportFailed = true
            return
        }
        sharedFile = SharedFile(url: url, text: content.spokenText)
    }

    /// A single bitmap for the whole timeline. Drawing into a Core Graphics
    /// context avoids ImageRenderer.uiImage's texture limit on tall trips.
    static func journeyImage<Content: View>(_ renderer: ImageRenderer<Content>, canvas: CGSize) -> UIImage? {
        let scale = min(ShareCardAspect.exportScale, 15_360 / canvas.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        format.preferredRange = .standard
        renderer.proposedSize = ProposedViewSize(canvas)
        var result: UIImage?
        renderer.render(rasterizationScale: scale) { size, draw in
            result = UIGraphicsImageRenderer(size: size, format: format).image { context in
                let cg = context.cgContext
                cg.translateBy(x: 0, y: size.height)
                cg.scaleBy(x: 1, y: -1)
                draw(cg)
            }
        }
        return result
    }

    private var pickers: some View {
        VStack(spacing: RailSpacing.s8) {
            if scopes.count > 1 {
                JTMSegments(localization.text("ios.share.scope"), selection: ($scope).railTraced("JTMSegments"), choices: scopes) { scope in
                    localization.text(scope.localizationKey)
                }
                .accessibilityIdentifier("shareScopePicker")
            }
        }
        .padding(.horizontal, RailSpacing.s16)
        .frame(minHeight: 44)
    }
}

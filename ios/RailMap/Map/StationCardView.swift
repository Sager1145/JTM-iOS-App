import MapKit
import RailCore
import RailPresentation
import SwiftUI
import UIKit

/// One station, as the sheet presents it.
///
/// The map used to answer a tap on a station bead with an `MKAnnotationView`
/// callout: a bubble anchored to the bead, carrying the readings and every
/// railway through the complex. It had to stay small enough not to cover the
/// map it pointed at, which put as many as a dozen badge rows into a fixed
/// 280-point box that could neither scroll nor grow with the reader's type
/// size — and the bubble's tail moved the map under it every time one opened
/// near an edge.
///
/// The sheet adds the complete names and station metadata to the railways
/// supplied by `StationDisplay.buildPopupModel`.
///
/// What the card carries is the ANSWER rather than the network row it usually
/// comes out of. The dots a recorded ride puts on its own stops open this same
/// card, and a ride's stop is resolved back to a network platform by code and
/// then by name (`Coordinator.rideStationCard`) — a resolution that can fail,
/// on a store written by hand or against a package that has no such station.
/// Holding a `DrawnStation` would make that failure unpresentable, and a
/// station the reader can see on the map but cannot tap is the fault this card
/// exists to fix.
struct StationCard: Identifiable {
    /// What the sheet is keyed on: the network platform's own id where the tap
    /// resolved to one, and the place itself where it did not.
    var id: String
    /// The station's own surveyed position — where the pin goes when this card
    /// is shared or opened in Maps.
    var coordinate: Coordinate
    /// The header, in the reader's language — see `StationAnnotation`.
    var displayName: String
    /// The package's own spelling, whatever the reader has the app set to.
    ///
    /// It is the name the local map service holds the station under, so it is
    /// the one `StationPlaceStore` searches with — a card opened by a reader
    /// using the app in English must still ask Apple Maps for 東京 rather than
    /// for Tokyo.
    var rawName: String
    /// Which regional package the station came out of.
    var region: Region
    /// One line per enabled reading. `nil` is "no localisation at all", `[]`
    /// is "every reading toggle off", and the two are different answers.
    var readings: [String]?
    /// `PopupModel.nameRoma`, which is the subline the standalone case — no
    /// localisation engine at all — falls back to.
    var nameRoma: String
    /// Every railway through the station complex, as
    /// `StationDisplay.buildPopupModel` deduped and badged them. Empty is a
    /// real answer: a stop that resolved to no platform lists no line rather
    /// than guessing at one.
    var lines: [StationDisplay.PopupRow]
    /// Keep the source identity separate from the presentation id, including
    /// for a journey stop that could not be resolved to a network platform.
    var stationCode: String? = nil
    var validFrom: String? = nil
    var validTo: String? = nil
    var temporalKind: RouteGraph.TemporalKind = .current
}

extension StationCard {
    /// A network platform's card, whose popup model was built once when the
    /// package was decoded.
    init(
        station: RailNetworkStore.DrawnStation, displayName: String,
        readings: [String]?
    ) {
        self.init(
            id: station.id,
            coordinate: station.coordinate,
            displayName: displayName,
            rawName: station.name,
            region: station.region,
            readings: readings,
            nameRoma: station.popup.nameRoma,
            lines: station.popup.lines,
            stationCode: station.stationCode,
            validFrom: station.validFrom,
            validTo: station.validTo,
            temporalKind: station.temporalKind)
    }

    /// Every spelling of this station worth asking Apple Maps about, the
    /// package's own first.
    ///
    /// The readings are included because they are the station's name in
    /// another script rather than a gloss on it: Hong Kong, Macao, Taiwan and
    /// Korea carry official ja/en/zh names in the same table Japan uses for
    /// kana and romaji, and a device answering in any of those languages
    /// answers with one of them. `nil` readings — the standalone build with no
    /// localisation engine — contribute nothing rather than an empty string.
    var searchNames: [String] {
        [rawName, displayName, nameRoma] + (readings ?? [])
    }
}

struct StationCardView: View {
    @Environment(AppLocalization.self) private var localization
    @Environment(\.dismiss) private var dismiss
    @Environment(\.closePanelSurface) private var closePanelSurface
    @Environment(\.popupHost) private var popupHost
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var card: StationCard
    var network: RailNetworkStore
    var controller: RailMapController
    var onLinePreview: (RailwayLinePreview?) -> Void = { _ in }

    /// The Apple Maps place this station is, once `StationPlaceStore` has
    /// found it. `nil` while the search is in flight and `nil` for good when
    /// the service has no such station — the two are deliberately the same
    /// state here, because the answer to both is the same link.
    @State private var place: StationPlaceStore.Place?
    @State private var isResolvingPlace = true
    @State private var shareRequest: StationShareRequest?
    @State private var detailDetent: PresentationDetent = .medium
    private struct LineDestination: Hashable {
        let stationID: String
        let lineID: String
    }

    @State private var linePath: [LineDestination] = []
    @State private var lineIsShown = false
    @State private var sheetHeight: CGFloat = 0
    @State private var sheetContentHeight: CGFloat = 0
    @State private var pendingLineFocus: MKMapRect?

    /// Recomputed as readings tables arrive. Detail content is independent
    /// of the switches that choose the map's annotation sublines.
    private var names: [Localization.StationNameField] {
        localization.stationNameFields(
            card.rawName, code: card.id, alternateCode: card.stationCode, region: card.region)
    }

    /// The link this card sends.
    ///
    /// The station's own Apple Maps place where one was found — a link that
    /// arrives at the other end as 東京駅, with its exits, its platforms and
    /// its departures — and the captioned pin where none was. The fallback is
    /// what this card sent for every station before places were resolved at
    /// all, so a service that cannot answer costs the reader nothing.
    private var appleMapsURL: URL {
        place?.url ?? StationPlaceLink.pinURL(
            name: card.displayName,
            latitude: card.coordinate.lat, longitude: card.coordinate.lon)
    }

    /// Hand the reader over to Apple Maps.
    ///
    /// The resolved map item rather than its URL, because opening the ITEM is
    /// the one path that cannot be wrong: Maps is handed the place it already
    /// agreed this station is, on the same device and the same map service,
    /// with no URL to parse and no identifier to re-resolve.
    private func openInMaps() {
        if let item = place?.item {
            _ = item.openInMaps()
        } else {
            openURL(appleMapsURL)
        }
    }

    var body: some View {
        NavigationStack(path: $linePath) {
            VStack(spacing: 0) {
                stationHeader
                RailMenuList {
                Section {
                    // The other half of the hand-off the share button starts:
                    // the same station, opened here instead of sent. Apple Maps
                    // knows what is around a station — the exits, the streets,
                    // the walk to it — and this map deliberately does not.
                    Button(action: { [perform = openInMaps] in RailTrace.mark("Button"); perform() }) {
                        Label(
                            localization.text("ios.openInMaps", fallback: "Open in Maps"),
                            systemImage: "map")
                    }
                    .accessibilityIdentifier("stationOpenInMaps")
                    if isResolvingPlace {
                        ProgressView()
                    } else if place == nil {
                        Text(localization.text("ios.station.coordinateLink",
                            fallback: "Place details are unavailable. This opens the station coordinates."))
                            .railText(.secondary)
                    }
                }

                if !card.lines.isEmpty {
                    Section {
                        ForEach(card.lines, id: \.lineID) { row in
                            NavigationLink(value: LineDestination(stationID: card.id, lineID: row.lineID)) {
                                StationCardLineRow(row: row)
                            }
                            .accessibilityIdentifier("stationLine.\(row.lineID)")
                        }
                    } header: {
                        // The catalog's own word for this (路線 / Line). The
                        // web popup heads the rows with nothing at all — it
                        // has the name directly above them and no section
                        // chrome between — but a grouped list needs a header,
                        // and inventing a string when the catalog already
                        // carries the word would be a fifth translation to
                        // keep true.
                        Text(localization.countryText("popup.line", fallback: "Line"))
                    }
                }

                Section {
                    detailRow("original", value: card.rawName)
                    ForEach(names) { field in
                        detailRow("name.\(field.kind.rawValue)", value: field.text)
                    }
                    if !card.nameRoma.isEmpty, card.nameRoma != card.rawName,
                        !names.contains(where: { $0.text == card.nameRoma }) {
                        detailRow("alternateName", value: card.nameRoma)
                    }
                } header: {
                    Text(localization.text("ios.station.names"))
                }

                Section {
                    detailRow(
                        "region",
                        value: localization.text(
                            card.region.localizationKey, fallback: card.region.fallbackName))
                    if let code = card.stationCode, !code.isEmpty {
                        detailRow("code", value: code)
                    }
                    detailRow(
                        "latitude",
                        value: String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"),
                                      card.coordinate.lat))
                    detailRow(
                        "longitude",
                        value: String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"),
                                      card.coordinate.lon))
                    if card.temporalKind != .current {
                        detailRow(
                            "recordType",
                            value: localization.text("ios.station.\(card.temporalKind.rawValue)"))
                    }
                    if let date = card.validFrom, !date.isEmpty {
                        detailRow("validFrom", value: TripDateLabel.label(date, .compact, language: localization.language))
                    }
                    if let date = card.validTo, !date.isEmpty {
                        detailRow("validTo", value: TripDateLabel.label(date, .compact, language: localization.language))
                    }
                } header: {
                    Text(localization.text("ios.station.info"))
                }
            }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .accessibilityIdentifier("stationDetailsList")
            }
            .navigationTitle("")
            .railInlineNavigation()
            .toolbar(.hidden, for: .navigationBar)
            // Keep the push outside the lazy List. The station's place lookup
            // and detent changes can both rebuild or unmount its source row.
            .navigationDestination(for: LineDestination.self) { destination in
                if destination.stationID == card.id,
                   let line = card.lines.first(where: { $0.lineID == destination.lineID }) {
                    RailwayLineCardView(
                        row: line, region: card.region, network: network,
                        onPreview: { preview in
                            lineIsShown = preview != nil
                            onLinePreview(preview)
                            if preview == nil {
                                detailDetent = .medium
                                pendingLineFocus = nil
                                controller.journeyMenuBottomObstruction = nil
                            }
                        },
                        onLocate: requestLineFocus)
                }
            }
        }
        .onChange(of: card.id) { _, _ in linePath.removeAll() }
        .sheet(item: $shareRequest) { request in
            ActivitySheet(items: [request.name, StationActivityItem(request: request)])
        }
        // Keyed on the station rather than run once, because one sheet is
        // reused for the next station the reader taps: the card is a value the
        // presentation swaps, and a `task` with no id would hold the first
        // station's place under every card after it.
        .task(id: card.id) {
            place = nil
            isResolvingPlace = true
            let resolved = await StationPlaceStore.shared.place(
                for: card,
                aliases: names.map(\.text))
            guard !Task.isCancelled else { return }
            place = resolved
            isResolvingPlace = false
        }
        #if !targetEnvironment(macCatalyst)
        .presentationDetents( // ui-token-ok: hand-built detents (spec §0.1 resident surfaces)
            lineIsShown && !dynamicTypeSize.isAccessibilitySize
                ? [.height(WorkspaceMenuMetrics.journeyCompactHeight), .medium, .large]
                : [.medium, .large], selection: $detailDetent)
        #endif
        .onGeometryChange(for: SheetMeasurements.self) { proxy in
            SheetMeasurements(height: proxy.size.height, bottomInset: proxy.safeAreaInsets.bottom)
        } action: { measurements in
            sheetContentHeight = measurements.height
            sheetHeight = measurements.height + measurements.bottomInset
            #if targetEnvironment(macCatalyst)
            if lineIsShown { controller.journeyMenuBottomObstruction = 0 }
            #else
            if lineIsShown { controller.journeyMenuBottomObstruction = bottomCover(sheetHeight) }
            #endif
            focusLineIfReady()
        }
        .onDisappear { controller.journeyMenuBottomObstruction = nil }
        .railMenuPresentationBackground()
        .railMenuPresentationCornerRadius()
        .presentationBackgroundInteraction(.enabled)
        .presentationDragIndicator(.hidden)
        .presentationContentInteraction(.scrolls)
    }

    private var stationHeader: some View {
        PopupMenuHeader(
            title: card.displayName,
            subtitle: localization.text(card.region.localizationKey, fallback: card.region.fallbackName)
        ) {
            PanelBackButton()
            SheetIconButton(
                systemImage: "square.and.arrow.up",
                accessibilityLabel: Text(localization.text("ios.share", fallback: "Share"))
            ) {
                // Present from this station's sheet host, with a snapshot of
                // the resolved place; the resident workspace is already modal.
                shareRequest = StationShareRequest(url: appleMapsURL, name: card.displayName)
            }
            .accessibilityIdentifier("stationCardShare")
            SheetCloseButton(
                accessibilityLabel: Text(localization.text("ios.close", fallback: "Close")),
                action: { close() })
                .accessibilityIdentifier("stationCardClose")
        }
        .accessibilityIdentifier("stationCardHeader")
    }

    private struct SheetMeasurements: Equatable {
        var height: CGFloat
        var bottomInset: CGFloat
    }

    /// The panel closes through the workspace; a system sheet dismisses itself.
    private func close() {
        if let closePanelSurface { closePanelSurface() } else { dismiss() }
    }

    /// What the card covers at the bottom of the map. The docked panel sits
    /// beside the map, so it covers none of it.
    private func bottomCover(_ sheetHeight: CGFloat) -> CGFloat {
        popupHost == .panel ? 0 : sheetHeight
    }

    private func requestLineFocus(_ rect: MKMapRect) {
        pendingLineFocus = rect
        #if !targetEnvironment(macCatalyst)
        if popupHost != .panel {
        withAnimation(RailMotion.animation(RailMotion.spring, reduceMotion: reduceMotion)) {
            detailDetent = dynamicTypeSize.isAccessibilitySize ? .large
                : .height(WorkspaceMenuMetrics.journeyCompactHeight)
        }
        }
        #endif
        focusLineIfReady()
    }

    private func focusLineIfReady() {
        guard let rect = pendingLineFocus, sheetHeight > 0 else { return }
        #if !targetEnvironment(macCatalyst)
        guard popupHost == .panel || dynamicTypeSize.isAccessibilitySize
            || sheetContentHeight <= WorkspaceMenuMetrics.journeyCompactHeight + 1 else { return }
        #endif
        pendingLineFocus = nil
        #if targetEnvironment(macCatalyst)
        controller.journeyMenuBottomObstruction = 0
        #else
        controller.journeyMenuBottomObstruction = bottomCover(sheetHeight)
        #endif
        controller.fit(rect)
    }

    private func detailRow(_ key: String, value: String) -> some View {
        LabeledContent {
            Text(value)
                .font(.body)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.trailing)
        } label: {
            Text(localization.text("ios.station.\(key)"))
                .railText(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("stationDetail.\(key)")
    }
}

/// One railway through this station: its badge, then its name.
///
/// `railmap-popup.js` draws the operator's mark where there is one and a
/// colour swatch where there is not — never both, and never a bare name.
/// `OperatorBranding` decides which, through `StationDisplay.buildPopupModel`.
///
/// The one thing this does NOT port is the badge's BOX. The web rule
/// (`.rp-line-logo`) is 16 points tall with a width derived from the artwork's
/// own aspect ratio and capped at 48, which a browser renders happily and a
/// list renders badly: an interchange lists a dozen railways, and a column of
/// marks that are each a different width starts every row at a different
/// optical weight. Every mark in this app is drawn in ``RouteLogoSquare``
/// instead — the artwork keeps its ratio, the box never varies — which is what
/// lets the names beside them share a left edge.
struct StationCardLineRow: View {
    var row: StationDisplay.PopupRow

    var body: some View {
        HStack(spacing: RailSpacing.s8) {
            badge
            VStack(alignment: .leading, spacing: RailSpacing.s4) {
                Text(row.label)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                if let operatorName = row.operatorName, !operatorName.isEmpty {
                    Text(JourneyBranding.companyText(operatorName))
                        .railText(.tertiary)
                } else if !row.company.isEmpty {
                    Text(JourneyBranding.companyText(row.company))
                        .railText(.tertiary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("stationLine.\(row.lineID)")
    }

    /// No glyph in the fallback: the line's own name is spelled out directly
    /// beside this square, so a tram symbol on every unbranded row would be a
    /// second thing saying "railway" and nothing saying WHICH. The colour is
    /// what distinguishes two lines the reader can already read.
    private var badge: some View {
        RouteLogoSquare(
            path: row.logo,
            color: Color(hex: row.color) ?? Color(.systemGray),
            systemImage: nil,
            side: 28)
    }
}

/// Own the native activity presentation at the station sheet, rather than
/// asking ShareLink's workspace presenter to present over an existing modal.
private struct StationShareRequest: Identifiable {
    let url: URL
    let name: String
    var id: String { url.absoluteString }
}

private final class StationActivityItem: NSObject, UIActivityItemSource {
    let request: StationShareRequest

    init(request: StationShareRequest) { self.request = request }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        request.url
    }

    func activityViewController(_ activityViewController: UIActivityViewController,
                                itemForActivityType activityType: UIActivity.ActivityType?) -> Any? {
        request.url
    }

    func activityViewController(_ activityViewController: UIActivityViewController,
                                subjectForActivityType activityType: UIActivity.ActivityType?) -> String {
        request.name
    }
}

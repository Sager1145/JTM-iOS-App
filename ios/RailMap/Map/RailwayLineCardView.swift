import MapKit
import RailCore
import RailPresentation
import SwiftUI

/// The Metal map already draws the network. A line card needs its published
/// station order and extent, without adding a synthetic trip to the library.
nonisolated struct RailwayLinePreview: Sendable {
    struct Station: Sendable {
        let stationCode: String
        let name: String
    }

    let stations: [Station]
    let bounds: MKMapRect

    @concurrent static func make(line: CompactPackage.Line, country: String) async throws -> Self? {
        // Keep the line's own station identities, including platform aliases.
        // The compact display package has no dated geometry variants.
        let stations = line.displayStations
        guard !stations.isEmpty else { return nil }
        var bounds = MKMapRect.null
        func include(_ points: [Coordinate]) {
            for point in AppleMapDatum.display(points, country: country) {
                let coordinate = CLLocationCoordinate2D(latitude: point.lat, longitude: point.lon)
                guard CLLocationCoordinate2DIsValid(coordinate) else { continue }
                bounds = bounds.union(MKMapRect(origin: MKMapPoint(coordinate),
                                                size: MKMapSize(width: 0, height: 0)))
            }
        }
        include(stations.map(\.coordinate))
        for interval in CompactPackage.decodeDisplayIntervals(line) {
            try Task.checkCancellation()
            include(interval)
        }
        for lead in line.displayBranchLeadIns { include(lead) }
        for branch in line.displayReversalBranches { include(branch) }
        guard !bounds.isNull else { return nil }
        return Self(stations: stations.map { Station(stationCode: $0.id, name: $0.name) },
                    bounds: bounds)
    }
}

struct RailwayLineCardView: View {
    let row: StationDisplay.PopupRow
    let region: Region
    let network: RailNetworkStore
    let onPreview: (RailwayLinePreview?) -> Void
    let onLocate: (MKMapRect) -> Void
    /// Close action when the card is a surface's root (the panel has nothing to
    /// `dismiss`); a card pushed onto a stack leaves it nil and pops.
    var onClose: (() -> Void)?
    @Environment(AppLocalization.self) private var localization
    @Environment(\.dismiss) private var dismiss
    @Environment(\.panelBackStep) private var panelBackStep
    @State private var preview: RailwayLinePreview?
    @State private var failure: String?
    @State private var reload = 0

    var body: some View {
        RailMenuList {
            Section {
                HStack(spacing: RailSpacing.s12) {
                    VStack(alignment: .leading, spacing: RailSpacing.s4) {
                        Text(row.label).font(.title2.weight(.semibold))
                        Text(row.operatorName ?? row.company)
                            .railText(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    RouteLogoSquare(path: row.logo, color: Color(hex: row.color) ?? .accentColor,
                                    systemImage: nil, side: WorkspaceMenuMetrics.journeyLogoSide)
                }
                .accessibilityIdentifier("railwayLineHeading")
                if let preview {
                    Button {
                        RailTrace.mark("Button")
                        onLocate(preview.bounds)
                    } label: {
                        Label(localization.countryText("ios.journey.locateRoute"), systemImage: "viewfinder")
                    }
                    .disabled(preview.bounds.isNull)
                    .accessibilityIdentifier("railwayLineLocate")
                    LabeledContent(localization.text("ios.station.region"),
                                   value: localization.text(region.localizationKey, fallback: region.fallbackName))
                }
            }
            if let preview {
                Section {
                    ForEach(preview.stations, id: \.stationCode) { station in
                        Text(localization.stationName(station.name, code: station.stationCode, region: region))
                    }
                } header: {
                    Text(localization.text("ios.routeGuide.stationCount", params: ["count": .number(Double(preview.stations.count))]))
                }
                .accessibilityIdentifier("railwayLineStations")
            } else if let failure {
                Section {
                    Text(failure).foregroundStyle(.secondary)
                    Button(localization.countryText("ios.journey.retry")) { RailTrace.mark("Button"); reload += 1 }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .railInlineNavigation()
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            if panelBackStep != nil {
                ToolbarItem(placement: .topBarLeading) { PanelBackButton() }
                    .railMenuToolbarControl()
            }
            ToolbarItem(placement: .topBarTrailing) {
                // Keep the same compact glyph and full touch target as the
                // station header, even when the native bar proposes 36 pt.
                SheetCloseButton(
                    accessibilityLabel: Text(localization.text("ios.close", fallback: "Close")),
                    action: { if let onClose { onClose() } else { dismiss() } })
                    .fixedSize()
                    .accessibilityIdentifier("railwayLineClose")
            }
            .railMenuToolbarControl()
        }
        .task(id: "\(region.code)|\(row.lineID)|\(reload)") {
            preview = nil
            failure = nil
            do {
                let loaded = try await network.linePreview(
                    region: region, lineID: row.lineID)
                try Task.checkCancellation()
                preview = loaded
                onPreview(loaded)
                onLocate(loaded.bounds)
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                failure = error.localizedDescription
            }
        }
        .onDisappear { onPreview(nil) }
    }
}

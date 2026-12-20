import MapKit
import RailCore
import RailPresentation
import SwiftUI

/// A temporary renderer input, never a persisted journey or a passport record.
nonisolated struct RailwayLinePreview: Sendable {
    static let rideIDPrefix = "network-line|"

    static func isPreviewRide(_ id: String?) -> Bool {
        id?.hasPrefix(rideIDPrefix) == true
    }

    struct Station: Sendable, Hashable {
        let stationCode: String
        let name: String
        let lat: Double
        let lon: Double
    }

    let stations: [Station]
    let ride: RiddenRouteStore.DrawnRide
    let bounds: MKMapRect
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
    @Environment(DisplaySettings.self) private var display: DisplaySettings?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.panelBackStep) private var panelBackStep
    @State private var preview: RailwayLinePreview?
    @State private var failure: String?
    @State private var reload = 0

    var body: some View {
        List {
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
                RailSheetCloseButton(label: Text(localization.text("ios.close", fallback: "Close"))) {
                    if let onClose { onClose() } else { dismiss() }
                }
                .accessibilityIdentifier("railwayLineClose")
            }
        }
        .task(id: reload) {
            failure = nil
            do {
                let loaded = try await network.linePreview(
                    region: region, lineID: row.lineID, era: display?.networkEra ?? .current)
                try Task.checkCancellation()
                preview = loaded
                onPreview(loaded)
                onLocate(loaded.bounds)
            } catch is CancellationError {
            } catch {
                failure = error.localizedDescription
            }
        }
        .onDisappear { onPreview(nil) }
    }
}

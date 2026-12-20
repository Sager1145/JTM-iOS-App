import MapKit
import RailCore
import SwiftUI

/// Feeds the existing trip renderer and hit tester. Synthetic IDs are
/// scoped to one comparison and never enter a user's saved journeys.
@MainActor
struct EditorRouteComparison {
    struct Entry: Identifiable {
        let train: Train
        let title: String
        let via: String
        let index: Int
        var id: String { train.id }
    }
    let entries: [Entry]
    let bounds: MKMapRect
    let choose: (Int) -> Void

    init?(model: TripDraftModel, candidates: [TripRoutePlanner.Corridor], labels: [String],
          offset: Int = 0, choose: @escaping (Int) -> Void) {
        let colors = ["#0088FF", "#FF8900", "#AB54EF", "#00AE85"]
        var rows: [Entry] = []
        var bounds = MKMapRect.null
        let token = UUID().uuidString
        for (index, corridor) in candidates.enumerated().dropFirst(offset).prefix(JourneyEditorView.maximumDrawnRoutes) {
            guard var train = model.candidateTrain(for: corridor) else { continue }
            train.id = "__compare_\(token)_\(index)"
            train.style = TrainStyle(color: colors[index % colors.count])
            train.visible = true
            train.routeConfirmation = nil
            for stop in corridor.choice.stations {
                if let station = model.catalog?.station(StationKey(regionCode: model.region.code, sourceCode: stop.code)) {
                    let point = MKMapPoint(CLLocationCoordinate2D(latitude: station.latitude, longitude: station.longitude))
                    bounds = bounds.union(MKMapRect(origin: point, size: MKMapSize(width: 1, height: 1)))
                }
            }
            let via = corridor.choice.stations.dropFirst().dropLast().prefix(4).map(\.name).joined(separator: " → ")
            rows.append(Entry(train: train, title: labels[index], via: via, index: index))
        }
        guard !rows.isEmpty else { return nil }
        self.bounds = bounds
        entries = rows
        self.choose = choose
    }
}

struct EditorMapLegend: View {
    @Environment(AppLocalization.self) private var localization
    let comparison: EditorRouteComparison
    let hits: Set<String>
    let select: (String?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(localization.text("ios.newTrip.chooseOnMap")).font(.headline)
                Spacer()
                SheetCloseButton(accessibilityLabel: Text(localization.text("ios.cancel"))) {
                    select(nil)
                }
            }
            ForEach(comparison.entries) { row in
                Button { RailTrace.mark("Button"); select(row.id) } label: {
                    HStack {
                        Text("\(row.index + 1)").font(.subheadline.bold())
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(Color(hex: row.train.displayColorHex) ?? .accentColor, in: Circle())
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.title).font(.subheadline.weight(.medium)).lineLimit(2)
                            if !row.via.isEmpty { Text(row.via).font(.caption).lineLimit(1) }
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: RailSize.touch, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(RailRowPressStyle(cornerRadius: RailRadius.control))
                .opacity(hits.isEmpty || hits.contains(row.id) ? 1 : 0.42)
                .animation(RailMotion.crossfade, value: hits.contains(row.id))
                .accessibilityIdentifier("newTripMapRoute-\(row.index)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: 310)
        .railGlass(in: RoundedRectangle(cornerRadius: RailRadius.card, style: .continuous))
        .padding(.trailing, 12)
        .padding(.top, 62)
    }
}

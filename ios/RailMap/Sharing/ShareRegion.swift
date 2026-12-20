import RailCore
import SwiftUI

/// Limit the original share selection, never the user's workspace filters.
enum ShareRegion: Hashable {
    case all
    case country(Region)
    case japan(StatisticsArea)

    var country: Region? {
        switch self {
        case .all: nil
        case .country(let region): region
        case .japan: .jp
        }
    }

    @MainActor func title(_ l: AppLocalization) -> String {
        switch self {
        case .all: l.text("ios.region.all", fallback: "All regions")
        case .country(let region): StatisticsFormat.regionName(region, localization: l)
        case .japan(let area): l.text(area.localizationKey, fallback: area.fallbackName)
        }
    }

    func filter(_ trains: [Train], index: JapanAreaIndex?) -> [Train] {
        switch self {
        case .all: return trains
        case .country(let region): return trains.filter { Region.resolved($0) == region }
        case .japan(let area):
            guard let members = index?.members(in: area) else { return [] }
            return trains.filter { members.contains($0.id) }
        }
    }
}

struct ShareRegionPicker: View {
    let localization: AppLocalization
    let regions: [Region]
    let index: JapanAreaIndex?
    @Binding var selection: ShareRegion

    var body: some View {
        Menu {
            choice(.all)
            ForEach(regions) { region in
                choice(.country(region))
            }
            if let index {
                Section(StatisticsFormat.regionName(.jp, localization: localization)) {
                    ForEach(StatisticsArea.allCases.filter { !index.members(in: $0).isEmpty }) { area in
                        choice(.japan(area))
                    }
                }
            }
        } label: {
            HStack {
                Image(systemName: "globe.asia.australia")
                Text(selection.title(localization)).lineLimit(2)
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down").font(.caption)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }.railTraceTap("Menu")
        .menuStyle(.button)
        .jtmPlainAction()
        .accessibilityLabel(localization.text("ios.stats.shareCardRegion"))
        .accessibilityValue(selection.title(localization))
        .accessibilityIdentifier("shareRegionPicker")
    }

    private func choice(_ value: ShareRegion) -> some View {
        Button { RailTrace.mark("Button"); selection = value } label: {
            if selection == value {
                Label(value.title(localization), systemImage: "checkmark")
            } else {
                Text(value.title(localization))
            }
        }
    }
}

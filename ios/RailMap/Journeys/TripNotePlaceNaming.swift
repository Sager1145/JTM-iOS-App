import RailCore

/// The one place a trip note's place is put into words, for the trip card and
/// the map's marker label and pick banner alike. Always the trip's own stops.
@MainActor
enum TripNotePlaceNaming {
    /// "At A", "A → B", "Pinned on map" or "No place".
    static func place(_ anchor: TripNoteAnchor, stops: [Stop], region: Region?,
                      localization: AppLocalization) -> String {
        switch TripNotePlacement.resolve(anchor, stops: stops) {
        case .station(let index):
            return localization.text("ios.tripNotes.placeAtStation", params: [
                "station": .string(stationName(stops[index], region: region, localization: localization)),
            ])
        case .interval(let from, let to, _):
            return localization.text("ios.tripNotes.placeBetween", params: [
                "from": .string(stationName(stops[from], region: region, localization: localization)),
                "to": .string(stationName(stops[to], region: region, localization: localization)),
            ])
        case .coordinate: return localization.text("ios.tripNotes.placeOnMap")
        case .unplaced:
            // A route edit can remove the referenced stops. Keep the original
            // place in the note, without attaching it to an unrelated stop.
            switch anchor {
            case .station(let station, _) where !station.name.isEmpty:
                return localization.text("ios.tripNotes.originalStation", params: [
                    "station": .string(station.name),
                ])
            case .interval(let from, let to, _, _) where !from.name.isEmpty && !to.name.isEmpty:
                return localization.text("ios.tripNotes.placeBetween", params: [
                    "from": .string(from.name), "to": .string(to.name),
                ])
            default:
                return localization.text("ios.tripNotes.placeUnplaced")
            }
        }
    }

    static func stationName(_ stop: Stop, region: Region?, localization: AppLocalization) -> String {
        localization.stationName(stop.name, code: stop.n02StationCode, region: region)
    }
}

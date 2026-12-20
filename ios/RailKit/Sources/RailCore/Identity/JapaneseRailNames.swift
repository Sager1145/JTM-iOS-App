import Foundation

/// Display-only projection. The solver and editor keep native names and source IDs.
/// A name-only lookup exists only when every membership agrees on its spelling.
public struct JapaneseRailNames: Decodable, Sendable {
    public let stations: [String: String]
    public let localizedStations: [String: [String: String]]
    public let lines: [String: String]
    public let lineNames: [String: String]

    public static let shared: Self? = {
        guard let url = Bundle.module.url(forResource: "jp-display-names", withExtension: "json"),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        guard let source = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        var display = source.stations.mapValues(englishStationLabel)
        display["関西空港"] = "Kansai Airport"
        return Self(stations: display, localizedStations: source.localizedStations,
                    lines: source.lines, lineNames: source.lineNames)
    }()

    /// Normalise signboard capitals in UI only. Keep short codes and mixed-case brands.
    static func englishStationLabel(_ text: String) -> String {
        if text == "Kansai-airport" { return "Kansai Airport" }
        guard text.count > 3, text == text.uppercased(), text != "TOKYO SKYTREE",
              text.allSatisfy({ $0.isLetter || $0 == "-" || $0 == " " }) else { return text }
        return text.capitalized
    }

    public func line(id: String?, name: String) -> String? {
        if id == "jp-大阪市高速電気軌道-南港ポートタウン線" { return "Nanko Port Town Line" }
        if let id, id.hasPrefix("jp-") { return lines[id] }
        return lineNames[name]
    }
}

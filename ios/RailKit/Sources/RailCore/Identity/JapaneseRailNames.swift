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
        return try? JSONDecoder().decode(Self.self, from: data)
    }()

    public func line(id: String?, name: String) -> String? {
        if let id, id.hasPrefix("jp-") { return lines[id] }
        return lineNames[name]
    }
}

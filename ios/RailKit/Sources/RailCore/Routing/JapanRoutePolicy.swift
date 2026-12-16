import Foundation

/// Eligibility belongs to a service on a dated interval, independently of its label or colour.
struct JapanRoutePolicy: Sendable {
    enum Network: Sendable { case conventional, highSpeed, unknown }
    let network: Network
    let exceptions: Set<String>
    let exceptionLines: Set<String>

    static func network(_ type: String?) -> Network {
        let value = (type ?? "").lowercased().filter { !$0.isWhitespace && $0 != "-" }
        if ["新幹線", "新干线", "shinkansen", "highspeed", "高速鉄道"].contains(where: value.contains)
            || value == "高速" { return .highSpeed }
        if ["普通","各停","各駅","快速","急行","特急","寝台","準急","通勤","地下鉄","路面電車",
            "モノレール","新交通","local","rapid","express","sleeper","commuter","metro","tram",
            "特快","普快","普速","区间车","區間車"].contains(where: value.contains) { return .conventional }
        return .unknown
    }

    static func isHighSpeed(_ line: CompactPackage.Line) -> Bool {
        line.name.contains("新幹線") || ["high_speed", "shinkansen"].contains(line.kind ?? "")
    }

    // Reviewed bidirectional chains, in jp-2025 station order. Matching whole
    // interval identities keeps unrelated 奥羽線 branches outside the exception.
    private static func intervals(_ line: String, _ codes: String) -> Set<String> {
        let stations = codes.split(separator: " ").map(String.init)
        return Set(zip(stations, stations.dropFirst()).map {
            "jp-東日本旅客鉄道-\(line)@" + min($0, $1) + ":" + max($0, $1)
        })
    }
    private static let akita = intervals("田沢湖線",
        "000792 010169 000786 000789 000798 000797 000802 000795 000804 000823 000830 000833 000837 000844 000847 000848 000852 000854")
        .union(intervals("奥羽線", "000783 000806 000810 000805 000827 000838 000842 000849 000854"))
    private static let yamagata = intervals("奥羽線",
        "001194 001206 001214 001218 001224 001234 001256 001273 001279 001302 001319 001328 001341 001342 001363 001366 001373")
    private static let shinjo = intervals("奥羽線",
        "001004 001032 001038 001041 001047 001059 001072 001075 001089 001093 001100 001114 001117 001120 001130 001137 001148 001171 001194")

    init(type: String?, service: String, date: String?) {
        let name = (service + " " + (type ?? "")).lowercased()
        let komachi = ["こまち", "komachi", "秋田新幹線"].contains(where: name.contains)
        let tsubasa = ["つばさ", "tsubasa", "山形新幹線"].contains(where: name.contains)
        let kind = Self.network(type)
        let day = Dates.normalizeDateString(date) ?? ""
        var extra: Set<String> = []
        if kind != .conventional, komachi != tsubasa {
            if komachi, day >= "1997-03-22" { extra = Self.akita }
            if tsubasa, day >= "1992-07-01" {
                extra = Self.yamagata
                if day >= "1999-12-04" { extra.formUnion(Self.shinjo) }
            }
        }
        network = extra.isEmpty ? kind : .highSpeed
        exceptions = extra
        exceptionLines = Set(extra.compactMap(RailIntervalCodes.lineID(ofIntervalCode:)))
    }

    func permits(_ line: CompactPackage.Line) -> Bool {
        switch network {
        case .highSpeed: Self.isHighSpeed(line) || exceptionLines.contains(line.id)
        case .conventional: !Self.isHighSpeed(line)
        case .unknown: true
        }
    }
}

import Foundation

/// Physical track direction and the direction of stored station order are
/// separate facts. Only source-backed package metadata restricts traversal.
public enum RailwayDirection {
    public static func allowedDirections(for line: CompactPackage.Line, intervalIndex: Int) -> [Int] {
        let traversal: [Int]
        switch line.permittedTraversal {
        case "forward": traversal = [1]
        case "reverse": traversal = [-1]
        default: traversal = [-1, 1]
        }
        guard let order = line.stationOrderDirection, ["up", "down"].contains(order) else { return traversal }
        var physical = line.alignmentDirection
        if physical != "up" && physical != "down" {
            physical = nil
            for pair in line.alignmentPairs where pair.direction == "up" || pair.direction == "down" {
                guard pair.with != line.id,
                      let start = line.stations.firstIndex(where: { $0.name == pair.from }),
                      let end = line.stations.firstIndex(where: { $0.name == pair.to }),
                      (min(start, end)..<max(start, end)).contains(intervalIndex) else { continue }
                physical = pair.direction
                break
            }
        }
        guard let physical else { return traversal }
        let sign = physical == order ? 1 : -1
        return traversal.filter { $0 == sign }
    }
}

/// The order is an occurrence sequence. A return over the same station is
/// legitimate only when the selected path actually visits it again.
public enum StationTraversal {
    public static func contains(_ proposed: [String], in path: [String]) -> Bool {
        var cursor = 0
        for code in path where proposed.indices.contains(cursor) && proposed[cursor] == code { cursor += 1 }
        return cursor == proposed.count
    }

    /// Repeated endpoints are distinct visits. A caller with published
    /// clocks can disambiguate them. Never silently pick the first visit.
    public static func rideRanges(in path: [String], from: String?, to: String?, via: [String] = []) -> [ClosedRange<Int>] {
        var ranges: [ClosedRange<Int>] = []
        for i in path.indices where from.map({ path[i] == $0 }) ?? (i == 0) {
            for j in (i + 1)..<path.count where to.map({ path[j] == $0 }) ?? (j == path.count - 1) {
                if via.isEmpty || contains(via, in: Array(path[(i + 1)..<j])) { ranges.append(i...j) }
            }
        }
        return ranges
    }

    public static func permits(_ codes: [String], on line: CompactPackage.Line) -> Bool {
        let count = line.stations.count
        guard count > 1, codes.count > 1 else { return false }
        for start in line.stations.indices where line.stations[start].id == codes.first {
            for sign in [1, -1] {
                var index = start
                var nextCall = 1
                for _ in 0..<(line.isLoop ? count : count - 1) {
                    let next = index + sign
                    if !line.isLoop && !line.stations.indices.contains(next) { break }
                    let target = (next + count) % count
                    let edge = sign == 1 ? index : target
                    guard line.segments.indices.contains(edge),
                          RailwayDirection.allowedDirections(for: line, intervalIndex: edge).contains(sign) else { break }
                    index = target
                    if line.stations[index].id == codes[nextCall] {
                        nextCall += 1
                        if nextCall == codes.count { return true }
                    }
                }
            }
        }
        return false
    }
}

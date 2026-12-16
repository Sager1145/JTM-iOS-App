import Foundation

public struct StationKey: Hashable, Codable, Sendable {
    public var regionCode: String
    public var sourceCode: String

    public init(regionCode: String, sourceCode: String) {
        self.regionCode = regionCode
        self.sourceCode = sourceCode
    }
}

public struct OperatorRedirect: Hashable, Sendable {
    public var regionCode: String
    public var fromOfficialName: String
    public var operatorID: String

    public init(regionCode: String, fromOfficialName: String, operatorID: String) {
        self.regionCode = regionCode
        self.fromOfficialName = fromOfficialName
        self.operatorID = operatorID
    }
}

public struct CatalogOperator: Hashable, Codable, Sendable {
    public var id: String
    public var regionCode: String
    public var name: String
    public var shortName: String?
    public var aliases: [String]

    public init(
        id: String, regionCode: String, name: String, shortName: String? = nil, aliases: [String] = []
    ) {
        self.id = id
        self.regionCode = regionCode
        self.name = name
        self.shortName = shortName
        self.aliases = aliases
    }
}

public struct CatalogLine: Hashable, Codable, Sendable {
    public var id: String
    public var regionCode: String
    public var operatorIDs: [String]
    public var name: String
    public var aliases: [String]
    /// Passenger route symbol (`MO`, `JY`). Absent when the package has none.
    public var lineCode: String?
    /// Package rank. Lower is the more important line and sorts first in a label.
    public var rank: Int

    public init(
        id: String, regionCode: String, operatorIDs: [String], name: String, aliases: [String] = [],
        lineCode: String? = nil, rank: Int = 0
    ) {
        self.id = id
        self.regionCode = regionCode
        self.operatorIDs = operatorIDs
        self.name = name
        self.aliases = aliases
        self.lineCode = lineCode
        self.rank = rank
    }
}

public struct CatalogStation: Hashable, Codable, Sendable {
    public var key: StationKey
    public var name: String
    public var aliases: [String]
    public var longitude: Double
    public var latitude: Double

    public init(
        key: StationKey, name: String, aliases: [String] = [], longitude: Double, latitude: Double
    ) {
        self.key = key
        self.name = name
        self.aliases = aliases
        self.longitude = longitude
        self.latitude = latitude
    }
}

public struct StationLineMembership: Hashable, Codable, Sendable {
    public var stationKey: StationKey
    public var lineID: String
    public var regionCode: String
    public var membershipID: String
    public var sequence: Int
    public var longitude: Double
    public var latitude: Double

    public init(
        stationKey: StationKey, lineID: String, regionCode: String, membershipID: String,
        sequence: Int, longitude: Double, latitude: Double
    ) {
        self.stationKey = stationKey
        self.lineID = lineID
        self.regionCode = regionCode
        self.membershipID = membershipID
        self.sequence = sequence
        self.longitude = longitude
        self.latitude = latitude
    }
}

public enum EditorCatalogIssue: Hashable, Sendable {
    case duplicateLineID(regionCode: String, lineID: String)
    case duplicateMembershipID(String)
    case redirectCycle(regionCode: String, fromOfficialName: String)
    case dangling
}

public struct EditorCatalogLineSource: Sendable {
    public var regionCode: String
    public var lineID: String
    public var name: String
    public var nameNorm: String?
    public var nameRoma: String?
    public var operatorName: String?
    public var operatorShort: String?
    public var stations: [EditorCatalogStationSource]
    public var lineCode: String?
    public var rank: Int

    public init(
        regionCode: String, lineID: String, name: String, nameNorm: String? = nil,
        nameRoma: String? = nil, operatorName: String? = nil, operatorShort: String? = nil,
        stations: [EditorCatalogStationSource] = [],
        lineCode: String? = nil, rank: Int = 0
    ) {
        self.regionCode = regionCode
        self.lineID = lineID
        self.name = name
        self.nameNorm = nameNorm
        self.nameRoma = nameRoma
        self.operatorName = operatorName
        self.operatorShort = operatorShort
        self.stations = stations
        self.lineCode = lineCode
        self.rank = rank
    }
}

public struct EditorCatalogStationSource: Sendable {
    public var sourceCode: String
    public var name: String
    public var nameRoma: String?
    public var longitude: Double
    public var latitude: Double

    init(_ station: CompactPackage.Station) {
        self.init(sourceCode: station.id, name: station.name, nameRoma: station.nameRoma,
                  longitude: station.coordinate.lon, latitude: station.coordinate.lat)
    }

    public init(
        sourceCode: String, name: String, nameRoma: String? = nil, longitude: Double, latitude: Double
    ) {
        self.sourceCode = sourceCode
        self.name = name
        self.nameRoma = nameRoma
        self.longitude = longitude
        self.latitude = latitude
    }
}

public struct EditorCatalog: Sendable {
    public let issues: [EditorCatalogIssue]

    private let operatorsByRegion: [String: [CatalogOperator]]
    private let operatorIndex: [String: [String: CatalogOperator]]
    private let operatorNamesByRegion: [String: [String: String]]
    private let linesByRegion: [String: [CatalogLine]]
    private let stationsByRegion: [String: [CatalogStation]]
    private let keysByStationName: [String: [StationKey]]
    private let linesByOperator: [String: [CatalogLine]]
    private let lineIndex: [EditorCatalogLineKey: CatalogLine]
    private let stationIndex: [StationKey: CatalogStation]
    private let membershipsByLine: [EditorCatalogLineKey: [StationLineMembership]]
    private let membershipsByStation: [StationKey: [StationLineMembership]]
    /// `StationLabel` line labels, keyed by region then line id. Built once.
    private let lineLabelsByRegion: [String: [String: String]]

    fileprivate init(
        issues: [EditorCatalogIssue],
        operatorsByRegion: [String: [CatalogOperator]],
        linesByOperator: [String: [CatalogLine]],
        lineIndex: [EditorCatalogLineKey: CatalogLine],
        stationIndex: [StationKey: CatalogStation],
        membershipsByLine: [EditorCatalogLineKey: [StationLineMembership]],
        membershipsByStation: [StationKey: [StationLineMembership]]
    ) {
        self.issues = issues
        self.operatorsByRegion = operatorsByRegion
        self.linesByOperator = linesByOperator
        self.lineIndex = lineIndex
        self.stationIndex = stationIndex
        self.membershipsByLine = membershipsByLine
        self.membershipsByStation = membershipsByStation
        let operators = operatorsByRegion.mapValues {
            Dictionary($0.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
        operatorIndex = operators
        let names = operators.mapValues { $0.mapValues(\.name) }
        operatorNamesByRegion = names
        let lines = Dictionary(grouping: lineIndex.values, by: \.regionCode)
        linesByRegion = lines.mapValues { values in
            values.sorted { $0.name == $1.name ? $0.id < $1.id : $0.name < $1.name }
        }
        var labels: [String: [String: String]] = [:]
        for (region, values) in lines {
            labels[region] = StationLabel.lineLabels(lines: values, operatorNames: names[region] ?? [:])
        }
        lineLabelsByRegion = labels

        stationsByRegion = Dictionary(grouping: stationIndex.values, by: \.key.regionCode).mapValues { values in
            values.sorted { a, b in
                a.name == b.name ? a.key.sourceCode < b.key.sourceCode : a.name < b.name
            }
        }
        // A spelling can denote several company stations. Index each station
        // just once per folded spelling and keep the original ambiguity order.
        var keys: [String: [StationKey]] = [:]
        for station in stationIndex.values {
            var spellings = Set(station.aliases.map(EditorCatalogMatch.fold))
            spellings.insert(EditorCatalogMatch.fold(station.name))
            for spelling in spellings { keys[spelling, default: []].append(station.key) }
        }
        keysByStationName = keys.mapValues { values in
            values.sorted { a, b in
                a.regionCode == b.regionCode ? a.sourceCode < b.sourceCode : a.regionCode < b.regionCode
            }
        }
    }

    func operatorsByID(in regionCode: String) -> [String: CatalogOperator] {
        operatorIndex[regionCode] ?? [:]
    }

    public func operatorNames(in regionCode: String) -> [String: String] {
        operatorNamesByRegion[regionCode] ?? [:]
    }

    /// Line labels for one country. Computed when the catalog is built.
    public func storedLineLabels(regionCode: String) -> [String: String] {
        lineLabelsByRegion[regionCode] ?? [:]
    }

    public func operators(in regionCode: String) -> [CatalogOperator] {
        operatorsByRegion[regionCode] ?? []
    }

    public func stations(in regionCode: String) -> [CatalogStation] {
        stationsByRegion[regionCode] ?? []
    }

    public func lines(in regionCode: String) -> [CatalogLine] {
        linesByRegion[regionCode] ?? []
    }

    public func lines(operatorID: String) -> [CatalogLine] {
        linesByOperator[operatorID] ?? []
    }

    public func line(id: String, regionCode: String) -> CatalogLine? {
        lineIndex[EditorCatalogLineKey(regionCode: regionCode, lineID: id)]
    }

    public func station(_ key: StationKey) -> CatalogStation? {
        stationIndex[key]
    }

    public func memberships(lineID: String, regionCode: String) -> [StationLineMembership] {
        membershipsByLine[EditorCatalogLineKey(regionCode: regionCode, lineID: lineID)] ?? []
    }

    public func memberships(stationKey: StationKey) -> [StationLineMembership] {
        membershipsByStation[stationKey] ?? []
    }

    public func candidates(named query: String, regionCode: String?) -> [CatalogStation] {
        let needle = EditorCatalogMatch.fold(query)
        return (keysByStationName[needle] ?? []).compactMap { key in
            if let regionCode, key.regionCode != regionCode { return nil }
            return stationIndex[key]
        }
    }
}

public enum EditorCatalogBuilder {
    public static func build(
        _ lines: [EditorCatalogLineSource],
        operatorRedirects: [OperatorRedirect] = []
    ) -> EditorCatalog {
        let redirects = EditorCatalogRedirects.resolve(operatorRedirects)
        var issues = redirects.issues

        var operatorAcc: [String: EditorCatalogOperatorAcc] = [:]
        var catalogLines: [CatalogLine] = []
        var seenLines: Set<EditorCatalogLineKey> = []
        var memberships: [StationLineMembership] = []
        var seenMemberships: Set<String> = []
        var stationAcc: [StationKey: EditorCatalogStationAcc] = [:]

        appendLines(
            lines, redirects: redirects, issues: &issues, operatorAcc: &operatorAcc,
            catalogLines: &catalogLines, seenLines: &seenLines, memberships: &memberships,
            seenMemberships: &seenMemberships, stationAcc: &stationAcc)

        var operatorsByRegion: [String: [CatalogOperator]] = [:]
        indexOperators(operatorAcc, operatorsByRegion: &operatorsByRegion)

        var linesByOperator: [String: [CatalogLine]] = [:]
        var lineIndex: [EditorCatalogLineKey: CatalogLine] = [:]
        indexLines(catalogLines, linesByOperator: &linesByOperator, lineIndex: &lineIndex)

        var membershipsByLine: [EditorCatalogLineKey: [StationLineMembership]] = [:]
        var membershipsByStation: [StationKey: [StationLineMembership]] = [:]
        indexMemberships(memberships, membershipsByLine: &membershipsByLine,
            membershipsByStation: &membershipsByStation)

        var stationIndex: [StationKey: CatalogStation] = [:]
        for (key, acc) in stationAcc {
            stationIndex[key] = acc.station(key)
        }

        return EditorCatalog(
            issues: issues,
            operatorsByRegion: operatorsByRegion,
            linesByOperator: linesByOperator,
            lineIndex: lineIndex,
            stationIndex: stationIndex,
            membershipsByLine: membershipsByLine,
            membershipsByStation: membershipsByStation
        )
    }

    private static func appendLines(
        _ lines: [EditorCatalogLineSource], redirects: EditorCatalogRedirects,
        issues: inout [EditorCatalogIssue], operatorAcc: inout [String: EditorCatalogOperatorAcc],
        catalogLines: inout [CatalogLine], seenLines: inout Set<EditorCatalogLineKey>,
        memberships: inout [StationLineMembership], seenMemberships: inout Set<String>,
        stationAcc: inout [StationKey: EditorCatalogStationAcc]
    ) {
        for line in lines {
            let lineKey = EditorCatalogLineKey(regionCode: line.regionCode, lineID: line.lineID)
            if seenLines.contains(lineKey) {
                issues.append(.duplicateLineID(regionCode: line.regionCode, lineID: line.lineID))
                continue
            }
            seenLines.insert(lineKey)

            let operatorID = redirects.operatorID(for: line)
            let officialName = EditorCatalogIdentity.collapseWhitespace(line.operatorName ?? "")
            operatorAcc[operatorID, default: EditorCatalogOperatorAcc(
                id: operatorID, regionCode: line.regionCode, name: officialName
            )].absorb(officialName: officialName, operatorShort: line.operatorShort)

            catalogLines.append(CatalogLine(
                id: line.lineID,
                regionCode: line.regionCode,
                operatorIDs: [operatorID],
                name: line.name,
                aliases: EditorCatalogIdentity.lineAliases(line),
                lineCode: line.lineCode,
                rank: line.rank
            ))

            appendMemberships(
                line, issues: &issues, memberships: &memberships,
                seenMemberships: &seenMemberships, stationAcc: &stationAcc)
        }
    }

    private static func appendMemberships(
        _ line: EditorCatalogLineSource, issues: inout [EditorCatalogIssue],
        memberships: inout [StationLineMembership], seenMemberships: inout Set<String>,
        stationAcc: inout [StationKey: EditorCatalogStationAcc]
    ) {
        for (sequence, station) in line.stations.enumerated() {
            let membershipID = [
                line.regionCode, line.lineID, station.sourceCode, String(sequence),
            ].joined(separator: "|")
            if seenMemberships.contains(membershipID) {
                issues.append(.duplicateMembershipID(membershipID))
                continue
            }
            seenMemberships.insert(membershipID)

            let key = StationKey(regionCode: line.regionCode, sourceCode: station.sourceCode)
            let membership = StationLineMembership(
                stationKey: key,
                lineID: line.lineID,
                regionCode: line.regionCode,
                membershipID: membershipID,
                sequence: sequence,
                longitude: station.longitude,
                latitude: station.latitude
            )
            memberships.append(membership)
            stationAcc[key, default: EditorCatalogStationAcc(
                name: station.name,
                longitude: station.longitude,
                latitude: station.latitude,
                lineID: line.lineID,
                sequence: sequence
            )].absorb(station, lineID: line.lineID, sequence: sequence)
        }
    }

    private static func indexOperators(
        _ operatorAcc: [String: EditorCatalogOperatorAcc],
        operatorsByRegion: inout [String: [CatalogOperator]]
    ) {
        for acc in operatorAcc.values {
            operatorsByRegion[acc.regionCode, default: []].append(acc.operator)
        }
        operatorsByRegion = operatorsByRegion.mapValues { rows in
            rows.sorted { $0.id < $1.id }
        }
    }

    private static func indexLines(
        _ catalogLines: [CatalogLine], linesByOperator: inout [String: [CatalogLine]],
        lineIndex: inout [EditorCatalogLineKey: CatalogLine]
    ) {
        for line in catalogLines {
            lineIndex[EditorCatalogLineKey(regionCode: line.regionCode, lineID: line.id)] = line
            for operatorID in line.operatorIDs {
                linesByOperator[operatorID, default: []].append(line)
            }
        }
        linesByOperator = linesByOperator.mapValues { rows in
            rows.sorted { lhs, rhs in
                if lhs.regionCode != rhs.regionCode { return lhs.regionCode < rhs.regionCode }
                return lhs.id < rhs.id
            }
        }
    }

    private static func indexMemberships(
        _ memberships: [StationLineMembership],
        membershipsByLine: inout [EditorCatalogLineKey: [StationLineMembership]],
        membershipsByStation: inout [StationKey: [StationLineMembership]]
    ) {
        for membership in memberships {
            let key = EditorCatalogLineKey(regionCode: membership.regionCode, lineID: membership.lineID)
            membershipsByLine[key, default: []].append(membership)
            membershipsByStation[membership.stationKey, default: []].append(membership)
        }
        membershipsByLine = membershipsByLine.mapValues { rows in
            rows.sorted { $0.sequence < $1.sequence }
        }
        membershipsByStation = membershipsByStation.mapValues { rows in
            rows.sorted { lhs, rhs in
                if lhs.lineID != rhs.lineID { return lhs.lineID < rhs.lineID }
                return lhs.sequence < rhs.sequence
            }
        }
    }
}

extension EditorCatalogBuilder {
    public static func sources(regionCode: String, package: CompactPackage) -> [EditorCatalogLineSource] {
        package.lines.map { line in
            EditorCatalogLineSource(
                regionCode: regionCode,
                lineID: line.id,
                name: line.name,
                nameNorm: line.nameNorm,
                nameRoma: line.nameRoma,
                operatorName: line.operator,
                operatorShort: line.operatorShort,
                stations: line.stations.map(EditorCatalogStationSource.init),
                lineCode: line.lineCode,
                rank: line.rank
            )
        }
    }
}

private struct EditorCatalogLineKey: Hashable {
    var regionCode: String
    var lineID: String
}

private enum EditorCatalogMatch {
    /// NFKC first, as the import matchers do, so full-width input finds its station.
    static func fold(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCompatibilityMapping
            .folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
    }
}

private enum EditorCatalogIdentity {
    // OperatorID is `regionCode + "|" + officialOperatorName` after trimming ends
    // and collapsing internal whitespace to one space. The same region and official
    // name are one operator. A nil or blank operator does not join other lines:
    // its id is `regionCode + "|__line__|" + lineID`.
    static func collapseWhitespace(_ raw: String) -> String {
        raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func synthesizedOperatorID(regionCode: String, officialName: String) -> String {
        regionCode + "|" + officialName
    }

    static func unnamedOperatorID(regionCode: String, lineID: String) -> String {
        regionCode + "|__line__|" + lineID
    }

    static func lineAliases(_ line: EditorCatalogLineSource) -> [String] {
        var aliases: Set<String> = []
        for candidate in [line.nameNorm, line.nameRoma] {
            guard let candidate else { continue }
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || candidate == line.name { continue }
            aliases.insert(candidate)
        }
        return aliases.sorted()
    }

    static func present(_ value: String?) -> String? {
        guard let value else { return nil }
        if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
        return value
    }
}

private struct EditorCatalogRedirects {
    fileprivate struct NameKey: Hashable {
        var regionCode: String
        var normalizedName: String
    }

    var issues: [EditorCatalogIssue]
    var applied: [NameKey: String]
    var cyclic: Set<NameKey>

    static func resolve(_ redirects: [OperatorRedirect]) -> EditorCatalogRedirects {
        var first: [NameKey: OperatorRedirect] = [:]
        var order: [NameKey] = []
        for redirect in redirects {
            let key = NameKey(
                regionCode: redirect.regionCode,
                normalizedName: EditorCatalogIdentity.collapseWhitespace(redirect.fromOfficialName)
            )
            if first[key] == nil {
                first[key] = redirect
                order.append(key)
            }
        }

        var ownerOfSynthesizedID: [String: NameKey] = [:]
        for key in order {
            let synthesized = EditorCatalogIdentity.synthesizedOperatorID(
                regionCode: key.regionCode, officialName: key.normalizedName)
            if ownerOfSynthesizedID[synthesized] == nil {
                ownerOfSynthesizedID[synthesized] = key
            }
        }

        var issues: [EditorCatalogIssue] = []
        var cyclic: Set<NameKey> = []
        var applied: [NameKey: String] = [:]
        for key in order {
            guard let redirect = first[key] else { continue }
            var stack: Set<NameKey> = []
            if chainTerminates(key, redirects: first, ownerOfSynthesizedID: ownerOfSynthesizedID, stack: &stack) {
                applied[key] = redirect.operatorID
            } else {
                cyclic.insert(key)
                issues.append(.redirectCycle(
                    regionCode: redirect.regionCode, fromOfficialName: redirect.fromOfficialName))
            }
        }
        return EditorCatalogRedirects(issues: issues, applied: applied, cyclic: cyclic)
    }

    func operatorID(for line: EditorCatalogLineSource) -> String {
        let official = EditorCatalogIdentity.collapseWhitespace(line.operatorName ?? "")
        if official.isEmpty {
            return EditorCatalogIdentity.unnamedOperatorID(regionCode: line.regionCode, lineID: line.lineID)
        }
        let key = NameKey(regionCode: line.regionCode, normalizedName: official)
        if let redirected = applied[key], !cyclic.contains(key) {
            return redirected
        }
        return EditorCatalogIdentity.synthesizedOperatorID(regionCode: line.regionCode, officialName: official)
    }

    private static func chainTerminates(
        _ key: NameKey,
        redirects: [NameKey: OperatorRedirect],
        ownerOfSynthesizedID: [String: NameKey],
        stack: inout Set<NameKey>
    ) -> Bool {
        guard let redirect = redirects[key] else { return true }
        if stack.contains(key) { return false }
        guard let next = ownerOfSynthesizedID[redirect.operatorID] else { return true }
        stack.insert(key)
        let terminated = chainTerminates(
            next, redirects: redirects, ownerOfSynthesizedID: ownerOfSynthesizedID, stack: &stack)
        stack.remove(key)
        return terminated
    }
}

private struct EditorCatalogOperatorAcc {
    var id: String
    var regionCode: String
    var name: String
    var shortName: String?
    var aliases: Set<String> = []

    mutating func absorb(officialName: String, operatorShort: String?) {
        if name.isEmpty, !officialName.isEmpty {
            name = officialName
        } else if !officialName.isEmpty, officialName != name {
            aliases.insert(officialName)
        }
        guard let short = EditorCatalogIdentity.present(operatorShort) else { return }
        let collapsed = EditorCatalogIdentity.collapseWhitespace(short)
        if collapsed.isEmpty || collapsed == name || collapsed == officialName { return }
        aliases.insert(collapsed)
        if shortName == nil { shortName = collapsed }
    }

    var `operator`: CatalogOperator {
        CatalogOperator(
            id: id, regionCode: regionCode, name: name, shortName: shortName, aliases: aliases.sorted())
    }
}

private struct EditorCatalogStationAcc {
    var name: String
    var aliases: Set<String> = []
    var longitude: Double
    var latitude: Double
    var lineID: String
    var sequence: Int

    mutating func absorb(_ station: EditorCatalogStationSource, lineID: String, sequence: Int) {
        if (lineID, sequence) < (self.lineID, self.sequence) {
            name = station.name
            longitude = station.longitude
            latitude = station.latitude
            self.lineID = lineID
            self.sequence = sequence
        }
        if let roma = EditorCatalogIdentity.present(station.nameRoma) {
            aliases.insert(roma)
        }
    }

    func station(_ key: StationKey) -> CatalogStation {
        CatalogStation(
            key: key,
            name: name,
            aliases: aliases.filter { $0 != name }.sorted(),
            longitude: longitude,
            latitude: latitude
        )
    }
}

// MARK: - Station search

/// Which station populations a query may return. Retired hits also require a ride date.
public struct StationSearchEligibility: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let current = StationSearchEligibility(rawValue: 1 << 0)
    public static let retired = StationSearchEligibility(rawValue: 1 << 1)
}

/// One station query. Hits are station identities, never rows merged by display name.
public struct StationSearchQuery: Hashable, Sendable {
    public var regionCode: String
    public var needle: String
    public var rideDate: String?
    public var eligibility: StationSearchEligibility
    public var lineIDs: Set<String>
    public var companyName: String?
    /// Ranking signals handed to the shared engine's `SearchContext`.
    public var recentPicks: [SearchEntityID] = []
    public var rideCounts: [SearchEntityID: Int] = [:]
    public var visibleRegion: SearchMapRect?
    /// Applied only when `needle` is non-empty. An empty needle is the line browser.
    public var sectionLimit: Int
    public var rowLimit: Int
    public var suggestionLimit: Int

    public init(
        regionCode: String,
        needle: String = "",
        rideDate: String? = nil,
        eligibility: StationSearchEligibility = .current,
        lineIDs: Set<String> = [],
        companyName: String? = nil,
        sectionLimit: Int = 60,
        rowLimit: Int = 400,
        suggestionLimit: Int = 6
    ) {
        self.regionCode = regionCode
        self.needle = needle
        self.rideDate = rideDate
        self.eligibility = eligibility
        self.lineIDs = lineIDs
        self.companyName = companyName
        self.sectionLimit = sectionLimit
        self.rowLimit = rowLimit
        self.suggestionLimit = suggestionLimit
    }
}

public struct StationSearchHit: Hashable, Sendable, Identifiable {
    public enum Subject: Hashable, Sendable {
        /// `lineID` is the line section this row belongs to. Suggestions leave it nil.
        case current(StationKey, lineID: String?)
        case retired(String)
    }

    public var subject: Subject
    /// 0 exact folded field, 1 prefix, 2 other match, 3 included because the line matched.
    public var rank: Int
    /// Set when the source code is exactly one registry company station.
    public var stationID: String?
    /// Set when that station belongs to a registry complex. Suggestions group on it.
    public var complexID: String?
    /// §11.5 small text for a grouped complex. Line rows leave this nil.
    public var qualifier: String?
    /// Company stations represented by a grouped suggestion. A line row carries one.
    public var stationIDs: [String]

    public var id: String {
        switch subject {
        case .current(let key, let lineID):
            return "\(key.regionCode)|\(key.sourceCode)|\(lineID ?? "")"
        case .retired(let id):
            return "retired|\(id)"
        }
    }

    public init(
        subject: Subject, rank: Int, stationID: String? = nil, complexID: String? = nil,
        qualifier: String? = nil, stationIDs: [String] = []
    ) {
        self.subject = subject
        self.rank = rank
        self.stationID = stationID
        self.complexID = complexID
        self.qualifier = qualifier
        self.stationIDs = stationIDs
    }
}

public struct StationSearchLine: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var header: String
    public var operatorID: String
    public var operatorName: String
    public var hits: [StationSearchHit]

    public init(
        id: String, name: String, header: String, operatorID: String, operatorName: String,
        hits: [StationSearchHit]
    ) {
        self.id = id
        self.name = name
        self.header = header
        self.operatorID = operatorID
        self.operatorName = operatorName
        self.hits = hits
    }
}

public struct StationSearchResult: Hashable, Sendable {
    public var lines: [StationSearchLine]
    public var retired: [StationSearchHit]
    /// Best rank per current `StationKey`. Two stations that share a display name stay two hits.
    public var suggestions: [StationSearchHit]
    /// The shared engine's answer for the same text: parsed/suggested filters,
    /// did-you-mean, match reasons and highlights. Nil for the line browser.
    public var response: SearchResponse?

    public init(
        lines: [StationSearchLine] = [], retired: [StationSearchHit] = [], suggestions: [StationSearchHit] = [],
        response: SearchResponse? = nil
    ) {
        self.lines = lines
        self.retired = retired
        self.suggestions = suggestions
        self.response = response
    }
}

/// Line sections for one catalog region, ranked by the shared `SearchIndex`
/// (normalization, romaji, typos, keyword filters). Pickers only present hits.
public struct StationSearchIndex: Sendable {
    public let regionCode: String
    /// The shared search engine index over the same region.
    public let engine: SearchIndex
    private let lines: [IndexedLine]
    private let lineIDsByLabel: [String: Set<String>]

    fileprivate init(regionCode: String, engine: SearchIndex, lines: [IndexedLine]) {
        self.regionCode = regionCode
        self.engine = engine
        self.lines = lines
        var labels: [String: Set<String>] = [:]
        for line in lines {
            for label in [line.name] + line.aliases {
                labels[label.lowercased(), default: []].insert(line.id)
            }
        }
        lineIDsByLabel = labels
    }

    /// Engine match kind → the picker's 0 exact / 1 prefix / 2 other / 3 via its line.
    private static func rank(_ kind: SearchMatchKind) -> Int {
        switch kind {
        case .exact: 0
        case .prefix: 1
        case .substring, .fuzzy: 2
        default: 3
        }
    }

    public func search(_ query: StationSearchQuery, retired retiredStations: [RetiredStation] = []) -> StationSearchResult {
        let needle = query.needle.trimmingCharacters(in: .whitespacesAndNewlines)
        let browsing = needle.isEmpty
        var stationRanks: [String: (rank: Int, score: Double)] = [:]
        var matchedLines: Set<String> = []
        var response: SearchResponse?
        // An empty box asks the engine for its suggestions: recent picks, the
        // most ridden stations, the visible map, then the busiest hubs.
        let answer = engine.query(
            needle, scope: browsing ? .stations : [.stations, .lines],
            context: SearchContext(
                regionCode: regionCode, recentPicks: query.recentPicks, rideCounts: query.rideCounts,
                visibleRegion: query.visibleRegion, lineIDs: query.lineIDs,
                limit: browsing ? max(12, query.suggestionLimit * 3) : 100_000))
        response = browsing ? nil : answer
        // A matching station can belong to many rows. Keep the line qualifier
        // on expansion back to memberships instead of leaking every other row.
        var namedRows = Set(answer.parsed.applied.filter { $0.entity.kind == .line }.map(\.entity.id))
        var ranked = answer.results
        let tokens = needle.split(whereSeparator: \.isWhitespace).map(String.init)
        if (2...6).contains(tokens.count) {
            // An exact station on an explicitly named line takes precedence
            // over a company keyword (e.g. 山陽新幹線 広島). Keep the original
            // words in the picker even when the user submits the query.
            labels: for count in stride(from: tokens.count - 1, through: 1, by: -1) {
                for prefix in [true, false] {
                    let label = (prefix ? tokens.prefix(count) : tokens.suffix(count)).joined(separator: " ")
                    guard let candidates = lineIDsByLabel[label.lowercased()] else { continue }
                    let residual = (prefix ? tokens.dropFirst(count) : tokens.dropLast(count)).joined(separator: " ")
                    let stationLabel = residual.lowercased()
                    let exact = lines.lazy.filter { candidates.contains($0.id) }
                        .flatMap { $0.stations }.filter { $0.name.lowercased() == stationLabel }
                    for station in exact { stationRanks[station.key.sourceCode] = (0, 1) }
                    if !stationRanks.isEmpty {
                        namedRows = candidates
                        ranked = []
                        response?.parsed = SearchParsedQuery(residualText: needle)
                        response?.corrections = []
                        response?.completion = nil
                        break labels
                    }
                    guard namedRows.isEmpty else { continue }
                    let hits = engine.query(residual, scope: .stations,
                        context: SearchContext(regionCode: regionCode, lineIDs: candidates, limit: 256)).results
                    guard !hits.isEmpty else { continue }
                    namedRows = candidates
                    ranked = hits
                    break labels
                }
            }
        }
        for result in ranked {
            switch result.entity.kind {
            case .station:
                let rank = Self.rank(result.match.kind)
                if let existing = stationRanks[result.entity.id], existing.rank <= rank { continue }
                stationRanks[result.entity.id] = (rank, result.score)
            case .line where result.match.kind != .fuzzy:
                matchedLines.insert(result.entity.id)
            default: break
            }
        }
        if Task.isCancelled { return StationSearchResult(response: response) }
        let company = query.companyName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let identity = (company?.isEmpty == false)
            ? RegistryIdentityCache.identity(forRegion: regionCode) : nil
        let companyIDs = company.flatMap { name -> Set<String>? in
            guard !name.isEmpty else { return nil }
            guard let identity else { return [] }
            return Set(identity.operatorIDs(forCatalogName: name))
        }
        var sections: [StationSearchLine] = []
        var suggestionPool: [(hit: StationSearchHit, name: String, code: String, score: Double)] = []
        var seenSuggestion: Set<StationKey> = []
        // Hit quality must precede the display budget. Catalog traversal
        // order otherwise lets fuzzy hits hide exact names on later lines.
        func better(_ lhs: StationSearchHit, _ rhs: StationSearchHit) -> Bool {
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            guard case .current(let a, _) = lhs.subject, case .current(let b, _) = rhs.subject else { return false }
            return (stationRanks[a.sourceCode]?.score ?? 0) > (stationRanks[b.sourceCode]?.score ?? 0)
        }

        if query.eligibility.contains(.current) {
            for line in lines {
                if Task.isCancelled { break }
                if !query.lineIDs.isEmpty && !query.lineIDs.contains(line.id) { continue }
                if !namedRows.isEmpty && !namedRows.contains(line.id) { continue }
                if let companyIDs {
                    guard let identity, !companyIDs.isEmpty else { continue }
                    let lineIDs = Set(line.operatorNames.flatMap { identity.operatorIDs(forCatalogName: $0) })
                    if lineIDs.isDisjoint(with: companyIDs) { continue }
                }
                let lineMatched = !browsing && matchedLines.contains(line.id) && (namedRows.isEmpty || stationRanks.isEmpty)
                var hits: [StationSearchHit] = []
                for station in line.stations {
                    let engineRank = stationRanks[station.key.sourceCode]
                    let stationRank = browsing ? 0 : engineRank?.rank
                    guard browsing || lineMatched || stationRank != nil else { continue }
                    let rank = stationRank ?? 3
                    let ids = station.stationID.map { [$0] } ?? []
                    hits.append(StationSearchHit(
                        subject: .current(station.key, lineID: line.id), rank: rank,
                        stationID: station.stationID, complexID: station.complexID,
                        stationIDs: ids))
                    if let engineRank, seenSuggestion.insert(station.key).inserted {
                        suggestionPool.append((
                            StationSearchHit(
                                subject: .current(station.key, lineID: nil), rank: engineRank.rank,
                                stationID: station.stationID, complexID: station.complexID,
                                qualifier: station.qualifier, stationIDs: ids),
                            station.name,
                            station.key.sourceCode,
                            engineRank.score))
                    }
                }
                guard !hits.isEmpty else { continue }
                // A line-only search is also a route browser. Ties keep
                // the published order of stations along that line.
                if !browsing { hits.sort(by: better) }
                sections.append(StationSearchLine(
                    id: line.id, name: line.name, header: line.header, operatorID: line.operatorID,
                    operatorName: line.operatorName, hits: hits))
            }
        }
        if !browsing {
            sections.sort { a, b in
                guard let left = a.hits.first, let right = b.hits.first else { return false }
                return better(left, right)
            }
            var remaining = max(0, query.rowLimit)
            sections = sections.prefix(max(0, query.sectionLimit)).compactMap { group in
                guard remaining > 0 else { return nil }
                var capped = group
                if capped.hits.count > remaining { capped.hits = Array(capped.hits.prefix(remaining)) }
                remaining -= capped.hits.count
                return capped
            }
        }

        let grouped = Self.groupSuggestions(suggestionPool, idsByComplex: Self.stationIDsByComplex(lines))
        let suggestions = grouped.sorted { lhs, rhs in
            if lhs.hit.rank != rhs.hit.rank { return lhs.hit.rank < rhs.hit.rank }
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            let order = lhs.name.localizedStandardCompare(rhs.name)
            if order != .orderedSame { return order == .orderedAscending }
            return lhs.code < rhs.code
        }.prefix(max(0, query.suggestionLimit)).map(\.hit)

        let retiredHits = query.eligibility.contains(.retired)
            ? Self.retiredHits(
                eligibleRetired(retiredStations, rideDate: query.rideDate, lineIDs: query.lineIDs),
                query: SearchTextQuery(needle), browsing: browsing)
            : []
        return StationSearchResult(
            lines: sections, retired: retiredHits, suggestions: Array(suggestions), response: response)
    }

    /// Retired stations open on `rideDate`. An empty or non-ISO date yields nothing.
    /// Selected lines restrict by catalog line name; an empty name match keeps the open set,
    /// because overlay spellings do not always equal the catalog.
    public func eligibleRetired(
        _ stations: [RetiredStation], rideDate: String?, lineIDs: Set<String>
    ) -> [RetiredStation] {
        let open = RailHistoryStations.open(stations, on: rideDate)
        guard !open.isEmpty, !lineIDs.isEmpty else { return open }
        let allowed = Set(lines.filter { lineIDs.contains($0.id) }.flatMap { [$0.name] + $0.aliases })
        let filtered = open.filter { allowed.contains($0.lineName) }
        return filtered.isEmpty ? open : filtered
    }

    private static func retiredHits(
        _ stations: [RetiredStation], query: SearchTextQuery, browsing: Bool
    ) -> [StationSearchHit] {
        stations.compactMap { station in
            let rank = browsing ? 0 : query.match(station.name).map { Self.rank($0.kind) }
            guard let rank else { return nil }
            return StationSearchHit(subject: .retired(station.id), rank: rank)
        }
    }

    /// Every company station of a complex, including ones this query did not spell.
    /// A reading of one member still names the whole complex.
    private static func stationIDsByComplex(_ lines: [IndexedLine]) -> [String: [String]] {
        var sets: [String: Set<String>] = [:]
        for line in lines {
            for station in line.stations {
                guard let complex = station.complexID, let id = station.stationID else { continue }
                sets[complex, default: []].insert(id)
            }
        }
        return sets.mapValues { $0.sorted() }
    }

    /// One suggestion per registry complex. Stations with no complex stay separate,
    /// so two catalog rows that share a display name remain two hits.
    private static func groupSuggestions(
        _ pool: [(hit: StationSearchHit, name: String, code: String, score: Double)],
        idsByComplex: [String: [String]]
    ) -> [(hit: StationSearchHit, name: String, code: String, score: Double)] {
        var order: [String] = []
        var buckets: [String: [(hit: StationSearchHit, name: String, code: String, score: Double)]] = [:]
        for item in pool {
            let key = item.hit.complexID ?? "station:\(item.code)"
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(item)
        }
        return order.compactMap { key in
            guard var items = buckets[key] else { return nil }
            items.sort { lhs, rhs in
                if lhs.hit.rank != rhs.hit.rank { return lhs.hit.rank < rhs.hit.rank }
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                let order = lhs.name.localizedStandardCompare(rhs.name)
                if order != .orderedSame { return order == .orderedAscending }
                return lhs.code < rhs.code
            }
            guard let best = items.first else { return nil }
            let matched = Array(Set(items.flatMap(\.hit.stationIDs))).sorted()
            var hit = best.hit
            if let complex = best.hit.complexID, let all = idsByComplex[complex], !all.isEmpty {
                hit.stationIDs = all
            } else {
                hit.stationIDs = matched
            }
            hit.stationID = hit.stationIDs.count == 1 ? hit.stationIDs[0] : nil
            hit.qualifier = items.compactMap(\.hit.qualifier).first { !$0.isEmpty }
            return (hit, best.name, best.code, best.score)
        }
    }

    fileprivate struct IndexedStation: Sendable {
        var key: StationKey
        var name: String
        var stationID: String?
        var complexID: String?
        var qualifier: String?
    }

    fileprivate struct IndexedLine: Sendable {
        var id: String
        var name: String
        var aliases: [String]
        var operatorID: String
        var operatorName: String
        var operatorNames: [String]
        var header: String
        var stations: [IndexedStation]
    }
}

extension EditorCatalog {
    /// Build the region index once, then query it. The index does not merge stations by name
    /// unless a registry complex says they are the same place.
    ///
    /// `extraNames` adds readings and other language spellings keyed by source code.
    public func stationSearchIndex(
        regionCode: String, extraNames: [String: [String]] = [:]
    ) -> StationSearchIndex {
        stationSearchIndex(
            regionCode: regionCode,
            engine: SearchIndexBuilder.catalog(self, regionCode: regionCode, extraNames: extraNames))
    }

    /// The same picker index over an engine index built (and shared) elsewhere.
    public func stationSearchIndex(regionCode: String, engine: SearchIndex) -> StationSearchIndex {
        let identity = RegistryIdentityCache.identity(forRegion: regionCode)
        let registryReady = identity.map { !$0.bundle.stations.isEmpty } ?? false
        let operatorsByID = self.operatorsByID(in: regionCode)
        var indexed: [StationSearchIndex.IndexedLine] = []
        for line in lines(in: regionCode) {
            let lineOperators = line.operatorIDs.compactMap { operatorsByID[$0] }
            let operatorNames = lineOperators.map(\.name).filter { !$0.isEmpty }
            let header = operatorNames.isEmpty
                ? line.name
                : operatorNames.joined(separator: " / ") + " · " + line.name
            var seen: Set<String> = []
            var stations: [StationSearchIndex.IndexedStation] = []
            for member in memberships(lineID: line.id, regionCode: regionCode) {
                guard seen.insert(member.stationKey.sourceCode).inserted,
                      let station = station(member.stationKey) else { continue }
                stations.append(Self.indexedStation(station, identity: registryReady ? identity : nil))
            }
            guard !stations.isEmpty else { continue }
            let operatorID = line.operatorIDs.first ?? ""
            indexed.append(StationSearchIndex.IndexedLine(
                id: line.id,
                name: line.name,
                aliases: line.aliases.filter { !$0.isEmpty },
                operatorID: operatorID,
                operatorName: operatorNames.first ?? "",
                operatorNames: operatorNames,
                header: header,
                stations: stations))
        }
        return StationSearchIndex(regionCode: regionCode, engine: engine, lines: indexed)
    }

    private static func indexedStation(
        _ station: CatalogStation, identity: RegistryIdentity?
    ) -> StationSearchIndex.IndexedStation {
        var stationID: String?
        var complexID: String?
        var qualifier: String?
        if let identity,
           let identifier = identity.stationID(forCode: station.key.sourceCode, operator: nil),
           let record = identity.station(identifier) {
            stationID = identifier
            complexID = record.cx
            qualifier = identity.searchQualifier(complexID: record.cx)
        }
        return StationSearchIndex.IndexedStation(
            key: station.key, name: station.name,
            stationID: stationID, complexID: complexID, qualifier: qualifier)
    }

    public func searchStations(
        _ query: StationSearchQuery, retired: [RetiredStation] = []
    ) -> StationSearchResult {
        stationSearchIndex(regionCode: query.regionCode).search(query, retired: retired)
    }
}

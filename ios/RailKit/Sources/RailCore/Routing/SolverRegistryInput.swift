import Foundation

/// Where a solve reads company-station and operator identity.
///
/// The physical graph still walks source codes. These helpers only decide
/// which codes and package operator names are handed to that walk. A missing
/// lookup is the same outcome as a preload still in flight: editor features
/// report identity unavailable. Section-walk helpers may still translate a
/// stored source code. An installed lookup never falls back to a name or to
/// another company in the same complex.
public enum SolverRegistryInput {
    public static func regionCode(_ identifier: String?) -> String? {
        guard let identifier else { return nil }
        let parts = identifier.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "st" || parts[0] == "op" else { return nil }
        let region = String(parts[1])
        return region.isEmpty ? nil : region
    }

    public static func availability(region: String) -> RegistryPhase {
        RegistryIdentityLookup.phase(forRegion: region)
    }

    public static func installedIdentity(region: String) -> RegistryIdentity? {
        if case .ready(let identity) = availability(region: region) { return identity }
        return nil
    }

    /// Package names on `edge.operator`. A stored spelling converts to an
    /// operator id, then back to that record's names. Anything that does not
    /// convert is dropped.
    public static func packageOperatorNames(
        operatorIDs: [String], storedNames: [String], identity: RegistryIdentity
    ) -> [String] {
        var seen = Set<String>()
        var names: [String] = []
        func add(_ name: String) {
            let trimmed = JSString.trim(name)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { return }
            names.append(trimmed)
        }
        var identifiers: [String] = []
        var seenIDs = Set<String>()
        func addID(_ identifier: String) {
            guard identity.operator(for: identifier) != nil, seenIDs.insert(identifier).inserted else { return }
            identifiers.append(identifier)
        }
        for identifier in operatorIDs { addID(identifier) }
        for stored in storedNames {
            let trimmed = JSString.trim(stored)
            guard !trimmed.isEmpty else { continue }
            if identity.operator(for: trimmed) != nil {
                addID(trimmed)
            } else if let identifier = identity.operatorID(forExactName: trimmed) {
                addID(identifier)
            }
        }
        for identifier in identifiers {
            for name in identity.operator(for: identifier)?.names ?? [] { add(name) }
        }
        return names
    }

    public static func solveInputCodes(stops: [Stop], region: String) -> [String] {
        switch availability(region: region) {
        case .pending, .unavailable:
            return []
        case .ready(let identity):
            return solveInputCodes(stops, identity: identity)
        }
    }

    private static func solveInputCodes(_ stops: [Stop], identity: RegistryIdentity) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        for stop in stops {
            guard let identifier = stop.stationID, !identifier.isEmpty else { continue }
            for code in identity.codes(of: identifier) where seen.insert(code).inserted {
                result.append(code)
            }
        }
        return result
    }

    public static func solvableEndpointCount(stops: [Stop], region: String) -> Int {
        switch availability(region: region) {
        case .pending, .unavailable:
            return 0
        case .ready(let identity):
            return solvableEndpointCount(stops, identity: identity)
        }
    }

    private static func solvableEndpointCount(_ stops: [Stop], identity: RegistryIdentity) -> Int {
        return stops.reduce(into: 0) { count, stop in
            if let identifier = stop.stationID, !identity.codes(of: identifier).isEmpty { count += 1 }
        }
    }

    public static func persistedHopCode(
        persisted: String?, sectionCode: String?, stationID: String?, region: String
    ) -> String? {
        func nonempty(_ value: String?) -> String? {
            guard let value, !value.isEmpty else { return nil }
            return value
        }
        guard let stationID, !stationID.isEmpty else {
            return nonempty(persisted) ?? nonempty(sectionCode)
        }
        guard let identity = installedIdentity(region: region) else { return nil }
        let owned = identity.codes(of: stationID)
        guard !owned.isEmpty else { return nil }
        let ownedSet = Set(owned.map { StationCodeAliases.canonical($0) })
        if let persisted, ownedSet.contains(StationCodeAliases.canonical(persisted)) { return persisted }
        if let sectionCode, ownedSet.contains(StationCodeAliases.canonical(sectionCode)) {
            return sectionCode
        }
        return owned.first
    }

    public static func anchorStationID(
        code: String, region: String, operatorID: String?
    ) -> String? {
        installedIdentity(region: region)?.stationID(forCode: code, operator: operatorID)
    }

    public static func sameStation(_ left: String, _ right: String) -> Bool {
        if left == right { return true }
        guard let region = regionCode(left),
              let identity = installedIdentity(region: region) else { return false }
        let leftCodes = Set(identity.codes(of: left))
        guard !leftCodes.isEmpty else { return false }
        return !leftCodes.isDisjoint(with: identity.codes(of: right))
    }

    /// An absent declaration is not a disagreement. Equal names are not agreement.
    public static func markerAgrees(declared: String?, stop: Stop, region: String) -> Bool {
        guard let declared, !declared.isEmpty else { return true }
        if let identifier = stop.stationID, declared == identifier { return true }
        if let code = stop.n02StationCode, !code.isEmpty, declared == code { return true }
        if let identifier = stop.stationID,
           let identity = installedIdentity(region: region) {
            let wanted = StationCodeAliases.canonical(declared)
            if identity.codes(of: identifier).contains(where: {
                StationCodeAliases.canonical($0) == wanted
            }) {
                return true
            }
        }
        return false
    }

    /// Editors that change a section endpoint drop the cached station id.
    /// The next upgrade derives it again from the new code.
    public static func renameEndpoint(_ section: inout RouteSection, from: Bool, name: String?) {
        if from {
            if name != section.from {
                section.fromN02StationCode = nil
                section.fromStationID = nil
            }
            section.from = name
        } else {
            if name != section.to {
                section.toN02StationCode = nil
                section.toStationID = nil
            }
            section.to = name
        }
    }

    public static func assignEndpoint(
        _ section: inout RouteSection, from: Bool, name: String?, code: String?,
        regionCode: String? = nil, stationID: String? = nil
    ) {
        var resolvedName = name
        var resolvedCode = code
        var resolvedID: String?
        if let regionCode {
            if let stationID,
               let written = RegistryStationSelection.written(stationID: stationID, regionCode: regionCode) {
                resolvedID = written.stationID
                resolvedName = written.name
                resolvedCode = written.code ?? code
            } else if let code,
                      let written = RegistryStationSelection.written(sourceCode: code, regionCode: regionCode) {
                resolvedID = written.stationID
                resolvedName = written.name
                resolvedCode = written.code ?? code
            }
        }
        if from {
            section.from = resolvedName
            section.fromN02StationCode = resolvedCode
            section.fromStationID = resolvedID
        } else {
            section.to = resolvedName
            section.toN02StationCode = resolvedCode
            section.toStationID = resolvedID
        }
    }
}

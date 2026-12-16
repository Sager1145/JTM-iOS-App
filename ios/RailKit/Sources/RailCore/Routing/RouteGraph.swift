import Foundation

/// Shared temporal-validity and physical-junction value types used across RailCore & RailPresentation.
/// The legacy JSON `RouteGraph` / `RouteSolver` engine has been retired in favor of `PackTripSolver` (`TRPK v2.2`).
public enum RouteGraph {
    public struct TrackIdentity: Sendable, Hashable {
        public let operatorName: String
        public let lineName: String
        public let railwayClassCode: String
        public let level: String?
        public let trackID: String?
        public let sourceID: String?
        public let geometryDigest: String?

        public init(operatorName: String, lineName: String, railwayClassCode: String = "",
                    level: String? = nil, trackID: String? = nil,
                    sourceID: String? = nil, geometryDigest: String? = nil) {
            self.operatorName = operatorName
            self.lineName = lineName
            self.railwayClassCode = railwayClassCode
            self.level = level
            self.trackID = trackID
            self.sourceID = sourceID
            self.geometryDigest = geometryDigest
        }
    }

    public struct PhysicalJunction: Sendable, Equatable {
        public struct Endpoint: Sendable, Equatable {
            public let identity: TrackIdentity
            public let coordinate: Coordinate
            public init(identity: TrackIdentity, coordinate: Coordinate) {
                self.identity = identity
                self.coordinate = coordinate
            }
        }
        public let id: String
        public let from: Endpoint
        public let to: Endpoint
        public let evidence: [String]
        public let validFrom: String?
        public let validTo: String?
        public let kind: Kind
        public let path: [Coordinate]?
        public let source: Source?
        public let attachMeters: AttachMeters?
        public let terminus: Terminus?
        public let endJunction: EndJunction?
        public let station: String?
        public let stationCode: String?
        public let lineIDs: [String]

        public enum Kind: String, Sendable, Equatable {
            case zeroLength, shortLink, osmConnector, osmTrack
        }

        public struct Source: Sendable, Equatable {
            public let provider: String
            public let license: String
            public let ways: [Int]
            public let retrieved: String
            public let cache: String
            public init(provider: String, license: String, ways: [Int], retrieved: String, cache: String) {
                self.provider = provider
                self.license = license
                self.ways = ways
                self.retrieved = retrieved
                self.cache = cache
            }
        }

        public struct AttachMeters: Sendable, Equatable {
            public let from: Double
            public let to: Double
            public init(from: Double, to: Double) {
                self.from = from
                self.to = to
            }
        }

        public struct Terminus: Sendable, Equatable {
            public enum End: String, Sendable, Equatable { case to }
            public let end: End
            public let station: String
            public let stationCode: String
            public let coordinate: Coordinate
            public init(end: End, station: String, stationCode: String, coordinate: Coordinate) {
                self.end = end
                self.station = station
                self.stationCode = stationCode
                self.coordinate = coordinate
            }
        }

        public struct EndJunction: Sendable, Equatable {
            public enum End: String, Sendable, Equatable { case to, from }
            public let end: End
            public let identity: TrackIdentity
            public let coordinate: Coordinate
            public init(end: End, identity: TrackIdentity, coordinate: Coordinate) {
                self.end = end
                self.identity = identity
                self.coordinate = coordinate
            }
        }

        public static let maximumReviewedLinkMeters: Double = 30
        public static let maximumOSMAttachMeters: Double = 50
        public static let maximumOSMTotalMeters: Double = 1_500
        public static let maximumTerminusMeters: Double = 300
        public static let maximumOSMPathStepMeters: Double = 2_000

        public static func hasSameTrainEvidence(_ evidence: [String]) -> Bool {
            evidence.contains { item in
                let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return false }
                let lower = trimmed.lowercased()
                if lower.contains("openstreetmap.org") { return false }
                if lower.hasPrefix("way "), lower.dropFirst(4).allSatisfy(\.isNumber) { return false }
                return true
            }
        }

        public init(id: String, from: Endpoint, to: Endpoint, evidence: [String],
                    validFrom: String? = nil, validTo: String? = nil, kind: Kind = .zeroLength,
                    path: [Coordinate]? = nil, source: Source? = nil,
                    attachMeters: AttachMeters? = nil, terminus: Terminus? = nil,
                    endJunction: EndJunction? = nil,
                    station: String? = nil, stationCode: String? = nil, lineIDs: [String] = []) {
            self.kind = kind
            self.id = id
            self.from = from
            self.to = to
            self.evidence = evidence
            self.validFrom = validFrom
            self.validTo = validTo
            self.path = path
            self.source = source
            self.attachMeters = attachMeters
            self.terminus = terminus
            self.endJunction = endJunction
            self.station = station
            self.stationCode = stationCode
            self.lineIDs = lineIDs
        }
    }

    public enum RailValidity {
        public static func isValid(validFrom: String?, validTo: String?, on rideDate: String?) -> Bool {
            if (validFrom?.isEmpty ?? true) && (validTo?.isEmpty ?? true) { return true }
            return isValid(
                validFrom: validFrom, validTo: validTo,
                onPlainDay: rideDate.flatMap { RouteGraph.isPlainISODay($0) ? $0 : nil })
        }

        static func isValid(validFrom: String?, validTo: String?, onPlainDay plainDay: String?) -> Bool {
            let from = validFrom.flatMap { $0.isEmpty ? nil : $0 }
            let to = validTo.flatMap { $0.isEmpty ? nil : $0 }
            if from == nil && to == nil { return true }
            guard let date = plainDay else { return to == nil }
            if let from, from > date { return false }
            if let to, date >= to { return false }
            return true
        }
    }

    public enum TemporalKind: String, Sendable, Equatable, Codable {
        case current
        case historical
        case relocatedOld
        case relocatedNew

        var specificity: Int {
            switch self {
            case .relocatedOld: 3
            case .relocatedNew: 2
            case .historical: 1
            case .current: 0
            }
        }

        public static func shouldCanonicalizeDisplayNetwork(_ kind: TemporalKind) -> Bool {
            kind == .current
        }
    }

    static func isPlainISODay(_ value: String) -> Bool {
        let scalars = Array(value.unicodeScalars)
        guard scalars.count == 10, scalars[4] == "-", scalars[7] == "-" else { return false }
        for index in [0, 1, 2, 3, 5, 6, 8, 9] where !(scalars[index].value >= 48 && scalars[index].value <= 57) {
            return false
        }
        return true
    }

    static func orderedUnique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }

    public struct SectionProperties: Sendable, Equatable {
        public var lineName: String
        public var `operator`: String
        public var institutionTypeCode: String
        public var railwayClassCode: String
        public var level: String?
        public var trackID: String?
        public var sourceID: String?
        public var lineID: String?
        public var validFrom: String?
        public var validTo: String?
        public var historyId: String?
        public var temporalKind: TemporalKind

        public var trackIdentity: TrackIdentity {
            .init(operatorName: `operator`, lineName: lineName, railwayClassCode: railwayClassCode, level: level, trackID: trackID, sourceID: sourceID)
        }

        public init(
            lineName: String = "", operator: String = "",
            institutionTypeCode: String = "", railwayClassCode: String = "",
            validFrom: String? = nil, validTo: String? = nil,
            historyId: String? = nil, temporalKind: TemporalKind = .current,
            level: String? = nil, trackID: String? = nil, sourceID: String? = nil, lineID: String? = nil
        ) {
            self.lineName = lineName
            self.operator = `operator`
            self.institutionTypeCode = institutionTypeCode
            self.railwayClassCode = railwayClassCode
            self.level = level
            self.trackID = trackID
            self.sourceID = sourceID
            self.lineID = lineID
            self.validFrom = validFrom
            self.validTo = validTo
            self.historyId = historyId
            self.temporalKind = temporalKind
        }
    }

    public struct SectionFeature: Sendable {
        public var properties: SectionProperties
        public var lines: [[Coordinate]]
        public var geometryType: String
        public var sourceNodeIDs: [[String]]?

        static func validSourceNodeIDs(_ ids: [[String]], lines: [[Coordinate]]) -> Bool {
            ids.count == lines.count && zip(ids, lines).allSatisfy { ids, line in
                ids.count == line.count && ids.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            }
        }

        public init(
            properties: SectionProperties, lines: [[Coordinate]],
            geometryType: String = "LineString", sourceNodeIDs: [[String]]? = nil
        ) {
            precondition(sourceNodeIDs.map { Self.validSourceNodeIDs($0, lines: lines) } ?? true,
                         "source_node_ids must contain one nonempty string ID per section vertex")
            self.sourceNodeIDs = sourceNodeIDs
            self.properties = properties
            self.lines = lines
            self.geometryType = geometryType
        }
    }
}

extension RouteGraph.SectionFeature: Decodable {
    private enum CodingKeys: String, CodingKey { case properties, geometry }

    private struct Properties: Decodable {
        let lineName: String?
        let `operator`: String?
        let institutionTypeCode: String?
        let railwayClassCode: String?
        let validFrom: String?
        let validTo: String?
        let historyId: String?
        let level: String?
        let trackID: String?
        let sourceID: String?
        let lineID: String?
        let sourceNodeIDs: [[String]]?

        private enum CodingKeys: String, CodingKey {
            case n02_001 = "N02_001"
            case n02_002 = "N02_002"
            case n02_003 = "N02_003"
            case n02_004 = "N02_004"
            case line_name, `operator`, institution_type_code, railway_class_code
            case valid_from, valid_to, history_id
            case service_validity, infrastructure_validity
            case level, track_id, source_id, line_id, source_node_ids
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func orFallback(_ primary: CodingKeys, _ secondary: CodingKeys) throws -> String? {
                let value = try c.decodeIfPresent(String.self, forKey: primary)
                if let value, !value.isEmpty { return value }
                return try c.decodeIfPresent(String.self, forKey: secondary)
            }
            func identityValue(_ key: CodingKeys) throws -> String? {
                guard c.contains(key), !(try c.decodeNil(forKey: key)) else { return nil }
                if let text = try? c.decode(String.self, forKey: key) { return text }
                return JSNumber.string(try c.decode(Double.self, forKey: key))
            }
            level = try identityValue(.level)
            trackID = try identityValue(.track_id)
            sourceID = try identityValue(.source_id)
            lineID = try c.decodeIfPresent(String.self, forKey: .line_id)
            sourceNodeIDs = c.contains(.source_node_ids) ? try c.decode([[String]].self, forKey: .source_node_ids) : nil
            railwayClassCode = try orFallback(.n02_001, .railway_class_code)
            institutionTypeCode = try orFallback(.n02_002, .institution_type_code)
            lineName = try orFallback(.n02_003, .line_name)
            `operator` = try orFallback(.n02_004, .operator)
            let legacyFrom = try c.decodeIfPresent(String.self, forKey: .valid_from)
            let legacyTo = try c.decodeIfPresent(String.self, forKey: .valid_to)
            let service = try c.decodeIfPresent([String?].self, forKey: .service_validity)
            let infrastructure = try c.decodeIfPresent([String?].self, forKey: .infrastructure_validity)
            let resolved = RailServiceValidity.bounds(
                service: service, infrastructure: infrastructure,
                validFrom: legacyFrom, validTo: legacyTo,
                hasLegacy: c.contains(.valid_from) || c.contains(.valid_to))
            validFrom = resolved.0
            validTo = resolved.1
            let rawHistoryID = try c.decodeIfPresent(String.self, forKey: .history_id)
            let trimmedHistoryID = rawHistoryID?.trimmingCharacters(in: .whitespacesAndNewlines)
            historyId = (trimmedHistoryID?.isEmpty == false) ? trimmedHistoryID : nil
        }
    }

    private struct Geometry: Decodable {
        let type: String
        let lines: [[Coordinate]]

        private enum CodingKeys: String, CodingKey { case type, coordinates }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            type = try c.decode(String.self, forKey: .type)
            switch type {
            case "LineString":
                lines = [try c.decode([[Double]].self, forKey: .coordinates)
                    .compactMap(Coordinate.init(pair:))]
            case "MultiLineString":
                lines = try c.decode([[[Double]]].self, forKey: .coordinates)
                    .map { $0.compactMap(Coordinate.init(pair:)) }
            case "Point":
                lines = [[Coordinate(pair: try c.decode([Double].self, forKey: .coordinates))]
                    .compactMap { $0 }]
            default:
                lines = []
            }
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let properties = try c.decodeIfPresent(Properties.self, forKey: .properties)
        func nonEmpty(_ value: String?) -> String { (value?.isEmpty == false) ? value! : "" }
        let geometry = try c.decodeIfPresent(Geometry.self, forKey: .geometry)
        if let ids = properties?.sourceNodeIDs,
           !Self.validSourceNodeIDs(ids, lines: geometry?.lines ?? []) {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                debugDescription: "source_node_ids must contain one nonempty string ID per section vertex"))
        }
        self.init(
            properties: RouteGraph.SectionProperties(
                lineName: nonEmpty(properties?.lineName),
                operator: nonEmpty(properties?.operator),
                institutionTypeCode: nonEmpty(properties?.institutionTypeCode),
                railwayClassCode: nonEmpty(properties?.railwayClassCode),
                validFrom: properties?.validFrom,
                validTo: properties?.validTo,
                historyId: properties?.historyId, level: properties?.level,
                trackID: properties?.trackID, sourceID: properties?.sourceID, lineID: properties?.lineID),
            lines: geometry?.lines ?? [], geometryType: geometry?.type ?? "", sourceNodeIDs: properties?.sourceNodeIDs)
    }
}

import Foundation

/// One station endpoint identity (`code`, optional company `stationID`, optional node candidates).
public struct StationRef: Hashable, Sendable {
    public var code: String
    public var stationID: String?
    public var nodeCandidateKeys: [String]

    public init(code: String, stationID: String? = nil, nodeCandidateKeys: [String] = []) {
        self.code = code
        self.stationID = stationID
        self.nodeCandidateKeys = nodeCandidateKeys
    }

    public func matches(_ other: StationRef) -> Bool {
        code == other.code
            && (stationID == nil || other.stationID == nil || stationID == other.stationID)
    }
}

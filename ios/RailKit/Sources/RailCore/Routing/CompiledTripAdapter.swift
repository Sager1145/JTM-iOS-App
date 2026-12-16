import Foundation

/// The pack-side tables `PackTripSolver` joins against: interval codes to
/// section chains, station codes to pack ordinals, platform offsets along a
/// slot, section lengths and bounds, station fallback points, and era slots
/// for historical geometry.
public protocol CompiledTripPackTables {
    func sectionChain(intervalCode: String) -> [SectionChainPiece]
    func sectionLengthCm(slot: Int32) -> Int32
    func sectionBounds(slot: Int32) -> (minX: Double, minY: Double, maxX: Double, maxY: Double)
    func platformOffset(stationOrd: Int32, slot: Int32, line: Int32) -> Int32?
    func stationOrd(region: String, n02Code: String) -> Int32?
    func stationFallbackMP(ord: Int32, date: String?, lineName: String?) -> (x: Double, y: Double)?
    func n02LineInt(lineID: String) -> Int32
    func eraSlot(historyIDs: [String]) -> Int32?
}

/// Why one train produced no compiled trip. Diagnostics never enter compiled records.
public struct CompiledTripDiagnostic: Equatable, Sendable, Codable {
    public var trainID: String
    public var reason: String

    public init(trainID: String, reason: String) {
        self.trainID = trainID; self.reason = reason
    }
}

/// The outcome of compiling one train: exactly one trip or one diagnostic.
public enum CompiledTripOutcome: Equatable, Sendable, Codable {
    case trip(CompiledTrip)
    case diagnostic(CompiledTripDiagnostic)
}

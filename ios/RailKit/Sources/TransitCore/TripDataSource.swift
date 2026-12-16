import Foundation

/// Only the journey records differ between a mapped pack and on-device
/// compilation. Both use the same region's immutable geometry tables.
public protocol TripDataSource {
    var tables: TripPack { get }
    var trips: UnsafeBufferPointer<TripPack.Trip> { get }
    /// Whole refs table; `Stop.legInRef`/`legOutRef` index it directly.
    var refs: UnsafeBufferPointer<TripPack.Ref> { get }
    func refs(of t: TripPack.Trip) -> UnsafeBufferPointer<TripPack.Ref>
    func stops(of t: TripPack.Trip) -> UnsafeBufferPointer<TripPack.Stop>
    func passes(of t: TripPack.Trip) -> UnsafeBufferPointer<TripPack.Pass>
    func gaps(of t: TripPack.Trip) -> UnsafeBufferPointer<TripPack.Gap>
}

extension TripPack: TripDataSource {
    public var tables: TripPack { self }
}

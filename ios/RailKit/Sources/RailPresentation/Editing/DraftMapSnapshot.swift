import Foundation
import RailCore

public struct DraftStopPin: Hashable, Sendable, Identifiable {
    public var occurrenceID: UUID
    public var name: String
    public var stopType: String
    /// Already-formatted clock text, or empty when unknown.
    public var timeText: String
    public var dayOffset: Int
    public var latitude: Double?
    public var longitude: Double?
    public var id: UUID { occurrenceID }

    public init(
        occurrenceID: UUID,
        name: String,
        stopType: String,
        timeText: String,
        dayOffset: Int,
        latitude: Double?,
        longitude: Double?
    ) {
        self.occurrenceID = occurrenceID
        self.name = name
        self.stopType = stopType
        self.timeText = timeText
        self.dayOffset = dayOffset
        self.latitude = latitude
        self.longitude = longitude
    }
}

public struct DraftMapSnapshot: Hashable, Sendable {
    public var revision: Int
    /// One pin per occurrence. Never collapse two visits that share a station code.
    /// Missing coordinate stays on the pin with nil lat/lon (caller must not draw those).
    /// timeText empty means the bubble should say the time is unfilled; no "00:00" is invented.
    /// Order of pins is the stop order given.
    public var pins: [DraftStopPin]
    /// The draft's service day, independent of the journey-list date filter.
    /// Nil previews the current network, including when a date is removed.
    public var networkRideDate: String?

    public init(revision: Int, pins: [DraftStopPin], networkRideDate: String? = nil) {
        self.revision = revision
        self.pins = pins
        self.networkRideDate = Dates.normalizeDateString(networkRideDate)
    }
}


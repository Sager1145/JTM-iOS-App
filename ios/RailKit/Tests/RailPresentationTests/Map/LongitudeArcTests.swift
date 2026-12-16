import Foundation
import Testing

@testable import RailPresentation

/// Where a camera showing more than one network opens.
///
/// The boxes below are the app's own `Region.networkBounds` — the measured
/// extent of the four shipped packages — so this checks the answer the map
/// actually opens on rather than an invented one.
struct LongitudeArcTests {

    private func edges(_ west: Double, _ east: Double) -> LongitudeArc.Edges {
        LongitudeArc.Edges(west: west, east: east)
    }

    /// `Region.networkBounds`, longitudes only, in `allCases` order.
    private var everyNetwork: [LongitudeArc.Edges] {
        [
            edges(127.652285, 145.598010),  // jp
            edges(120.211958, 121.957939),  // tw
            edges(113.935773, 114.274552),  // hk
            edges(113.529403, 113.575406),  // mo
        ]
    }

    /// Four networks that do not wrap answer exactly what `min`/`max` did,
    /// which is what makes this safe to have replaced `min`/`max` with.
    @Test("a set of boxes that does not wrap is its own plain extent")
    func noWrap() {
        let asia = Array(everyNetwork.prefix(4))
        let band = LongitudeArc.smallest(asia)
        #expect(abs(band.span - (145.598010 - 113.529403)) < 1e-9)
        #expect(abs(band.center - (145.598010 + 113.529403) / 2) < 1e-9)
    }

    /// Two boxes either side of the antimeridian are 20° apart, not 340°.
    @Test("the short way round the antimeridian is the short way")
    func acrossTheAntimeridian() {
        let band = LongitudeArc.smallest([edges(170, 175), edges(-175, -170)])
        #expect(abs(band.span - 20) < 1e-9)
        #expect(abs(abs(band.center) - 180) < 1e-9)
    }

    /// A box that already straddles the antimeridian reaches to its own east
    /// edge the long way round rather than collapsing to a negative width.
    @Test("a box that already wraps keeps its own width")
    func boxThatAlreadyWraps() {
        let band = LongitudeArc.smallest([edges(170, -170)])
        #expect(abs(band.span - 20) < 1e-9)
    }

    /// One box is its own band, and no box at all is the whole circle: a
    /// camera has to be pointed somewhere.
    @Test("one box, and none at all")
    func degenerate() {
        let one = LongitudeArc.smallest([edges(127.652285, 145.598010)])
        #expect(abs(one.span - (145.598010 - 127.652285)) < 1e-9)
        #expect(abs(one.center - (145.598010 + 127.652285) / 2) < 1e-9)

        let none = LongitudeArc.smallest([])
        #expect(none.span == 360)
        #expect(none.center == 0)
    }
}

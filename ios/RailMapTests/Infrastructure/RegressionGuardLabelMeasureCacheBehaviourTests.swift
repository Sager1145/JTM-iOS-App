import RailMetal
import Testing
import TransitCore

/// CoreText caches nominal metrics at 18 pt, then scales and tracks the result.
struct RegressionGuardLabelMeasureCacheBehaviourTests {
    @Test func measurementIsStableAcrossReuseAndStyleChanges() throws {
        let cache = CoreTextMeasurer()
        let key = try #require(FontKey("Helvetica"))
        let font = TextFont(key: key, size: 18)
        let first = cache.line("Osaka", font: font, trackingPt: 0)
        #expect(first.width > 0)
        #expect(cache.line("Osaka", font: font, trackingPt: 0) == first)
        #expect(cache.line("Osaka", font: TextFont(key: key, size: 36), trackingPt: 0).width == first.width * 2)
        #expect(cache.line("Osaka", font: font, trackingPt: 1).width == first.width + 4)
        #expect(cache.line("Osaka Station", font: font, trackingPt: 0).width > first.width)
        let bold = TextFont(key: try #require(FontKey("Helvetica-Bold")), size: 18)
        #expect(cache.line("Osaka", font: bold, trackingPt: 0) != first)
        #expect(cache.line("Osaka", font: font, trackingPt: 0) == first)
    }
}

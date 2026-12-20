import SwiftUI
import Testing
@testable import RailMap

@MainActor
struct TripDetentTests {
    #if targetEnvironment(macCatalyst)
    @Test func quarterWindowKeepsAReadableListAndDistinctStops() {
        let tiled = BottomChromeMetrics(screenHeight: 470, compactRow: 132)
        #expect(tiled.medium >= 132 + 4 * WorkspaceMenuMetrics.touchSide)
        #expect(tiled.medium < tiled.screenHeight)
        #expect(tiled.stages == [.compact, .medium, .expanded])
        let short = BottomChromeMetrics(screenHeight: 260, compactRow: 132)
        #expect(short.medium == short.screenHeight)
        #expect(short.stages == [.compact, .expanded])
        #expect(short.available(.medium) == .expanded)
        let trip = BottomChromeMetrics(screenHeight: 470, compactRow: 132, tripMinimum: 245)
        #expect(trip.medium == 245)
    }
    #endif

    @Test func fractionalTripMinimumIsPreserved() {
        let measured: CGFloat = 247.33
        let metrics = BottomChromeMetrics(screenHeight: 852, tripMinimum: measured)

        #expect(metrics.medium == measured)
        #expect(metrics.height(of: .medium) == measured)
        #expect(metrics.mediumDetent == .height(measured))
        #expect(metrics.settledStage(at: measured) == .medium)
        #expect(metrics.settledStage(at: 247) == .medium)
        #expect(metrics.settledStage(at: 248) == .medium)
        #expect(metrics.settledStage(at: 245) == nil)
    }

    @Test func tripOmitsCompactStopAcrossDynamicTypeSizes() {
        let measured: CGFloat = 247.33
        let standard = BottomChromeMetrics(screenHeight: 852, tripMinimum: measured)
        let accessibility = BottomChromeMetrics(
            screenHeight: 852,
            isAccessibilitySize: true,
            tripMinimum: measured
        )

        #expect(standard.stages == [.medium, .expanded])
        #expect(!standard.stages.contains(.compact))
        #expect(standard.detents == [.height(measured), .large])
        #expect(!standard.detents.contains(standard.compactDetent))

        #expect(accessibility.stages == [.medium, .expanded])
        #expect(accessibility.detents == [.height(measured), .large])
    }

    @Test func tripSharesFullLargeDetentWithMainMenu() {
        let screenHeight: CGFloat = 852
        let mainMenu = BottomChromeMetrics(screenHeight: screenHeight)
        let trip = BottomChromeMetrics(screenHeight: screenHeight, tripMinimum: 247.33)

        #expect(trip.detents.contains(.large))
        #expect(mainMenu.detents.contains(.large))
        #expect(trip.height(of: .expanded) == mainMenu.height(of: .expanded))
        #expect(trip.height(of: .expanded) == screenHeight)
    }

    @Test func compactRequestMapsToMediumForTrip() {
        let metrics = BottomChromeMetrics(screenHeight: 852, tripMinimum: 247.33)

        #expect(metrics.available(.compact) == .medium)
        #expect(metrics.available(.medium) == .medium)
        #expect(metrics.available(.expanded) == .expanded)
    }

    @Test func headerExpansionStaysFullOnTripUndershoot() {
        let measured: CGFloat = 247.33
        let metrics = BottomChromeMetrics(screenHeight: 852, tripMinimum: measured)

        #expect(metrics.headerExpansionProgress(for: measured - 40) == 1)
        #expect(metrics.headerExpansionProgress(for: metrics.compact) == 1)
        #expect(metrics.headerExpansionProgress(for: 0) == 1)
        #expect(metrics.headerExpansionProgress(for: -20) == 1)
        #expect(metrics.headerExpansionProgress(for: measured) == 1)
        #expect(metrics.headerExpansionProgress(for: 852) == 1)
    }

    @Test func normalStopsRemainUnchangedWithoutTripMinimum() {
        let standard = BottomChromeMetrics(screenHeight: 852)
        #expect(standard.stages == [.compact, .medium, .expanded])
        #expect(standard.detents == [standard.compactDetent, standard.mediumDetent, .large])
        #expect(standard.available(.compact) == .compact)
        #expect(standard.headerExpansionProgress(for: standard.compact) == 0)
        #expect(standard.headerExpansionProgress(for: 0) == 0)
        #expect(standard.headerExpansionProgress(for: standard.medium) == 1)

        let midpoint = (standard.compact + standard.medium) / 2
        #expect(abs(standard.headerExpansionProgress(for: midpoint) - 0.5) < 0.001)

        let accessibility = BottomChromeMetrics(screenHeight: 852, isAccessibilitySize: true)
        #expect(accessibility.stages == [.compact, .expanded])
        #expect(accessibility.detents == [accessibility.compactDetent, .large])
        #expect(accessibility.available(.compact) == .compact)
    }
}

import MapKit
import RailCore
import SwiftUI
import Testing
@testable import RailMap

@MainActor
struct ShareJourneyTests {
    private var builder: ShareCardBuilder { ShareCardBuilder(localization: AppLocalization(), passport: nil) }

    @Test func singleCountryGroupRetainsSelectedShareScope() {
        let l = AppLocalization()
        let builder = ShareCardBuilder(localization: l, passport: nil)
        let rides = [Train(id: "scope", number: "1", origin: "A", destination: "B", stops: [], region: "jp")]
        #expect(builder.listTicket(rides).scope == ShareRegion.all.title(l))
        #expect(builder.listTicket(rides, region: .country(.jp)).scope == ShareRegion.country(.jp).title(l))
        #expect(builder.listTicket(rides, customScope: " My group ").scope == "My group")
    }

    @Test func trimmedBoardingRangeAndMissingFields() {
        let train = Train(id: "share", number: "Express", origin: "A", destination: "E", stops: [
            Stop(name: "A", departure: "20:00", rideSegment: false),
            Stop(name: "B", departure: "unknown", stopType: "origin", rideSegment: true),
            Stop(name: "J", stopType: "pass_through", rideSegment: true),
            Stop(name: "C", platformNumber: 3, stopType: "passenger_stop", rideSegment: true),
            Stop(name: "D", arrival: "26:10", stopType: "destination", rideSegment: true),
            Stop(name: "E", arrival: "27:00", rideSegment: false)
        ], region: "jp")
        var missing = train
        missing.trainType = "unknown"
        missing.date = "—"
        let ends = builder.journey(missing, stops: .endpoints)
        #expect(ends.title == "Express")
        #expect(ends.subtitle == nil)
        let calls = builder.journey(train, stops: .key)
        let all = builder.journey(train, stops: .all)
        #expect(ends.rows.map(\.title) == ["B", "D"])
        #expect(calls.rows.map(\.title) == ["B", "C", "D"])
        #expect(all.rows.map(\.title) == ["B", "J", "C", "D"])
        #expect(calls.rows[1].trailing?.contains("3") == true)
        #expect(all.rows[1].station?.evidence == .recordedPass)
        #expect(all.rows[1].leading == "レ")
        #expect(all.rows[2].leading.isEmpty)
        #expect(ends.rows.first?.leading == "")
        #expect(ends.rows.first?.station?.segments.count == 1)
        #expect(ends.rows.first?.station?.captions.isEmpty == true)
        #expect(ends.rows.last?.station?.segments.isEmpty == true)
        #expect(ends.rows.last?.leading == "02:10 (+1)")
        #expect(!all.spokenText.lowercased().contains("unknown"))
        #expect(!all.spokenText.contains("—"))
        #expect(!all.spokenText.contains("Japan Train Map"))
    }

    @Test func passMarkTakesPrecedenceOverScheduledAndActualTimes() {
        var passing = Stop(name: "B", arrival: "09:05", departure: "09:06",
                           stopType: "pass_through", rideSegment: true)
        passing.actualArrival = "09:07"
        passing.actualDeparture = "09:08"
        let train = Train(id: "pass", number: "1", origin: "A", destination: "D", stops: [
            Stop(name: "A", departure: "09:00", stopType: "origin", rideSegment: true),
            passing,
            Stop(name: "C", arrival: "09:15", stopType: "passenger_stop", rideSegment: true),
            Stop(name: "D", arrival: "09:30", stopType: "destination", rideSegment: true)
        ], region: "jp")
        let all = builder.journey(train, stops: .all)
        #expect(all.rows.map(\.leading) == ["09:00", "レ", "09:15", "09:30"])
        #expect(!all.spokenText.contains("09:07"))
        #expect(train.stops[1].actualDeparture == "09:08")
    }

    @Test func solvedPassesAndNetworkAreIndependent() async throws {
        let train = try #require(SystemTripsMetalCompileTests().sampleTrains().first {
            $0.id == "journey_A9554752F257CDA52831A6C0EED248AF"
        })
        let timeline = await ShareTimeline.prepare(train, badges: nil, dark: false)
        let calls = builder.journey(train, stops: .key, timeline: timeline)
        let all = builder.journey(train, stops: .all, timeline: timeline)
        let ends = builder.journey(train, stops: .endpoints, timeline: timeline)
        let unnamed = builder.journey(train, stops: .endpoints, timeline: timeline, showLineNames: false)
        #expect(ends.rows.count == 2)
        #expect(calls.rows.count == 4)
        #expect(all.rows.count > calls.rows.count)
        #expect(all.rows.contains { $0.station?.evidence == .recordedPass && $0.leading == "レ" })
        #expect(ends.rows.first?.station?.captions.isEmpty == false)
        #expect(unnamed.rows.first?.station?.captions.isEmpty == true)
        #expect(unnamed.rows.first?.station?.segments == ends.rows.first?.station?.segments)
        let route = await StatisticsMapSnapshot.geometry(for: [train])
        let off = await StatisticsMapSnapshot.networkLines(region: nil, in: route.bounds)
        let on = await StatisticsMapSnapshot.networkLines(region: "jp", in: route.bounds)
        #expect(off.isEmpty)
        #expect(!on.isEmpty)
        #expect(all.canvas(.square, showsMap: true) == ShareCardAspect.square.size)
    }

    @Test func twoStopSquareWithRouteCaptionExportsAt1080Pixels() throws {
        let train = Train(id: "square", number: "Express", origin: "A", destination: "B", stops: [
            Stop(name: "A", departure: "08:00", stopType: "origin", rideSegment: true),
            Stop(name: "B", arrival: "09:00", stopType: "destination", rideSegment: true)
        ], region: "jp")
        var content = builder.journey(train, stops: .endpoints)
        try #require(content.rows.count == 2)
        let station = try #require(content.rows[0].station)
        content.rows[0].station = ShareCardContent.Station(
            evidence: station.evidence, overnight: station.overnight, segments: station.segments,
            captions: [(name: "Line", color: .blue)], ridden: station.ridden)
        let canvas = content.canvas(.square, showsMap: true)
        #expect(canvas == CGSize(width: 360, height: 360))
        let card = ShareCardView(content: content, aspect: .square, mapImage: nil, footer: "", showsMap: true)
        let image = try #require(ShareComposer.journeyImage(ImageRenderer(content: card), canvas: canvas))
        #expect(image.cgImage?.width == 1080)
        #expect(image.cgImage?.height == 1080)
    }

    @Test func coldPreviewRetainsPinchAndPanWhenFullResolutionArrives() {
        let size = CGSize(width: 360, height: 360)
        let view = SharePreviewScrollView(frame: CGRect(origin: .zero, size: size))
        view.setLiveCard(Color.blue, size: size)
        view.layoutIfNeeded()
        #expect(view.bounces && view.bouncesZoom)
        view.zoomScale = view.maximumZoomScale
        view.contentOffset = CGPoint(x: 90, y: 120)
        let offset = view.contentOffset
        let scale = view.zoomScale
        view.setImage(UIGraphicsImageRenderer(size: size).image { $0.fill(CGRect(origin: .zero, size: size)) })
        view.layoutIfNeeded()
        #expect(view.zoomScale == scale)
        #expect(view.contentOffset == offset)
    }

    @Test func tallPreviewCanZoomBothWaysFromReadingWidth() {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 300, height: 3600)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.fill(CGRect(origin: .zero, size: size))
        }
        let view = SharePreviewScrollView(frame: CGRect(x: 0, y: 0, width: 600, height: 800))
        view.setImage(image)
        view.layoutIfNeeded()
        #expect(view.bouncesZoom)
        #expect(view.pinchGestureRecognizer?.isEnabled == true)
        #expect(abs(view.zoomScale - 2) < 0.001)
        #expect(view.minimumZoomScale < view.zoomScale)
        #expect(view.maximumZoomScale >= view.zoomScale * 4)
        view.zoomScale = 3
        view.layoutIfNeeded()
        #expect(abs(view.zoomScale - 3) < 0.001)
        view.zoomScale = view.minimumZoomScale
        view.layoutIfNeeded()
        #expect(abs(view.contentSize.height - view.bounds.height) < 1)
    }

    @Test func longTripRendersOnePNGIncludingLastStop() throws {
        let stops = (0..<217).map { index in
            Stop(name: "Station \(index)", arrival: index == 216 ? "34:00" : nil,
                 stopType: index == 0 ? "origin" : index == 216 ? "destination" : "pass_through",
                 rideSegment: true)
        }
        let train = Train(id: "long", number: "Express", origin: "Station 0", destination: "Station 216",
                          stops: stops, region: "jp")
        let content = builder.journey(train, stops: .all)
        #expect(content.rows.count == 217)
        let columns = content.timelineColumns(square: true)
        #expect(columns.count > 1)
        #expect(columns.flatMap { $0 } == content.rows)
        let square = ShareCardView(content: content, aspect: .square, mapImage: nil, footer: "", showsMap: true)
        let exported = try #require(ShareComposer.journeyImage(ImageRenderer(content: square),
                                                               canvas: content.canvas(.square, showsMap: true)))
        #expect(exported.cgImage?.width == 1080)
        #expect(exported.cgImage?.height == 1080)
        #expect(content.rows.last?.leading == "10:00 (+1)")
        let size = content.canvas(.story, showsMap: false)
        let card = ShareCardView(content: content, aspect: .story, mapImage: nil, footer: "", showsMap: false)
        let image = try #require(ShareComposer.journeyImage(ImageRenderer(content: card), canvas: size))
        let png = try #require(image.pngData())
        #expect(!png.isEmpty)
        #expect(image.size.height >= 217 * 36)
        #expect(image.size.width >= 359)
        let view = SharePreviewScrollView(frame: CGRect(x: 0, y: 0, width: 390, height: 820))
        view.setLiveCard(Color.blue, size: size)
        view.layoutIfNeeded()
        view.zoomScale = 2.5
        view.contentOffset = CGPoint(x: 85, y: 1800)
        let offset = view.contentOffset
        view.setImage(image, canvas: size)
        view.layoutIfNeeded()
        #expect(view.zoomScale == 2.5)
        #expect(view.contentOffset == offset)
    }

    @Test func hiddenStationsPreserveChangesWithoutUnknownLabels() {
        let stops = ["A", "B", "C", "D"].map { Stop(name: $0, rideSegment: true) }
        let train = Train(id: "share", number: "Local", origin: "A", destination: "D", stops: stops, region: "jp")
        let names = ["West", "Unknown", "East", ""]
        let visits = stops.enumerated().map { i, stop in
            TripTimelineVisit(stop: stop, recordedIndex: i, outgoing: .init(lineID: nil, name: names[i], operatorName: nil))
        }
        let timeline = ShareTimeline(train: train, sequence: RiddenLineSequence(train: train), expanded: visits)
        let ends = builder.journey(train, stops: .endpoints, timeline: timeline)
        #expect(ends.rows.first?.station?.captions.map(\.name) == ["West", "East"])
        #expect(!ends.spokenText.contains("Unknown"))
    }
}

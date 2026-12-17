import RailCore
import Testing
@testable import RailMap

@MainActor
struct JourneyPosterTests {
    private var builder: ShareCardBuilder { ShareCardBuilder(localization: AppLocalization(), passport: nil) }

    @Test func listPosterSummarizesRepeatedRidesAndKeepsAllLines() {
        let rides = (0..<40).map { Train(id: "\($0)", number: "Train-\($0)", origin: "A", destination: "B", stops: [], region: "jp") }
        let content = builder.list(builder.listTotals(rides), title: "Winter")
        #expect(content.rows.isEmpty)
        #expect(!content.spokenText.contains("Train-"))
        var geometry = StatisticsMapSnapshot.Geometry()
        for index in 0..<90 {
            geometry.routes.append(.init(colorHex: "#3378BB", lines: [], lineID: "jp-Test-Line\(index % 45)"))
        }
        let poster = JourneyPoster(geometry: geometry, badges: RouteBadgeIndex(), dark: false, localization: AppLocalization())
        #expect(builder.listTicket(rides).fields.first?.value == "40")
        #expect(poster.colors.count == 90)
        #expect(poster.size.width * JourneyPoster.scale == 2160)
        #expect(poster.mapSize.height > 0)
    }

    @Test func edgeToEdgeMapKeepsTheTicketAtItsOwnSize() {
        let poster = JourneyPoster(geometry: .init(), badges: RouteBadgeIndex(),
                                   dark: true, localization: AppLocalization())
        let printedHeight = poster.ticketWidth / TicketFace.aspect
        #expect(poster.size.width * JourneyPoster.scale == 2160)
        #expect(poster.size.height * JourneyPoster.scale == 4176)
        #expect(poster.mapSize.width == poster.size.width)
        #expect(poster.ticketWidth == 432)
        #expect(poster.ticketInset == 54)
        #expect(abs(poster.size.height - poster.mapSize.height - printedHeight - 2 * poster.ticketInset) < 0.001)
    }

    @Test func plannedTicketUsesScheduledTimesWithoutRecordingRides() {
        var plan = Train(id: "planned", number: "1", origin: "A", destination: "B", stops: [
            Stop(name: "A", departure: "23:45", stopType: "origin"),
            Stop(name: "B", arrival: "24:17", stopType: "destination")
        ], region: "jp")
        plan.listMembership = .upcoming
        let card = builder.listTicket([plan])
        guard case .duration(_, let hours, let minutes, _, _, _) = card.displays.last else {
            Issue.record("Expected ride time")
            return
        }
        #expect(hours == 0 && minutes == 32)
        #expect(plan.stops.map(\.rideSegment) == [false, false])
    }

    @Test func terminalsUseBoardingRangeAndPrintRoundTripsOnce() {
        var trip = Train(id: "loop", number: "1", origin: "A", destination: "D", stops: [
            Stop(name: "A"), Stop(name: "B", stopType: "origin"),
            Stop(name: "C", stopType: "destination"), Stop(name: "D")
        ], region: "jp")
        #expect(JourneyPoster.Terminals([trip]).names == ["B", "C"])
        trip.stops[2].name = "B"
        #expect(JourneyPoster.Terminals([trip]).names == ["B"])
    }

    @Test func stationTicketHasLocalizedDefaultTitle() {
        let key = "ios.journeyShare.stationTicketTitle"
        let expected = AppLocalization().text(key)
        let translations = JourneyShareStrings.table[key]
        #expect(translations?[.zhHans] == "乘车券")
        #expect(translations?[.zhHant] == "乘車券")
        #expect(translations?[.ja] == "乗車券")
        #expect(translations?[.en] == "Passenger Ticket")
        var train = Train(id: "ticket", number: "1", origin: "A", destination: "B", stops: [])
        train.listMembership = .past
        #expect(builder.listTicket([train], terminals: .init([train])).kind == expected)
        train.listMembership = .upcoming
        #expect(builder.listTicket([train], terminals: .init([train]), customTitle: "  ").kind == expected)
    }

    @Test func stationTicketKeepsEndpointsAndMovesTotals() {
        let train = Train(id: "1", number: "1", origin: "東京", destination: "東京", stops: [])
        let card = builder.listTicket([train], terminals: .init([train]),
                                      customTitle: "  Loop  ", customScope: "Tokyo")
        #expect(card.kind == "Loop" && card.scope == "Tokyo")
        #expect(card.displays.count == 2)
        #expect(card.displays.first?.spoken == card.displays.last?.spoken)
        #expect(card.displays.first?.label != card.displays.last?.label)
        #expect(card.fields.map(\.value).prefix(2) == ["1", "0"])
        #expect(card.fields.count == 4)
        #expect(card.fields[2].unit == "KM")
        #expect(card.fields[3].value == StatisticsFormat.duration(0, AppLocalization()))
        #expect(builder.listTicket([train]).displays.first?.label != card.displays.first?.label)
    }

    @Test func stationNamesCompressBeforeWrapping() {
        func layout(_ n: Int) -> TicketStationLayout {
            TicketStationLayout(String(repeating: "駅", count: n))
        }
        #expect(layout(3).scale == 1)
        #expect(layout(8).lines.count == 1 && layout(8).scale < 1)
        #expect(layout(12).lines.count == 2 && layout(12).scale == 1)
        #expect(layout(20).lines.count == 2 && layout(20).scale < 1)
        #expect(layout(40).lines.count == 2 && layout(40).scale == TicketStationLayout.minimum)
    }

    @Test func stationNamesMatchAcrossPosterAndTicket() {
        let l = AppLocalization()
        let ride = Train(id: "names", number: "1", origin: "東京", destination: "葛西", stops: [], region: "jp")
        var geometry = StatisticsMapSnapshot.Geometry()
        geometry.terminals = .init([ride])
        for mode in [ShareStationNames.translated, .original] {
            let layout = JourneyPoster(geometry: geometry, badges: RouteBadgeIndex(),
                                       dark: true, localization: l, stationNames: mode)
            let card = ShareCardBuilder(localization: l, passport: nil, stationNames: mode)
                .listTicket([ride], terminals: geometry.terminals)
            let names = geometry.terminals.names.map { layout.label(for: $0) }
            #expect(card.displays.map(\.spoken) == names)
            if mode == .original { #expect(names == ["東京", "葛西"]) }
            else if l.language == .en { #expect(names == ["Tokyo", "Kasai"]) }
            #expect(mode.title("Unknown halt", code: nil, region: .jp, using: l) == "Unknown halt")
        }
    }

    @Test func roundTripHasOneLabelWithBothRoles() {
        let outbound = Train(id: "1", number: "1", origin: "東京", destination: "富山", stops: [])
        let inbound = Train(id: "2", number: "2", origin: "富山", destination: " 東京 ", stops: [])
        var geometry = StatisticsMapSnapshot.Geometry()
        geometry.terminals = JourneyPoster.Terminals([outbound, inbound])
        let poster = JourneyPoster(geometry: geometry, badges: RouteBadgeIndex(),
                                   dark: false, localization: AppLocalization(), stationNames: .original)
        #expect(geometry.terminals.names == ["東京"])
        let label = poster.label(for: "東京")
        #expect(label.components(separatedBy: "東京").count == 2)
        #expect(label != "東京")
        #expect(poster.label(for: "富山") == "富山")
        #expect(JourneyPoster.Terminals([outbound]).shared == nil)
        #expect(JourneyPoster.Terminals([]).shared == nil)
    }

    @Test func regionAndTicketFollowTheSameSelection() {
        var jp = Train(id: "jp", number: "1", origin: "A", destination: "B", stops: [], region: "jp")
        jp.listMembership = .upcoming
        var tw = Train(id: "tw", number: "2", origin: "C", destination: "D", stops: [], region: "tw")
        tw.listMembership = .past
        let source = [jp, tw]
        var index = JapanAreaIndex()
        index.insert("jp", in: [.kanto, .tohoku])
        let japan = ShareRegion.japan(.honshu).filter(source, index: index)
        let taiwan = ShareRegion.country(.tw).filter(source, index: index)
        #expect(japan == [jp])
        #expect(taiwan == [tw])
        #expect(ShareRegion.all.filter(source, index: nil) == source)
        let l = AppLocalization()
        #expect(builder.listTicket(japan).kind == l.text("ios.tab.upcoming"))
        #expect(builder.listTicket(taiwan).kind == l.text("ios.tab.history"))
        #expect(builder.listTicket(source).kind == l.text("ios.tab.upcoming"))
    }

    @Test func repeatedTrackIsDirectionIndependentButLineAndRegionMatter() {
        let a = CompiledRef(sec: 4, startCm: 12, endCm: 86, n02Line: 5)
        var b = CompiledRef(sec: 4, startCm: 86, endCm: 12, n02Line: 5)
        let span = JourneyPoster.Span(region: "jp", ref: a)
        #expect(span == JourneyPoster.Span(region: "jp", ref: b))
        #expect(span != JourneyPoster.Span(region: "tw", ref: b))
        b.n02Line = 6
        #expect(span != JourneyPoster.Span(region: "jp", ref: b))
    }
}

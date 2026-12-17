import MapKit
import RailCore
import SwiftUI
import TransitCore

/// The poster has a single map for the whole selection. A repeated section
/// contributes to distance every time, but only needs one stroke per line.
struct JourneyPoster {
    struct Span: Hashable {
        let region: String
        let slot, line, low, high: Int32

        init(region: String, ref: CompiledRef) {
            self.region = region
            slot = ref.sec
            line = ref.n02Line
            low = min(ref.startCm, ref.endCm)
            high = max(ref.startCm, ref.endCm)
        }
    }

    struct Station: Sendable {
        let name: String
        let coordinate: CLLocationCoordinate2D
        let code: String?
        let region: Region
        var priority: Int
        var visits = 1
    }

    struct Terminals: Sendable {
        let start: String
        let end: String
        let startRegion, endRegion: Region?
        let startCode, endCode: String?

        init(_ sorted: [Train]) {
            let first = sorted.first
            let last = sorted.last
            startRegion = first.map { Region.resolved($0) }
            endRegion = last.map { Region.resolved($0) }
            startCode = first.flatMap { t in t.boardingStopIndex.flatMap { t.stops[$0].n02StationCode } }
            endCode = last.flatMap { t in t.alightingStopIndex.flatMap { t.stops[$0].n02StationCode } }
            start = first.map { train in
                (train.boardingStopIndex.map { train.stops[$0].name } ?? train.origin)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            } ?? ""
            end = last.map { train in
                (train.alightingStopIndex.map { train.stops[$0].name } ?? train.destination)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            } ?? ""
        }

        var shared: String? { !start.isEmpty && start == end ? start : nil }
        var names: [String] {
            if let shared { return [shared] }
            return [start, end].filter { !$0.isEmpty }
        }
    }

    static func collectStations(train: Train, trip: CompiledTrip, pack: TripPack,
                                first: Bool, last: Bool, into stations: inout [String: Station]) {
        let region = Region.resolved(train)
        let calls = train.stops.filter { $0.stopType != "pass_through" }
        let start = train.boardingStopIndex.map { train.stops[$0].name } ?? train.origin
        let end = train.alightingStopIndex.map { train.stops[$0].name } ?? train.destination
        guard calls.count == trip.stops.count else { return }
        for (i, stop) in trip.stops.enumerated() {
            let name = calls[i].name.trimmingCharacters(in: .whitespacesAndNewlines)
            let incoming = Int(stop.legInRef), outgoing = Int(stop.legOutRef)
            let index = outgoing >= 0 ? outgoing : incoming
            guard !name.isEmpty, trip.refs.indices.contains(index) else { continue }
            let ref = trip.refs[index]
            let point: Vec2
            if ref.sec >= 0, ref.sec < TripPack.eraMin {
                point = pack.alignedPoint(sec: Int(ref.sec), cm: Int(outgoing >= 0 ? ref.startCm : ref.endCm))
            } else if stop.fallbackQx != Int32.min {
                point = pack.displayMapPoint(qx: stop.fallbackQx, qy: stop.fallbackQy)
            } else { continue }
            let change = trip.refs.indices.contains(incoming) && trip.refs.indices.contains(outgoing)
                && trip.refs[incoming].n02Line != trip.refs[outgoing].n02Line
            let endpoint = calls[i].name == start || calls[i].name == end
            let terminal = (calls[i].name == start && first) || (calls[i].name == end && last)
            let connections = Set(pack.stationRecords(Int(stop.station)).flatMap { pack.lines(of: $0) })
            let rank = terminal ? 3 : endpoint ? 2 : (change || connections.count >= 3) ? 1 : 0
            let key = name.precomposedStringWithCanonicalMapping
            let visits = (stations[key]?.visits ?? 0) + 1
            if let existing = stations[key], existing.priority >= rank {
                stations[key]?.visits = visits
            } else {
                stations[key] = Station(name: name, coordinate: MKMapPoint(x: point.x, y: point.y).coordinate,
                                        code: calls[i].n02StationCode, region: region,
                                        priority: rank, visits: visits)
            }
        }
    }

    private let stationLabels: [String: String]
    private let sharedName: String?
    private let sharedLabel: String?

    func label(for name: String) -> String {
        if let sharedLabel, name == sharedName { return sharedLabel }
        return stationLabels[name] ?? name
    }

    let dark: Bool
    let colors: [UIColor]
    let ticketWidth: CGFloat
    let mapSize: CGSize
    static let canvas = CGSize(width: 540, height: 1044)
    var size: CGSize { Self.canvas }
    static let scale: CGFloat = 4
    // Extra map space above the fitted track for the wordmark.
    static let topInset: CGFloat = 36
    let ticketInset: CGFloat

    @MainActor init(geometry: StatisticsMapSnapshot.Geometry, badges: RouteBadgeIndex,
                    dark: Bool, localization: AppLocalization, stationNames: ShareStationNames = .translated) {
        var labels: [String: String] = [:]
        for station in geometry.stations.values where station.priority > 0 {
            labels[station.name] = stationNames.title(
                station.name, code: station.code, region: station.region, using: localization)
        }
        let ends = geometry.terminals
        labels[ends.start] = stationNames.title(
            ends.start, code: ends.startCode, region: ends.startRegion, using: localization)
        if ends.shared == nil {
            labels[ends.end] = stationNames.title(
                ends.end, code: ends.endCode, region: ends.endRegion, using: localization)
        }
        stationLabels = labels
        sharedName = ends.shared
        sharedLabel = ends.shared.map {
            localization.text("ios.journeyShare.sharedTerminal", params: ["station": .string(labels[$0] ?? $0)])
        }
        self.dark = dark
        colors = geometry.routes.map { route in
            let hex = route.lineID.flatMap { badges.color(lineID: $0, dark: dark) } ?? route.colorHex
            return UIColor(railHex: hex) ?? .systemBlue
        }
        let canvas = Self.canvas
        ticketWidth = canvas.width * 0.8
        ticketInset = (canvas.width - ticketWidth) / 2
        mapSize = CGSize(width: canvas.width,
                         height: canvas.height - ticketWidth / TicketFace.aspect - 2 * ticketInset)
    }

    @MainActor func draw(_ geometry: StatisticsMapSnapshot.Geometry, on snapshot: MKMapSnapshotter.Snapshot,
                         context cg: CGContext, size: CGSize) {
        let unit = size.width / 540
        let paper: UIColor = dark ? .black : .white
        let ink: UIColor = dark ? .white : UIColor(red: 0.045, green: 0.14, blue: 0.22, alpha: 1)
        cg.setFillColor(paper.withAlphaComponent(0.12).cgColor)
        cg.fill(CGRect(origin: .zero, size: size))
        // Fade the basemap only. Tracks, markers and type keep their original colour.
        if let fade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                 colors: [paper.withAlphaComponent(0.78).cgColor,
                                          paper.withAlphaComponent(0).cgColor] as CFArray, locations: nil) {
            cg.drawLinearGradient(fade, start: .zero, end: CGPoint(x: 0, y: unit * 84), options: [])
        }
        // Use one stroke in the app's line colour for each independent span.
        cg.setLineWidth(2.8 * unit)
        for (route, color) in zip(geometry.routes, colors) {
            cg.setStrokeColor(color.cgColor)
            for line in route.lines {
                guard let start = line.first else { continue }
                cg.move(to: snapshot.point(for: start))
                for coordinate in line.dropFirst() { cg.addLine(to: snapshot.point(for: coordinate)) }
            }
            cg.strokePath()
        }
        let ranked = geometry.stations.values.filter { $0.priority > 0 }.sorted {
            if $0.priority != $1.priority { return $0.priority > $1.priority }
            if $0.visits != $1.visits { return $0.visits > $1.visits }
            return $0.name < $1.name
        }
        let bounds = CGRect(origin: .zero, size: size).insetBy(dx: 8 * unit, dy: 12 * unit)
        // Reserve the mark and Apple's attribution before laying out station names.
        var occupied = [
            CGRect(x: 0, y: 0, width: 178 * unit, height: 68 * unit),
            CGRect(x: 0, y: size.height - 15 * unit, width: size.width, height: 15 * unit)
        ]
        // Use the trip layer's overview metrics at a fixed print scale. Match
        // tripMarker_fragment's linear RGB ink and white face in both themes.
        let metrics = TripStyle.frameMetrics(atZoom: 8)
        let markerInk = CGColor(colorSpace: CGColorSpace(name: CGColorSpace.linearSRGB)!,
                                components: [0.009, 0.015, 0.028, 1])!
        func markerRect(_ station: Station) -> CGRect {
            let point = snapshot.point(for: station.coordinate)
            let radius = CGFloat(station.priority == 3
                ? metrics.terminalRadiusUnselectedPt : metrics.callRadiusPt) * unit
            return CGRect(x: point.x.rounded() - radius, y: point.y.rounded() - radius,
                          width: 2 * radius, height: 2 * radius)
        }
        // A label for one end of a short trip must not hide the other end.
        let terminals = ranked.filter { $0.priority == 3 }.map(markerRect)
        var placed = Set<String>()
        for station in ranked {
            let dot = markerRect(station)
            let p = CGPoint(x: dot.midX, y: dot.midY)
            let main = station.priority == 3
            guard bounds.contains(dot), main || !occupied.contains(where: { $0.intersects(dot) }) else { continue }
            let font = UIFont.systemFont(ofSize: (main ? 16 : 12) * unit, weight: main ? .bold : .semibold)
            let displayName = label(for: station.name)
            guard !placed.contains(displayName) else { continue }
            let label = displayName as NSString
            let textSize = label.size(withAttributes: [.font: font])
            let dx = textSize.width / 2 + dot.width / 2 + 3 * unit
            let dy = textSize.height / 2 + dot.height / 2 + 2 * unit
            let offsets: [(CGFloat, CGFloat)] = [(dx,0),(-dx,0),(0,-dy),(0,dy),(dx,-dy),(-dx,dy),(-dx,-dy),(dx,dy)]
            let candidates = offsets.map { x, y in
                CGRect(x: p.x + x - textSize.width / 2, y: p.y + y - textSize.height / 2,
                       width: textSize.width, height: textSize.height)
            }
            guard let rect = candidates.first(where: { r in
                bounds.contains(r) && !occupied.contains { $0.intersects(r) }
                    && !terminals.contains { $0.intersects(r.insetBy(dx: -unit, dy: -unit)) }
            }) else { continue }
            placed.insert(displayName)
            occupied.append(rect.insetBy(dx: -4 * unit, dy: -3 * unit))
            occupied.append(dot.insetBy(dx: -4 * unit, dy: -4 * unit))
            let rim = min(CGFloat(metrics.ringWidthPt) * unit, 0.38 * dot.width / 2)
            cg.setFillColor(markerInk)
            cg.fillEllipse(in: dot)
            cg.setFillColor(UIColor.white.cgColor)
            cg.fillEllipse(in: dot.insetBy(dx: rim, dy: rim))
            label.draw(at: rect.origin, withAttributes: [.font: font, .strokeColor: paper, .strokeWidth: 14])
            label.draw(at: rect.origin, withAttributes: [.font: font, .foregroundColor: ink])
        }
        // A partially confirmed selection may have no coordinate for one
        // terminal. Keep its name on the map without inventing a location.
        let missing = geometry.terminals.names.map { label(for: $0) }.filter { placed.insert($0).inserted }
        guard !missing.isEmpty else { return }
        let label = missing.joined(separator: " → ") as NSString
        let font = UIFont.boldSystemFont(ofSize: 15 * unit)
        let width = label.size(withAttributes: [.font: font]).width
        let ratio = min(1, (bounds.width - 20 * unit) / max(width, 1))
        let rect = CGRect(x: bounds.minX, y: 70 * unit, width: width * ratio + 20 * unit, height: 30 * unit)
        cg.setFillColor(paper.withAlphaComponent(0.94).cgColor)
        cg.fill(rect)
        label.draw(at: CGPoint(x: rect.minX + 10 * unit, y: rect.midY - font.lineHeight * ratio / 2),
                   withAttributes: [.font: font.withSize(font.pointSize * ratio), .foregroundColor: ink])
    }
}

struct JourneyPosterView: View {
    let poster: JourneyPoster
    let ticket: TicketFaceCard
    let image: UIImage?
    private let mapFade: CGFloat = 16

    private var appName: String {
        let bundle = Bundle.main
        return bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "RailMap"
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let image { Image(uiImage: image).resizable() }
                else { ShareTheme.panel }
            }
            .frame(width: poster.mapSize.width, height: poster.mapSize.height)
            .overlay(alignment: .topLeading) { wordmark }
            ticket.passportCard(.feature)
                .environment(\.passportPoster, true)
                .frame(width: poster.ticketWidth, height: poster.ticketWidth / TicketFace.aspect)
                .padding(poster.ticketInset)
                .background {
                    RadialGradient(colors: poster.dark
                                   ? [Color(red: 0.15, green: 0.32, blue: 0.48), ShareTheme.ink, ShareTheme.panel]
                                   : [Color.white, Color(red: 0.82, green: 0.91, blue: 1), Color.white],
                                   center: .center, startRadius: 20, endRadius: poster.size.width * 0.58)
                        .mask {
                            VStack(spacing: 0) {
                                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                                    .frame(height: mapFade)
                                Rectangle()
                            }
                        }
                        .padding(.top, -mapFade)
                }
        }
        .frame(width: poster.size.width, height: poster.size.height)
        .environment(\.colorScheme, poster.dark ? .dark : .light)
    }

    private var wordmark: some View {
        HStack(spacing: 10) {
            Image("ShareAppIcon").resizable().frame(width: 38, height: 38)
                .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
            Text(verbatim: appName).font(.system(size: 25, weight: .bold)).tracking(-0.6)
        }
        .foregroundStyle(poster.dark ? Color.white : ShareTheme.ink)
        .padding(.leading, 20)
        .padding(.top, 18)
    }
}

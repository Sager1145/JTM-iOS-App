import Foundation
import MapKit
import RailCore
import RailPresentation
import SwiftUI
import UIKit
import TransitCore

/// A fresh map for the passport's selected date and region. The caller passes
/// exactly the rides counted by that scope, so the image never inherits the
/// reader's unrelated pan or zoom on the live workspace map.
enum StatisticsMapSnapshot {
    struct Route: Sendable {
        let colorHex: String
        let lines: [[CLLocationCoordinate2D]]
        var lineID: String?
    }

    struct Geometry: Sendable {
        var routes: [Route] = []
        var distances: [String: Double] = [:]
        var bounds = MKMapRect.null
        var stations: [String: JourneyPoster.Station] = [:]
        var terminals = JourneyPoster.Terminals([])
    }

    @concurrent static func geometry(for trains: [Train], poster: Bool = false) async -> Geometry {
        var result = Geometry()
        let visible = !poster && trains.count > MapTripCap.limit
            ? MapTripCap.capped(trains, id: \.id, selectedID: nil, dates: MapTripCap.dates(trains))
            : trains
        let sorted = Dates.sortByDateAndDeparture(visible)
        if poster { result.terminals = JourneyPoster.Terminals(sorted) }
        var seen = Set<JourneyPoster.Span>()
        for train in sorted {
            guard !Task.isCancelled else { break }
            guard !train.requiresRouteConfirmation,
                  let entry = RailPackStore.shared.entry(for: RouteScope(train).code),
                  let trip = entry.compiledJourney(train) else { continue }
            var lines = [[CLLocationCoordinate2D]]()
            var cm: Int64 = 0
            let ids = poster ? entry.lineIDs : [:]
            var byLine: [Int32: [[CLLocationCoordinate2D]]] = [:]
            if poster {
                JourneyPoster.collectStations(train: train, trip: trip, pack: entry.pack,
                    first: train.id == sorted.first?.id, last: train.id == sorted.last?.id,
                    into: &result.stations)
            }
            for ref in trip.refs {
                if poster {
                    cm += abs(Int64(ref.endCm) - Int64(ref.startCm))
                    guard seen.insert(JourneyPoster.Span(region: entry.country, ref: ref)).inserted else { continue }
                }
                let points = entry.pack.riddenPolyline(ref, lod: 1)
                guard points.count > 1 else { continue }
                if !poster { cm += abs(Int64(ref.endCm) - Int64(ref.startCm)) }
                let path = points.map { point in
                    let mp = MKMapPoint(x: point.x, y: point.y)
                    result.bounds = result.bounds.union(MKMapRect(origin: mp, size: MKMapSize(width: 0.001, height: 0.001)))
                    return mp.coordinate
                }
                if poster { byLine[ref.n02Line, default: []].append(path) }
                else { lines.append(path) }
            }
            if poster {
                result.distances[train.id] = Double(cm) / 100_000
                for line in byLine.keys.sorted() {
                    result.routes.append(Route(colorHex: train.displayColorHex, lines: byLine[line]!, lineID: ids[line]))
                }
                continue
            }
            guard !lines.isEmpty else { continue }
            result.distances[train.id] = Double(cm) / 100_000
            result.routes.append(Route(colorHex: train.displayColorHex, lines: lines))
        }
        return result
    }

    private struct SnapshotBox: @unchecked Sendable {
        let value: MKMapSnapshotter.Snapshot?
    }

    private final class SnapshotContinuation: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<SnapshotBox, Never>?
        private var result: SnapshotBox?
        private var hasResult = false

        func install(_ continuation: CheckedContinuation<SnapshotBox, Never>) {
            lock.lock()
            if hasResult, let result {
                lock.unlock()
                continuation.resume(returning: result)
            } else {
                self.continuation = continuation
                lock.unlock()
            }
        }

        func resume(_ result: SnapshotBox) {
            lock.lock()
            guard !hasResult else { lock.unlock(); return }
            hasResult = true
            self.result = result
            let continuation = continuation
            self.continuation = nil
            lock.unlock()
            continuation?.resume(returning: result)
        }
    }

    /// The snapshot raster already includes the export scale. Keep the line
    /// and its contrast edge at the same apparent width in the preview and PNG.
    @MainActor
    static func strokeRoute(in context: CGContext, color: UIColor, dark: Bool, scale: CGFloat) {
        guard let path = context.path else { return }
        let casing = dark ? UIColor.black : UIColor.white
        context.setStrokeColor(casing.withAlphaComponent(0.85).cgColor)
        context.setLineWidth(5 * scale)
        context.strokePath()
        context.addPath(path)
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(3 * scale)
        context.strokePath()
    }

    @MainActor
    static func render(
        geometry: Geometry,
        fallback: MKCoordinateRegion?,
        colorScheme: ColorScheme,
        size: CGSize = CGSize(width: 736, height: 736),
        zoom: Double = 1,
        name: String? = nil,
        minimumSpan: Double = 1_000_000,
        routeScale: CGFloat = 1,
        railRegion: String? = nil,
        poster: JourneyPoster? = nil
    ) async -> UIImage? {
        let bounds = geometry.bounds
        let options = MKMapSnapshotter.Options()
        options.size = size
        options.traitCollection = UITraitCollection(
            userInterfaceStyle: colorScheme == .dark ? .dark : .light)
        if poster != nil {
            let style = MKStandardMapConfiguration(emphasisStyle: .muted)
            style.pointOfInterestFilter = .excludingAll
            options.preferredConfiguration = style
            options.traitCollection = options.traitCollection.modifyingTraits { $0.displayScale = 1 }
        }
        let baseRect: MKMapRect
        if let fallback {
            baseRect = MapProjection.mapRect(of: fallback)
        } else if !bounds.isNull {
            baseRect = bounds
        } else {
            return placeholder(size: size, colorScheme: colorScheme, name: name)
        }
        let top = poster.map { JourneyPoster.topInset * size.height / $0.mapSize.height } ?? 0
        let height = max(1, size.height - top)
        var fittedRect = fitted(
            baseRect, aspect: size.width / height, zoom: zoom, minimumSpan: minimumSpan)
        let extra = fittedRect.height * top / height
        fittedRect.origin.y -= extra
        fittedRect.size.height += extra
        options.mapRect = fittedRect

        let snapshotSize = options.size
        let mapRect = options.mapRect
        let snapshotter = MKMapSnapshotter(options: options)
        let resumeOnce = SnapshotContinuation()
        let result: SnapshotBox = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                resumeOnce.install(continuation)
                guard !Task.isCancelled else {
                    snapshotter.cancel()
                    resumeOnce.resume(SnapshotBox(value: nil))
                    return
                }
                snapshotter.start(with: .main) { snapshot, _ in
                    resumeOnce.resume(SnapshotBox(value: snapshot))
                }
            }
        } onCancel: {
            snapshotter.cancel()
            resumeOnce.resume(SnapshotBox(value: nil))
        }
        guard !Task.isCancelled else { return nil }
        guard let snapshot = result.value else {
            return poster != nil ? nil : placeholder(size: snapshotSize, colorScheme: colorScheme, name: name)
        }

        let rails = await networkLines(region: railRegion, in: mapRect)
        guard !Task.isCancelled else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: snapshotSize, format: format).image { context in
            snapshot.image.draw(in: CGRect(origin: .zero, size: snapshotSize))
            let cg = context.cgContext
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            if !rails.isEmpty {
                let tone = colorScheme == .dark ? UIColor.white : UIColor.black
                cg.setStrokeColor(tone.withAlphaComponent(0.34).cgColor)
                cg.setLineWidth(max(1, size.width / 430))
                cg.beginPath()
                for line in rails {
                    guard let start = line.first else { continue }
                    cg.move(to: snapshot.point(for: start))
                    for coordinate in line.dropFirst() { cg.addLine(to: snapshot.point(for: coordinate)) }
                }
                cg.strokePath()
            }
            if let poster {
                poster.draw(geometry, on: snapshot, context: cg, size: snapshotSize)
                return
            }
            for ride in geometry.routes {
                guard let color = UIColor(railHex: ride.colorHex) else { continue }
                // Each proven span is a separate path. Gaps never get a straight connector.
                cg.beginPath()
                for line in ride.lines {
                    guard let start = line.first else { continue }
                    cg.move(to: snapshot.point(for: start))
                    for coordinate in line.dropFirst() {
                        cg.addLine(to: snapshot.point(for: coordinate))
                    }
                }
                strokeRoute(in: cg, color: color, dark: colorScheme == .dark, scale: routeScale)
            }
            if let name {
                let font = UIFont.systemFont(ofSize: max(12, min(size.width, size.height) / 24),
                                             weight: .semibold)
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: colorScheme == .dark ? UIColor.white : UIColor.label,
                ]
                let measured = (name as NSString).size(withAttributes: attributes)
                let inset = max(10, min(size.width, size.height) / 40)
                let rect = CGRect(x: inset, y: inset,
                                  width: measured.width + inset * 1.4,
                                  height: measured.height + inset)
                cg.setFillColor((colorScheme == .dark
                    ? UIColor.black.withAlphaComponent(0.76)
                    : UIColor.systemBackground.withAlphaComponent(0.86)).cgColor)
                cg.addPath(UIBezierPath(roundedRect: rect, cornerRadius: rect.height / 2).cgPath)
                cg.fillPath()
                (name as NSString).draw(at: CGPoint(x: rect.minX + inset * 0.7,
                                                    y: rect.minY + inset * 0.5),
                                        withAttributes: attributes)
            }
        }
    }

    /// Only the current physical network inside the journey's map frame.
    /// Cull and simplify before projecting onto the snapshot on the UI thread.
    @concurrent static func networkLines(region: String?, in rect: MKMapRect) async -> [[CLLocationCoordinate2D]] {
        guard let region, !rect.isNull, let pack = RailPackStore.shared.entry(for: region)?.pack else { return [] }
        let bounds = Rect2(minX: rect.minX, minY: rect.minY, maxX: rect.maxX, maxY: rect.maxY)
        let lod = rect.width > 500_000 ? 0 : 1
        var result: [[CLLocationCoordinate2D]] = []
        for slot in 0..<pack.nSecSlots {
            guard !Task.isCancelled else { return [] }
            guard pack.hasSection(slot), pack.sectionBounds(slot).intersects(bounds) else { continue }
            let points = pack.alignedSubPolyline(sec: slot, loCm: 0,
                hiCm: Int(pack.sectionLengthCm(Int32(slot))), reversed: false, lod: lod)
            if points.count > 1 {
                result.append(points.map { MKMapPoint(x: $0.x, y: $0.y).coordinate })
            }
        }
        return result
    }

    private static func placeholder(
        size: CGSize, colorScheme: ColorScheme, name: String?
    ) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let traits = UITraitCollection(
            userInterfaceStyle: colorScheme == .dark ? .dark : .light)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.systemBackground.resolvedColor(with: traits).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.secondarySystemFill.resolvedColor(with: traits).setFill()
            let inset = max(8, min(size.width, size.height) * 0.08)
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size).insetBy(
                dx: inset, dy: inset), cornerRadius: inset).fill()
            guard let name, !name.isEmpty else { return }
            let font = UIFont.systemFont(
                ofSize: max(13, min(size.width, size.height) / 18), weight: .semibold)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: UIColor.label.resolvedColor(with: traits),
            ]
            let measured = (name as NSString).size(withAttributes: attributes)
            (name as NSString).draw(
                at: CGPoint(x: (size.width - measured.width) / 2,
                            y: (size.height - measured.height) / 2),
                withAttributes: attributes)
        }
    }

    /// `minimumSpan` keeps a region map from zooming into one station; a
    /// share card passes a small one so a 40-minute ride fills its frame.
    private static func fitted(
        _ rect: MKMapRect, aspect: CGFloat, zoom: Double, minimumSpan: Double
    ) -> MKMapRect {
        let margin = minimumSpan < 1_000_000 ? 1.3 : 1
        var width = max(rect.width * margin, minimumSpan)
        var height = max(rect.height * margin, minimumSpan)
        let current = width / height
        if current < aspect { width = height * aspect } else { height = width / aspect }
        let scale = 1 / min(max(zoom, 0.75), 2)
        return MKMapRect(x: rect.midX - width * scale / 2, y: rect.midY - height * scale / 2,
                         width: width * scale, height: height * scale)
    }
}

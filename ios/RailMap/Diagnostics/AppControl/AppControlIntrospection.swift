#if DEBUG
import CoreLocation
import MapKit
import RailCore
import RailPresentation
import TransitCore
import simd

/// The three read-only introspection commands (`hitTest`, `visibleFeatures`,
/// `markers`): what is DRAWN under a point / in view, answered from geometry
/// rather than from MapKit annotations.
///
/// Source of truth, in order:
/// 1. The Metal host's held `StyleFrame` (+ its `RenderCoordinator` and the
///    layout camera): station-marker icon centres, displaced lane
///    centrelines (`RibbonCenterlines.Cache`), animator alphas, and the
///    coordinator's own `hitTest` for the authoritative best hit.
/// 2. Fallback when no frame is held (no Metal device, packs not yet
///    landed): `RailNetworkStore`'s drawn lines/stations — canonical
///    centrelines, so a line distance is to the un-displaced centreline and
///    the line's `lane` offset (pt) is reported beside it; marker alpha is
///    `null` (the fallback has no animator).
///
/// Ride segments come from `RiddenRouteStore`'s drawn rides in both paths.
/// Nothing here answers a tap or changes a selection: `tapMap` remains the
/// (mutating, isolated-store-only) tap answer.
@MainActor
extension AppControlHost {
    /// One held Metal frame: the frame the host last prepared, its
    /// coordinator and that frame's level. Read through `Mirror` because the
    /// host keeps these `private` and its file is under parallel edit; this
    /// is DEBUG-only read access, and any shape change degrades to the
    /// network-store fallback below instead of failing to compile.
    struct HeldFrame {
        var frame: StyleFrame
        var coordinator: RenderCoordinator
        var camera: CameraState
        var level: RenderCoordinator.Level
    }

    func heldFrame() -> HeldFrame? {
        guard let mapView = stores?.controller.mapView,
              let hostView = mapView.superview as? MetalRailHostView,
              let held = hostView.debugHeldFrame,
              let level = held.coordinator.level(for: held.frame)
        else { return nil }
        return HeldFrame(frame: held.frame, coordinator: held.coordinator, camera: held.frame.camera, level: level)
    }

    /// Icon centre in map points. The formula is `LabelLayout.iconCentre`'s
    /// (TransitCore keeps it internal): anchor + centre direction scaled
    /// px → pt → mp.
    private func iconCentreMP(_ marker: StationMarker, camera: CameraState) -> Vec2 {
        let direction = Vec2(Double(marker.centerDirection.x), Double(marker.centerDirection.y))
        return marker.anchor + direction * (Double(marker.centerPx) / camera.contentScale * camera.mapPointsPerPoint)
    }

    private func latLon(_ mp: Vec2) -> (lat: Double, lon: Double) {
        (lat: Geo.latitudeDegrees(mapY: mp.y), lon: mp.x / Geo.worldMapPoints * 360 - 180)
    }

    private func num(_ value: Double, _ places: Double = 100) -> AppControlJSON {
        .number((value * places).rounded() / places)
    }

    private func coordinateJSON(lat: Double, lon: Double) -> AppControlJSON {
        ["lat": num(lat, 1e6), "lon": num(lon, 1e6)]
    }

    private func cameraJSON(_ mapView: MKMapView) -> AppControlJSON {
        [
            "lat": num(mapView.centerCoordinate.latitude, 1e6),
            "lon": num(mapView.centerCoordinate.longitude, 1e6),
            "zoom": num(MapProjection.zoomLevel(of: mapView)),
        ]
    }

    /// The same nearest compiled section per visible trip as an actual tap.
    private func tripHits(target: CGPoint, tolerancePt: Double, limit: Int, mapView: MKMapView) -> [AppControlJSON] {
        guard let host = mapView.superview as? MetalRailHostView else { return [] }
        return host.hitTestTrips(at: target, tolerancePt: tolerancePt).prefix(limit).map { hit in
            ["id": .string(hit.id), "segmentIndex": .number(Double(hit.segment)),
             "distancePt": num(hit.distance, 10)]
        }
    }

    private static func pointSegmentDistance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let length2 = dx * dx + dy * dy
        let t = length2 > 0 ? min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / length2, 0), 1) : 0
        let x = a.x + dx * t - p.x, y = a.y + dy * t - p.y
        return (x * x + y * y).squareRoot()
    }

    // MARK: hitTest

    func hitTest(_ target: AppControlMapPoint, tolerancePt: Double, limit: Int) throws -> AppControlJSON {
        guard let stores, let mapView = stores.controller.mapView else {
            throw AppControlError.unavailable("map not mounted")
        }
        let trips: [AppControlJSON]
        switch target {
        case .view(let x, let y):
            trips = tripHits(target: CGPoint(x: x, y: y), tolerancePt: tolerancePt, limit: limit, mapView: mapView)
        case .coordinate(let lat, let lon):
            let point = mapView.convert(CLLocationCoordinate2D(latitude: lat, longitude: lon), toPointTo: mapView)
            trips = tripHits(target: point, tolerancePt: tolerancePt, limit: limit, mapView: mapView)
        }
        if let held = heldFrame() {
            return hitTestHeld(held, target, tolerancePt: tolerancePt, limit: limit, mapView: mapView, trips: trips)
        }
        return hitTestFallback(target, tolerancePt: tolerancePt, limit: limit, mapView: mapView, trips: trips, stores: stores)
    }

    private func hitTestHeld(
        _ held: HeldFrame, _ target: AppControlMapPoint, tolerancePt: Double, limit: Int,
        mapView: MKMapView, trips: [AppControlJSON]
    ) -> AppControlJSON {
        let frame = held.frame, camera = held.camera, graph = held.level.graph
        let targetMP: Vec2
        let targetView: Vec2
        switch target {
        case .view(let x, let y):
            targetView = Vec2(x, y)
            targetMP = camera.map(targetView)
        case .coordinate(let lat, let lon):
            targetMP = Geo.mapPoint(lon: lon, lat: lat)
            targetView = camera.view(targetMP)
        }

        var stations: [(distance: Double, json: AppControlJSON)] = []
        for marker in frame.displayMarkers where graph.stations.indices.contains(marker.station) {
            let record = graph.stations[marker.station]
            let centre = iconCentreMP(marker, camera: camera)
            let view = camera.view(centre)
            let distance = simd_length(view - targetView)
            let radiusPt = Double(marker.radiusPx) / camera.contentScale
            guard distance <= tolerancePt || distance <= radiusPt else { continue }
            let centreLatLon = latLon(centre)
            stations.append((distance, [
                "id": .string(record.id), "name": .string(record.name), "nameEn": .string(record.nameEn),
                "centre": coordinateJSON(lat: centreLatLon.lat, lon: centreLatLon.lon),
                "distancePt": num(distance, 10), "radiusPt": num(radiusPt, 10),
                // The renderer alphas icons by labelKey (StationIconRenderer.alphas).
                "alpha": num(Double(held.coordinator.alpha(marker.labelKey)), 1000),
                "lines": .array(Array(Set(marker.dots.compactMap { dot in
                    dot.line.flatMap { graph.lines.indices.contains($0) ? graph.lines[$0].id : nil }
                })).sorted().map { .string($0) }),
            ]))
        }

        // Displaced lane centrelines: a link only competes when its
        // undisplaced bounding box reaches within the tolerance, then the
        // ribbon cache's displaced polyline for each of its slots gives the
        // distance to that lane's centreline.
        var lines: [(distance: Double, json: AppControlJSON)] = []
        let cache = held.coordinator.ribbonCache(for: frame)
        let layout = frame.layout
        let toleranceMP = tolerancePt * camera.mapPointsPerPoint
        for (linkIndex, link) in graph.links.enumerated() where layout.links.indices.contains(linkIndex) {
            let linkLayout = layout.links[linkIndex]
            guard !linkLayout.slots.isEmpty else { continue }
            var box = Rect2.null
            for point in link.mapPoints { box = box.union(point) }
            guard box.insetBy(-toleranceMP).contains(targetMP) else { continue }
            for (slot, lineIndex) in linkLayout.slots.enumerated() where graph.lines.indices.contains(lineIndex) {
                let polyline = cache?.ribbon(link: linkIndex, preferredLine: lineIndex, camera: camera)
                    ?? RibbonCenterlines.Polyline(points: link.mapPoints)
                let distancePt = polyline.project(targetMP).dist / camera.mapPointsPerPoint
                let halfWidthPt = slot < linkLayout.slotStyles.count ? Double(linkLayout.slotStyles[slot].fill) / 2 : 0
                guard distancePt <= tolerancePt + halfWidthPt else { continue }
                let line = graph.lines[lineIndex]
                lines.append((distancePt, [
                    "id": .string(line.id), "name": .string(line.name), "nameEn": .string(line.nameEn),
                    "distancePt": num(distancePt, 10), "halfWidthPt": num(halfWidthPt, 10),
                ]))
            }
        }
        // One entry per line: the closest lane wins.
        var bestLineByID: [String: (distance: Double, json: AppControlJSON)] = [:]
        for entry in lines {
            let id = entry.json.object?["id"]?.string ?? ""
            if let existing = bestLineByID[id], existing.distance <= entry.distance { continue }
            bestLineByID[id] = entry
        }

        let best: AppControlJSON
        if let hit = held.coordinator.hitTest(
            viewPoint: targetView, camera: camera, frame: frame, tolerancePt: tolerancePt)
        {
            switch hit {
            case .station(let id): best = ["kind": "station", "id": .string(id)]
            case .line(let id): best = ["kind": "line", "id": .string(id)]
            }
        } else { best = .null }

        var result: [String: AppControlJSON] = [
            "source": "held-frame",
            "tolerancePt": num(tolerancePt, 10),
            "best": best,
            "stations": .array(stations.sorted { $0.distance < $1.distance }.prefix(limit).map(\.json)),
            "lines": .array(bestLineByID.values.sorted { $0.distance < $1.distance }.prefix(limit).map(\.json)),
            "trips": .array(trips),
            "camera": cameraJSON(mapView),
            "tileZoom": frame.tileZoom.map { .number(Double($0)) } ?? .null,
        ]
        switch target {
        case .view(let x, let y):
            result["point"] = ["x": num(x, 10), "y": num(y, 10)]
        case .coordinate(let lat, let lon):
            result["point"] = coordinateJSON(lat: lat, lon: lon)
        }
        return .object(result)
    }

    /// No held Metal frame: nearest drawn stations and lines from
    /// `RailNetworkStore`, distances in view points to the canonical
    /// centrelines (the `lanePt` field is the line's screen-space lane
    /// offset, not applied to the distance).
    private func hitTestFallback(
        _ target: AppControlMapPoint, tolerancePt: Double, limit: Int,
        mapView: MKMapView, trips: [AppControlJSON], stores: Stores
    ) -> AppControlJSON {
        let targetPoint: CGPoint
        let targetCoordinate: CLLocationCoordinate2D
        switch target {
        case .view(let x, let y):
            targetPoint = CGPoint(x: x, y: y)
            targetCoordinate = mapView.convert(targetPoint, toCoordinateFrom: mapView)
        case .coordinate(let lat, let lon):
            targetCoordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            targetPoint = mapView.convert(targetCoordinate, toPointTo: mapView)
        }
        let network = stores.network
        let stations = network.mapStations.isEmpty ? network.stations : network.mapStations
        let lines = network.mapLines.isEmpty ? network.lines : network.mapLines

        var stationHits: [(distance: Double, json: AppControlJSON)] = []
        for station in stations {
            let point = mapView.convert(
                CLLocationCoordinate2D(latitude: station.coordinate.lat, longitude: station.coordinate.lon),
                toPointTo: mapView)
            let distance = hypot(point.x - targetPoint.x, point.y - targetPoint.y)
            guard distance <= tolerancePt else { continue }
            stationHits.append((distance, [
                "id": .string(station.stationCode), "name": .string(station.name),
                "nameRoma": .string(station.nameRoma), "lineID": .string(station.lineID),
                "centre": coordinateJSON(lat: station.coordinate.lat, lon: station.coordinate.lon),
                "distancePt": num(distance, 10), "alpha": .null,
            ]))
        }

        let metresPerPoint = mapView.visibleMapRect.size.width / max(mapView.bounds.width, 1)
        let centre = MKMapPoint(targetCoordinate)
        let half = tolerancePt * metresPerPoint
        let query = MKMapRect(x: centre.x - half, y: centre.y - half, width: half * 2, height: half * 2)
        var lineHits: [(distance: Double, json: AppControlJSON)] = []
        for line in lines where line.mapRect.intersects(query) {
            var best = Double.infinity
            for interval in line.intervals {
                for index in 1..<max(interval.count, 1) {
                    let a = mapView.convert(
                        CLLocationCoordinate2D(latitude: interval[index - 1].lat, longitude: interval[index - 1].lon),
                        toPointTo: mapView)
                    let b = mapView.convert(
                        CLLocationCoordinate2D(latitude: interval[index].lat, longitude: interval[index].lon),
                        toPointTo: mapView)
                    best = min(best, Self.pointSegmentDistance(targetPoint, a, b))
                }
            }
            guard best <= tolerancePt else { continue }
            lineHits.append((best, [
                "id": .string(line.lineID), "name": .string(line.name),
                "distancePt": num(best, 10), "lanePt": num(line.lane, 10),
            ]))
        }
        var bestLineByID: [String: (distance: Double, json: AppControlJSON)] = [:]
        for entry in lineHits {
            let id = entry.json.object?["id"]?.string ?? ""
            if let existing = bestLineByID[id], existing.distance <= entry.distance { continue }
            bestLineByID[id] = entry
        }

        let nearestStation = stationHits.min { $0.distance < $1.distance }
        let nearestLine = bestLineByID.values.min { $0.distance < $1.distance }
        let best: AppControlJSON
        if let nearestStation, nearestLine == nil || nearestStation.distance <= nearestLine!.distance {
            best = ["kind": "station", "id": nearestStation.json.object?["id"] ?? .null]
        } else if let nearestLine {
            best = ["kind": "line", "id": nearestLine.json.object?["id"] ?? .null]
        } else { best = .null }

        var result: [String: AppControlJSON] = [
            "source": "network-store-fallback",
            "tolerancePt": num(tolerancePt, 10),
            "best": best,
            "stations": .array(stationHits.sorted { $0.distance < $1.distance }.prefix(limit).map(\.json)),
            "lines": .array(bestLineByID.values.sorted { $0.distance < $1.distance }.prefix(limit).map(\.json)),
            "trips": .array(trips),
            "camera": cameraJSON(mapView),
        ]
        switch target {
        case .view(let x, let y):
            result["point"] = ["x": num(x, 10), "y": num(y, 10)]
        case .coordinate(let lat, let lon):
            result["point"] = coordinateJSON(lat: lat, lon: lon)
        }
        return .object(result)
    }

    // MARK: visibleFeatures

    func visibleFeatures(limit: Int) throws -> AppControlJSON {
        guard let stores, let mapView = stores.controller.mapView else {
            throw AppControlError.unavailable("map not mounted")
        }
        if let held = heldFrame() {
            let graph = held.level.graph
            let rect = held.camera.visibleMapRect
            var stationItems: [AppControlJSON] = []
            var stationCount = 0
            for record in graph.stations where rect.contains(record.point) {
                stationCount += 1
                if stationItems.count < limit {
                    let at = latLon(record.point)
                    stationItems.append([
                        "id": .string(record.id), "name": .string(record.name), "nameEn": .string(record.nameEn),
                        "centre": coordinateJSON(lat: at.lat, lon: at.lon),
                        "lines": .array(record.lines.compactMap {
                            graph.lines.indices.contains($0) ? graph.lines[$0].id : nil
                        }.map { .string($0) }),
                    ])
                }
            }
            var lineIDs: [String: String] = [:]   // id -> name
            for (linkIndex, link) in graph.links.enumerated()
            where held.frame.layout.links.indices.contains(linkIndex)
                && !held.frame.layout.links[linkIndex].slots.isEmpty
            {
                var box = Rect2.null
                for point in link.mapPoints { box = box.union(point) }
                guard box.intersects(rect) else { continue }
                for lineIndex in held.frame.layout.links[linkIndex].slots
                where graph.lines.indices.contains(lineIndex) {
                    let line = graph.lines[lineIndex]
                    lineIDs[line.id] = line.name
                }
            }
            let lineItems = lineIDs.keys.sorted().prefix(limit).map { id -> AppControlJSON in
                ["id": .string(id), "name": .string(lineIDs[id] ?? "")]
            }
            return [
                "source": "held-frame",
                "camera": cameraJSON(mapView),
                "tileZoom": held.frame.tileZoom.map { .number(Double($0)) } ?? .null,
                "stations": ["count": .number(Double(stationCount)), "items": .array(stationItems),
                             "truncated": .bool(stationCount > limit)],
                "lines": ["count": .number(Double(lineIDs.count)), "items": .array(lineItems),
                          "truncated": .bool(lineIDs.count > limit)],
                "markersInRect": .number(Double(held.frame.displayMarkers.count {
                    rect.contains(iconCentreMP($0, camera: held.camera))
                })),
            ]
        }

        let network = stores.network
        let rect = mapView.visibleMapRect
        let stations = network.mapStations.isEmpty ? network.stations : network.mapStations
        let lines = network.mapLines.isEmpty ? network.lines : network.mapLines
        var stationItems: [AppControlJSON] = []
        var stationCount = 0
        for station in stations {
            let point = MKMapPoint(CLLocationCoordinate2D(latitude: station.coordinate.lat, longitude: station.coordinate.lon))
            guard rect.contains(point) else { continue }
            stationCount += 1
            if stationItems.count < limit {
                stationItems.append([
                    "id": .string(station.stationCode), "name": .string(station.name),
                    "centre": coordinateJSON(lat: station.coordinate.lat, lon: station.coordinate.lon),
                    "lines": [.string(station.lineID)],
                ])
            }
        }
        var lineItems: [AppControlJSON] = []
        var lineCount = 0
        var seenLineIDs: Set<String> = []
        for line in lines where line.mapRect.intersects(rect) && seenLineIDs.insert(line.lineID).inserted {
            lineCount += 1
            if lineItems.count < limit {
                lineItems.append(["id": .string(line.lineID), "name": .string(line.name)])
            }
        }
        return [
            "source": "network-store-fallback",
            "camera": cameraJSON(mapView),
            "stations": ["count": .number(Double(stationCount)), "items": .array(stationItems),
                         "truncated": .bool(stationCount > limit)],
            "lines": ["count": .number(Double(lineCount)), "items": .array(lineItems),
                      "truncated": .bool(lineCount > limit)],
        ]
    }

    // MARK: markers

    func markers(limit: Int) throws -> AppControlJSON {
        guard let stores, let mapView = stores.controller.mapView else {
            throw AppControlError.unavailable("map not mounted")
        }
        if let held = heldFrame() {
            let graph = held.level.graph
            var items: [AppControlJSON] = []
            var truncated = false
            for marker in held.frame.displayMarkers {
                guard graph.stations.indices.contains(marker.station) else { continue }
                if items.count >= limit { truncated = true; break }
                let record = graph.stations[marker.station]
                let centre = latLon(iconCentreMP(marker, camera: held.camera))
                let anchor = latLon(marker.anchor)
                // The label centre can lie between multiple dots. Report each
                // drawn lane's map position before Metal's final pixel snap.
                let dots: [AppControlJSON] = marker.dots.map { dot in
                    let base = dot.base ?? marker.anchor
                    let direction = Vec2(Double(dot.direction.x), Double(dot.direction.y))
                    let scale = Double(dot.extentPx) / held.camera.contentScale * held.camera.mapPointsPerPoint
                    let position = latLon(base + direction * scale)
                    let line = dot.line.flatMap { graph.lines.indices.contains($0) ? graph.lines[$0].id : nil }
                    return ["line": line.map { .string($0) } ?? .null,
                            "centre": coordinateJSON(lat: position.lat, lon: position.lon)]
                }
                items.append([
                    "id": .string(record.id), "name": .string(record.name), "nameEn": .string(record.nameEn),
                    "dots": .array(dots),
                    "centre": coordinateJSON(lat: centre.lat, lon: centre.lon),
                    "anchor": coordinateJSON(lat: anchor.lat, lon: anchor.lon),
                    "alpha": num(Double(held.coordinator.alpha(marker.labelKey)), 1000),
                    "radiusPt": num(Double(marker.radiusPx) / held.camera.contentScale, 10),
                    "key": .string(marker.key),
                    "lines": .array(Array(Set(marker.dots.compactMap { dot in
                        dot.line.flatMap { graph.lines.indices.contains($0) ? graph.lines[$0].id : nil }
                    })).sorted().map { .string($0) }),
                ])
            }
            return [
                "source": "held-frame",
                "count": .number(Double(held.frame.displayMarkers.count)),
                "truncated": .bool(truncated),
                "holdingDots": .bool(held.frame.holdingDots),
                "tileZoom": held.frame.tileZoom.map { .number(Double($0)) } ?? .null,
                "camera": cameraJSON(mapView),
                "markers": .array(items),
            ]
        }

        let network = stores.network
        let stations = network.mapStations.isEmpty ? network.stations : network.mapStations
        let rect = mapView.visibleMapRect
        var items: [AppControlJSON] = []
        for station in stations {
            let point = MKMapPoint(CLLocationCoordinate2D(latitude: station.coordinate.lat, longitude: station.coordinate.lon))
            guard rect.contains(point), items.count < limit else { continue }
            items.append([
                "id": .string(station.stationCode), "name": .string(station.name),
                "centre": coordinateJSON(lat: station.coordinate.lat, lon: station.coordinate.lon),
                "alpha": .null, "lines": [.string(station.lineID)],
            ])
        }
        return [
            "source": "network-store-fallback",
            "count": .number(Double(items.count)),
            "truncated": .bool(false),
            "camera": cameraJSON(mapView),
            "markers": .array(items),
        ]
    }
}
#endif

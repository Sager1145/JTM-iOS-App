import Foundation
import Metal
import Testing
import TransitCore
@testable import RailMetal

struct ZoomOverlayTests {
    private let camera = CameraState(center: .zero, mapPointsPerPoint: 1, viewportPt: Vec2(96, 96), contentScale: 1)

    @Test func projectionTracksScalePanAndRotation() {
        let uv = Vec2(0.75, 0.5)
        let point = camera.map(uv * camera.viewportPt)
        var live = camera
        live.mapPointsPerPoint = 0.75
        live.center = Vec2(4, 8)
        live.axisX = Vec2(0, 1)
        let clip = ZoomOverlay.clipPoint(uv, from: camera, to: live)
        let screen = Vec2(1 + Double(clip.x), 1 - Double(clip.y)) * live.viewportPt / 2
        #expect(abs(screen.x - live.view(point).x) < 0.001)
        #expect(abs(screen.y - live.view(point).y) < 0.001)
        #expect(ZoomOverlay.weight(elapsed: 0, zoomDelta: 0) == 1)
        #expect(ZoomOverlay.weight(elapsed: 0.11, zoomDelta: 0) == 0.5)
        #expect(ZoomOverlay.weight(elapsed: 0.22, zoomDelta: 0) == 0)
        #expect(ZoomOverlay.weight(elapsed: 0.02, zoomDelta: -1) == 0)
    }

    @Test func networkLevelChangesButFractionalUpdatesDoNotRestartTheFade() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let renderer = try MetalRailRenderer(device: device)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: renderer.pixelFormat,
                                                                  width: 96, height: 96, mipmapped: false)
        descriptor.usage = .renderTarget
        let target = try #require(device.makeTexture(descriptor: descriptor))
        func draw(_ time: Double, _ tile: Int, _ zoom: Double, revision: Int = 0) throws -> Bool {
            var live = camera
            live.mapPointsPerPoint = Geo.worldMapPoints / (256 * pow(2.0, zoom))
            let frame = StyleFrame(revision: revision, zoom: StyleZoom(camera: live), tileZoom: tile,
                camera: live, state: .browse, lineStyles: [],
                layout: LayoutResult(links: [], offsets: .init(), endNormals: .init(),
                                     junctionSlots: .init(), collapsedPieces: []),
                tiles: [:], drawItems: [], markers: [], buildMilliseconds: 0)
            let cb = try #require(renderer.commandQueue.makeCommandBuffer())
            let ok = renderer.encodeOverDrawable(target, commandBuffer: cb, frame: frame, camera: live,
                markerAlpha: { _ in 1 }, filter: DrawFilter(), zoomTime: time)
            try #require(ok)
            cb.commit()
            cb.waitUntilCompleted()
            try #require(cb.status == .completed)
            return renderer.isZoomTransitionActive
        }
        #expect(try !draw(0, 14, 15.9))
        #expect(try !draw(0.1, 14, 15.96))
        #expect(try draw(0.2, 14, 16.03))
        #expect(try draw(0.3, 14, 16.08))
        #expect(try !draw(0.43, 14, 16.1))
        #expect(try draw(0.5, 15, 16.1))
        #expect(try !draw(0.6, 14, 15.9, revision: 1))
    }

    private func mesh(_ y: Float) -> TripMesh {
        var vertices: [TripVertex] = []
        var indices: [UInt32] = []
        for offset in [0, y] {
            TripTess.ribbon([SIMD2(-32, offset), SIMD2(32, offset)], widthKind: .unselectedCore,
                            dashKind: .solid, color: SIMD4(1, 0, 0, 1), into: &vertices, indices: &indices)
        }
        let dot = TripMarkerInstance(anchor: SIMD2(0, y * 2), role: TripMarkerInstance.roleTerminal,
                                     isSelected: false, minZoom: 0, baseAlpha: 1)
        return TripMesh(vertices, indices: indices, markers: [dot])
    }

    @Test func tripDotsHaveOneOutlineAtOverviewAndStreetScale() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let renderer = try MetalRailRenderer(device: device, pixelFormat: .bgra8Unorm)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: renderer.pixelFormat,
                                                                  width: 96, height: 96, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        let target = try #require(device.makeTexture(descriptor: descriptor))
        for scale in [1.0, 2.0, 3.0] {
            for zoom in [4.0, 7.5, 17.0] {
                let live = CameraState(center: .zero, mapPointsPerPoint: Geo.worldMapPoints / (512 * pow(2, zoom)),
                                       viewportPt: Vec2(96, 96) / scale, contentScale: scale)
                for role in [TripMarkerInstance.roleTerminal, TripMarkerInstance.roleCall] {
                    let dot = TripMarkerInstance(anchor: .zero, role: role, isSelected: false, minZoom: 0, baseAlpha: 1)
                    renderer.tripMesh = TripMesh([], markers: [dot])
                    let cb = try #require(renderer.commandQueue.makeCommandBuffer())
                    let encoded = renderer.encodeOverDrawable(target, commandBuffer: cb, frame: nil, camera: live,
                        markerAlpha: { _ in 1 }, filter: DrawFilter())
                    try #require(encoded)
                    cb.commit()
                    cb.waitUntilCompleted()
                    try #require(cb.status == .completed)
                    // One radial sweep must go from a white centre to a dark
                    // outline to transparent. A second ring would brighten again.
                    var row = [UInt8](repeating: 0, count: 32 * 4)
                    target.getBytes(&row, bytesPerRow: row.count, from: MTLRegionMake2D(48, 48, 32, 1), mipmapLevel: 0)
                    let red = stride(from: 2, to: row.count, by: 4).map { row[$0] }
                    #expect(red[0] == 255)
                    #expect(zip(red, red.dropFirst()).allSatisfy { $0 >= $1 })
                    #expect((0..<32).contains { Int(row[4 * $0 + 3]) - Int(red[$0]) > 80 })
                    #expect(row.last == 0)
                }
            }
        }
    }

    @Test func renderedDotsAndLinesBlendTogetherAndRetarget() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let renderer = try MetalRailRenderer(device: device, pixelFormat: .bgra8Unorm)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                                                                  width: 96, height: 96, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        let target = try #require(device.makeTexture(descriptor: descriptor))
        let a = mesh(-16), b = mesh(16)
        func sample(_ time: Double?, _ lod: Int) throws -> [Int] {
            renderer.tripMesh = lod == 1 ? a : b
            let cb = try #require(renderer.commandQueue.makeCommandBuffer())
            let ok = renderer.encodeOverDrawable(target, commandBuffer: cb, frame: nil, camera: camera,
                markerAlpha: { _ in 1 }, filter: DrawFilter(), zoomTime: time, tripLOD: lod)
            try #require(ok)
            cb.commit()
            cb.waitUntilCompleted()
            try #require(cb.status == .completed)
            var pixels = [UInt8](repeating: 0, count: 96 * 96 * 4)
            target.getBytes(&pixels, bytesPerRow: 96 * 4, from: MTLRegionMake2D(0, 0, 96, 96), mipmapLevel: 0)
            return [16, 32, 48, 64, 80].map { Int(pixels[($0 * 96 + 48) * 4 + 3]) }
        }
        let initial = try sample(1, 1)
        #expect(initial == [255, 255, 255, 0, 0])
        #expect(try sample(2, 2) == initial)
        let halfway = try sample(2.11, 2)
        #expect(halfway[2] == 255)
        #expect([0, 1, 3, 4].allSatisfy { (126...129).contains(halfway[$0]) })
        #expect(try sample(2.11, 1) == halfway)
        #expect(try sample(2.4, 1) == initial)
        #expect(!renderer.isZoomTransitionActive)
        #expect(try sample(nil, 2) == [0, 0, 255, 255, 255])
        #expect(!renderer.isZoomTransitionActive)
    }
}

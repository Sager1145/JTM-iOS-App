import Foundation
import Metal
import QuartzCore
import simd
import TransitCore

// MetalRailRenderer: single Metal renderer owning all All-Lines + User-Trip + Label pipelines,
// the shared GPU buffer pool (`MetalBufferPool`), and 4× MSAA drawable encoding.
// Draw order: All-Lines ribbons (casing → fill → patterned), All-Lines station dots,
// User-Trip ribbons & instanced SDF station markers, then label sprites.

public enum MetalRailRendererError: Error, CustomStringConvertible {
    case shaderSource(String)
    case function(String)
    case resource(String)

    public var description: String {
        switch self {
        case .shaderSource(let s): return "missing shader source \(s)"
        case .function(let s): return "missing Metal function \(s)"
        case .resource(let s): return "could not create \(s)"
        }
    }
}

public final class MetalRailRenderer {
    public let device: MTLDevice
    public let pixelFormat: MTLPixelFormat
    public let commandQueue: MTLCommandQueue
    public let sampleCount: Int
    public let tileCacheBudgets: TileCacheBudgets

    private let linePipeline: MTLRenderPipelineState
    private let patternedPipeline: MTLRenderPipelineState
    private let nodeColorizedPipeline: MTLRenderPipelineState
    private let nodeRGBPipeline: MTLRenderPipelineState
    private let zoomPipeline: MTLRenderPipelineState
    private var outgoing: ZoomOverlay?
    // Only recycle a completed blend. During an interrupted blend the
    // outgoing texture is still sampled by the capture pass.
    private var idleCapture: MTLTexture?

    private func captureTarget(for view: MTLTexture) -> MTLTexture? {
        let cached = idleCapture
        idleCapture = nil
        if let cached, cached.width == view.width, cached.height == view.height {
            return cached
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: pixelFormat, width: view.width, height: view.height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        return device.makeTexture(descriptor: descriptor)
    }

    private struct Scene {
        let frame: StyleFrame?
        let trips: TripMesh?
        let tripLOD: Int?
        let camera: CameraState

        func changesLevel(from previous: Scene) -> Bool {
            if let a = previous.frame, let b = frame,
               a.tileZoom != b.tileZoom || Int(a.camera.styleZoom) != Int(b.camera.styleZoom) {
                return true
            }
            return previous.tripLOD != nil && tripLOD != nil && previous.tripLOD != tripLOD
        }
    }
    private var lastScene: Scene?
    public var isZoomTransitionActive: Bool { outgoing != nil }

    public func resetZoomTransition() {
        lastScene = nil
        outgoing = nil
        idleCapture = nil
    }

    private let buffers: RibbonBuffers
    private let icons: StationIconRenderer
    private let sprites: SpriteRenderer
    private let tripLayer: TripLayer
    private let bufferPool: MetalBufferPool

    /// The trip layer's zoom-independent GPU buffers; drawn above All-Lines ribbons/dots, below labels.
    public var tripMesh: TripMesh? {
        didSet { tripLayer.pending = nil }
    }

    public func installTripMesh(_ prepared: PreparedTripMesh) {
        tripMesh = prepared.mesh
        if prepared.device === device, !prepared.mesh.isEmpty {
            tripLayer.pending = prepared
        }
    }

    static func shaderSource(_ name: String) throws -> String {
        guard let url = Bundle.module.url(forResource: name, withExtension: "metal", subdirectory: "Shaders")
                ?? Bundle.module.url(forResource: name, withExtension: "metal"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { throw MetalRailRendererError.shaderSource("\(name).metal") }
        return text
    }

    static func makeLibrary(device: MTLDevice, shader name: String) throws -> MTLLibrary {
        try device.makeLibrary(source: shaderSource(name), options: nil)
    }

    public init(device: MTLDevice, pixelFormat: MTLPixelFormat = .bgra8Unorm_srgb, sampleCount: Int = 4,
                tileCacheBudgets: TileCacheBudgets = .standard) throws {
        self.device = device
        self.pixelFormat = pixelFormat
        self.sampleCount = sampleCount
        self.tileCacheBudgets = tileCacheBudgets
        guard let q = device.makeCommandQueue() else { throw MetalRailRendererError.resource("command queue") }
        commandQueue = q

        let line = try Self.makeLibrary(device: device, shader: "TransitLine")
        let node = try Self.makeLibrary(device: device, shader: "TransitNode")
        zoomPipeline = try ZoomOverlay.pipeline(device: device, library: node, format: pixelFormat, samples: sampleCount)
        let vd = Self.ribbonVertexDescriptor()
        linePipeline = try MetalPipelineFactory.makePipeline(
            device: device,
            vertex: try MetalPipelineFactory.function(line, "transitLine_vertex"),
            fragment: try MetalPipelineFactory.function(line, "transitLine_fragment"),
            pixelFormat: pixelFormat, sampleCount: sampleCount, vertexDescriptor: vd)
        patternedPipeline = try MetalPipelineFactory.makePipeline(
            device: device,
            vertex: try MetalPipelineFactory.function(line, "transitLinePatterned_vertex"),
            fragment: try MetalPipelineFactory.function(line, "transitLinePatterned_fragment"),
            pixelFormat: pixelFormat, sampleCount: sampleCount, vertexDescriptor: vd)
        let nodeVertex = try MetalPipelineFactory.function(node, "transitNode_vertex")
        nodeColorizedPipeline = try MetalPipelineFactory.makePipeline(
            device: device, vertex: nodeVertex,
            fragment: try MetalPipelineFactory.function(node, "transitNodeColorized_fragment"),
            pixelFormat: pixelFormat, sampleCount: sampleCount)
        nodeRGBPipeline = try MetalPipelineFactory.makePipeline(
            device: device, vertex: nodeVertex,
            fragment: try MetalPipelineFactory.function(node, "transitNodeRGB_fragment"),
            pixelFormat: pixelFormat, sampleCount: sampleCount)

        bufferPool = MetalBufferPool(device: device)
        buffers = try RibbonBuffers(device: device, gpuBytes: tileCacheBudgets.gpuBytes)
        icons = StationIconRenderer(device: device)
        sprites = try SpriteRenderer(device: device, pixelFormat: pixelFormat, sampleCount: sampleCount)
        tripLayer = try TripLayer(device: device, library: Self.makeLibrary(device: device, shader: "TripLine"),
                                  pixelFormat: pixelFormat, sampleCount: sampleCount)
    }

    static func ribbonVertexDescriptor() -> MTLVertexDescriptor {
        let d = MTLVertexDescriptor()
        let attrs: [(MTLVertexFormat, Int)] = [(.ushort2Normalized, 0), (.short2Normalized, 4), (.short2Normalized, 8),
                                               (.float2, 16), (.float, 24), (.float, 28), (.float, 32)]
        for (i, (format, offset)) in attrs.enumerated() {
            d.attributes[i].format = format
            d.attributes[i].offset = offset
            d.attributes[i].bufferIndex = 0
        }
        d.layouts[0].stride = 40
        d.layouts[0].stepFunction = .perVertex
        return d
    }

    // MARK: Target view & 4× MSAA attachment

    private var views: [ObjectIdentifier: (texture: Weak, view: MTLTexture)] = [:]
    private final class Weak { weak var t: MTLTexture?; init(_ t: MTLTexture) { self.t = t } }
    private func targetView(_ target: MTLTexture) -> MTLTexture? {
        if target.pixelFormat == pixelFormat { return target }
        let siblings: Set<MTLPixelFormat> = [.bgra8Unorm_srgb, .bgra8Unorm]
        guard siblings.contains(target.pixelFormat), siblings.contains(pixelFormat) else { return nil }
        let id = ObjectIdentifier(target)
        if let v = views[id], v.texture.t === target { return v.view }
        views = views.filter { $0.value.texture.t != nil }
        guard let v = target.makeTextureView(pixelFormat: pixelFormat) else { return nil }
        views[id] = (Weak(target), v)
        return v
    }

    private var msaaOnlyTarget: (size: SIMD2<Int>, msaa: MTLTexture)?
    private func msaaAttachment(width: Int, height: Int) -> MTLTexture? {
        if let t = msaaOnlyTarget, t.size == SIMD2(width, height) { return t.msaa }
        let md = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: pixelFormat, width: width, height: height, mipmapped: false)
        md.textureType = .type2DMultisample
        md.sampleCount = sampleCount
        md.usage = .renderTarget
        md.storageMode = device.supportsFamily(.apple1) ? .memoryless : .private
        guard let m = device.makeTexture(descriptor: md) else { return nil }
        msaaOnlyTarget = (SIMD2(width, height), m)
        return m
    }

    /// Releases transient MSAA targets, cached drawable views, and ALL idle pooled GPU buffers
    /// across ribbons, icons, trips, and label sprites.
    public func purgeMemory() {
        resetZoomTransition()
        msaaOnlyTarget = nil
        views.removeAll()
        buffers.purgeMemory()
        icons.purgeMemory()
        tripLayer.purgeMemory()
        completedLock.lock(); let done = completedPass; completedLock.unlock()
        bufferPool.purgeIdle(completedPass: done)
    }

    // MARK: Pass lifetime & shared buffer pool

    private var passIndex: UInt64 = 0
    private let completedLock = NSLock()
    private var completedPass: UInt64 = 0
    private var tileViewScratch: [TileKey: TileViewUniform] = [:]

    private func beginPass(_ cb: MTLCommandBuffer) {
        passIndex += 1
        let pass = passIndex
        cb.addCompletedHandler { [weak self] _ in
            guard let self else { return }
            self.completedLock.lock(); self.completedPass = max(self.completedPass, pass); self.completedLock.unlock()
        }
    }

    private func clearedEncoder(_ view: MTLTexture, on cb: MTLCommandBuffer) -> MTLRenderCommandEncoder? {
        let pass = MTLRenderPassDescriptor()
        if sampleCount > 1 {
            guard let msaa = msaaAttachment(width: view.width, height: view.height) else { return nil }
            pass.colorAttachments[0].texture = msaa
            pass.colorAttachments[0].resolveTexture = view
            pass.colorAttachments[0].storeAction = .multisampleResolve
        } else {
            pass.colorAttachments[0].texture = view
            pass.colorAttachments[0].storeAction = .store
        }
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        return cb.makeRenderCommandEncoder(descriptor: pass)
    }

    /// Only a change of geometry level incurs an extra render pass. During the
    /// transition the outgoing scene costs one textured quad per display tick.
    @discardableResult
    public func encodeOverDrawable(_ target: MTLTexture, commandBuffer cb: MTLCommandBuffer,
                                   frame: StyleFrame?, camera: CameraState,
                                   markerAlpha: (String) -> Float, filter: DrawFilter,
                                   labels: [SpriteQuad] = [], zoomTime: Double? = nil, tripLOD: Int? = nil) -> Bool {
        guard let view = targetView(target) else { return false }
        let size = SIMD2(view.width, view.height)
        beginPass(cb)
        var weight: Float = 0
        var next = Scene(frame: frame, trips: tripMesh, tripLOD: tripLOD, camera: camera)
        if let time = zoomTime, let previous = lastScene,
           previous.camera.viewportPt == camera.viewportPt,
           previous.camera.contentScale == camera.contentScale,
           previous.frame?.revision == frame?.revision, previous.frame?.state == frame?.state,
           (previous.trips == nil) == (tripMesh == nil) {
            // A level's tile batches can arrive before its station layout. Keep
            // the coherent old drawing until both are ready. Hit testing stays live.
            if frame?.holdingDots == true, previous.frame?.holdingDots == false,
               let old = previous.frame, let frame,
               abs(old.camera.selectionZoom - camera.selectionZoom) < 1.5,
               old.camera.visibleMapRect.intersects(camera.visibleMapRect),
               old.tileZoom != frame.selection.tileZoom || Int(old.camera.styleZoom) != Int(frame.camera.styleZoom) {
                next = Scene(frame: old, trips: tripMesh, tripLOD: tripLOD, camera: camera)
            }
            if let outgoing {
                weight = ZoomOverlay.weight(elapsed: time - outgoing.start,
                                            zoomDelta: camera.selectionZoom - outgoing.camera.selectionZoom)
                if weight == 0 {
                    // Submissions on this queue execute in order. Avoid retaining
                    // large external-display surfaces between gestures.
                    if cb.commandQueue === commandQueue, outgoing.texture.allocatedSize <= 32 * 1024 * 1024 {
                        idleCapture = outgoing.texture
                    }
                    self.outgoing = nil
                }
            }
            if next.changesLevel(from: previous) {
                if let texture = captureTarget(for: view),
                   let capture = clearedEncoder(texture, on: cb) {
                    // If another level arrives mid-fade, start from the visible
                    // mixture. The previous texture dies with this command buffer.
                    drawScene(previous, camera: camera, markerAlpha: markerAlpha, filter: filter,
                              encoder: capture, size: size, labels: labels, replay: true, weight: weight)
                    capture.endEncoding()
                    outgoing = ZoomOverlay(texture: texture, camera: camera, start: time)
                    weight = 1
                } else {
                    outgoing = nil
                    weight = 0
                }
            }
        } else {
            resetZoomTransition()
        }
        guard let enc = clearedEncoder(view, on: cb) else { resetZoomTransition(); return false }
        drawScene(next, camera: camera, markerAlpha: markerAlpha, filter: filter, encoder: enc,
                  size: size, labels: labels, replay: false, weight: weight)
        enc.endEncoding()
        lastScene = zoomTime == nil ? nil : next
        return true
    }

    private func drawScene(_ scene: Scene, camera: CameraState, markerAlpha: (String) -> Float, filter: DrawFilter,
                           encoder: MTLRenderCommandEncoder, size drawableSizePx: SIMD2<Int>,
                           labels: [SpriteQuad], replay: Bool, weight: Float) {
        let frame = scene.frame
        completedLock.lock(); let donePass = completedPass; completedLock.unlock()
        // At the first tick the outgoing overlay still covers the full drawable.
        // Defer new tile uploads to the next tick instead of drawing both levels
        // at full cost just to overwrite every incoming pixel.
        let covered = !replay && weight == 1 && outgoing != nil
        if !covered, filter.ribbons, let frame {
            buffers.update(frame, hiddenLines: filter.hiddenLines)
            encodeRibbons(frame: frame, camera: camera, filter: filter, encoder: encoder)
        }
        if !covered, filter.markers, let frame {
            encodeIcons(markers: frame.displayMarkers, camera: camera, markerAlpha: markerAlpha, replay: replay, encoder: encoder,
                        drawableSizePx: drawableSizePx, donePass: donePass)
        }
        func drawLabels() {
            sprites.encode(labels, encoder: encoder, drawableSizePx: drawableSizePx,
                           pool: bufferPool, passIndex: passIndex, completedPass: donePass)
        }
        // Network names sit behind a selection. Trip-only names stay on
        // top of the tracks and must not trigger the network dimming pass.
        let focused = scene.trips?.hasSelection == true && frame != nil
        if !covered {
            if focused { drawLabels() }
            tripLayer.encode(scene.trips, camera: camera, encoder: encoder, drawableSizePx: drawableSizePx,
                             hasNetwork: frame != nil)
        }
        outgoing?.draw(on: encoder, pipeline: zoomPipeline, camera: camera, weight: weight)
        if !focused && !replay { drawLabels() }
    }

    private func encodeRibbons(frame: StyleFrame, camera: CameraState, filter: DrawFilter, encoder: MTLRenderCommandEncoder) {
        let visible = camera.visibleMapRect
        tileViewScratch.removeAll(keepingCapacity: true)
        var bound: MTLRenderPipelineState?
        var boundTile: TileKey?
        var boundStyleTextureID: ObjectIdentifier?
        var boundPatternIsNone = false
        var none = PatternUniform.none
        var boundAlphaAtlas = false

        for item in frame.drawItems {
            guard let tf = frame.tiles[item.tile], let gpu = buffers.tiles[item.tile],
                  let vb = gpu.vertexBuffer, let ib = gpu.indexBuffer, item.batch < tf.mesh.batches.count else { continue }
            let tileView: TileViewUniform
            if let existing = tileViewScratch[item.tile] {
                tileView = existing
            } else {
                // The frame and camera stay fixed across casing, fill and
                // pattern passes. A cached uniform already passed this cull.
                let margin = Double(gpu.reachPt) * camera.mapPointsPerPoint
                let o = item.tile.origin, size = item.tile.size
                let rect = Rect2(minX: o.x - margin, minY: o.y - margin, maxX: o.x + size + margin, maxY: o.y + size + margin)
                guard rect.intersects(visible) else { continue }
                let created = TileViewUniform(modelViewProjectionMatrix: camera.tileToClip(item.tile),
                                              tilePerPoint: camera.tilePerPoint(zoom: Int(item.tile.z)))
                tileViewScratch[item.tile] = created
                tileView = created
            }
            let batch = tf.mesh.batches[item.batch]

            var style: LineStyleUniform
            let styleTexture: MTLTexture?
            var pattern: PatternUniform? = nil
            var dash: MTLTexture? = nil
            switch item.pass {
            case .casing:
                style = gpu.casingStyle; styleTexture = gpu.casingTexture
            case .fill:
                style = gpu.fillStyle; styleTexture = gpu.fillTexture
            case .patterned:
                guard let p = tf.patterns[item.batch], let line = batch.line, !filter.hiddenLines.contains(line),
                      let d = buffers.dashTexture(pattern: p.dash) else { continue }
                style = gpu.fillStyle; styleTexture = gpu.fillTexture
                pattern = PatternUniform(p, tilePerPoint: tileView.tilePerPoint, contentScale: Float(camera.contentScale))
                dash = d
            }
            guard let styleTexture else { continue }
            let pipeline = pattern == nil ? linePipeline : patternedPipeline
            if bound !== pipeline { encoder.setRenderPipelineState(pipeline); bound = pipeline }
            if !boundAlphaAtlas {
                encoder.setFragmentTexture(buffers.alphaAtlas, index: 0)
                boundAlphaAtlas = true
            }
            if boundTile != item.tile {
                var view = tileView
                encoder.setVertexBuffer(vb, offset: 0, index: 0)
                encoder.setVertexBytes(&view, length: MemoryLayout<TileViewUniform>.stride, index: 1)
                boundTile = item.tile
            }
            if var pattern {
                encoder.setVertexBytes(&pattern, length: MemoryLayout<PatternUniform>.stride, index: 4)
                boundPatternIsNone = false
            } else if !boundPatternIsNone {
                encoder.setVertexBytes(&none, length: MemoryLayout<PatternUniform>.stride, index: 4)
                boundPatternIsNone = true
            }
            let styleTextureID = ObjectIdentifier(styleTexture)
            if boundStyleTextureID != styleTextureID {
                // Each tile/pass owns its texture and matching decode ranges.
                encoder.setVertexBytes(&style, length: MemoryLayout<LineStyleUniform>.stride, index: 3)
                encoder.setFragmentBytes(&style, length: MemoryLayout<LineStyleUniform>.stride, index: 3)
                encoder.setVertexTexture(styleTexture, index: 0)
                boundStyleTextureID = styleTextureID
            }
            if let dash { encoder.setFragmentTexture(dash, index: 1) }

            for section in gpu.sections {
                let lo = max(section.indexRange.lowerBound, batch.indexRange.lowerBound)
                let hi = min(section.indexRange.upperBound, batch.indexRange.upperBound)
                guard hi > lo else { continue }
                assert((lo & 1) == 0, "Ribbon index offset must be 4-byte aligned (even UInt16 index)")
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: hi - lo, indexType: .uint16, indexBuffer: ib,
                                              indexBufferOffset: lo * MemoryLayout<UInt16>.stride, instanceCount: 1,
                                              baseVertex: section.baseVertex, baseInstance: 0)
            }
        }
    }

    private func encodeIcons(markers: [StationMarker], camera: CameraState, markerAlpha: (String) -> Float, replay: Bool,
                             encoder: MTLRenderCommandEncoder, drawableSizePx: SIMD2<Int>, donePass: UInt64) {
        guard !markers.isEmpty else { return }
        let needsMultiPOI = markers.contains { $0.icon == .multiPOI }
        guard let atlas = try? icons.atlas(contentScale: camera.contentScale, includeMultiPOI: needsMultiPOI),
              let set = icons.instanceSet(markers: markers, atlas: atlas, contentScale: camera.contentScale),
              set.instanceCount > 0,
              let ab = icons.alphaBuffer(for: set, markerAlpha: markerAlpha, replay: replay,
                                         pool: bufferPool, passIndex: passIndex, completedPass: donePass)
        else { return }
        var u = NodeUniforms(camera: camera, originMp: set.originMp, drawableSizePx: drawableSizePx,
                             atlasSize: SIMD2(Float(atlas.texture.width), Float(atlas.texture.height)))
        encoder.setVertexBuffer(set.buffer, offset: 0, index: 0)
        encoder.setVertexBytes(&u, length: MemoryLayout<NodeUniforms>.stride, index: 1)
        encoder.setVertexBuffer(ab, offset: 0, index: 2)
        encoder.setFragmentTexture(atlas.texture, index: 0)
        for run in set.runs {
            encoder.setRenderPipelineState(run.fragment == .colorized ? nodeColorizedPipeline : nodeRGBPipeline)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: run.count,
                                   baseInstance: run.first)
        }
    }
}

import Foundation
import Metal
import simd
import TransitCore

/// Created on the mesh worker and consumed on the render thread. The
/// shared buffers are fully initialized at creation and never written again.
public struct PreparedTripMesh: @unchecked Sendable {
    let device: MTLDevice
    let mesh: TripMesh
    let vertexBuffer: MTLBuffer?
    let indexBuffer: MTLBuffer?
    let markerBuffer: MTLBuffer?

    public init(mesh: TripMesh, device: MTLDevice) {
        self.device = device
        self.mesh = mesh
        vertexBuffer = device.immutableBuffer(copying: mesh.vertices)
        indexBuffer = device.immutableBuffer(copying: mesh.indices)
        markerBuffer = device.immutableBuffer(copying: mesh.markers)
    }
}

/// Apple Maps RE GPU-driven trip layer renderer:
/// 1. Draws indexed zoom-independent ribbon strips (`tripRibbon_vertex` / `tripRibbon_fragment`).
/// 2. Draws GPU-instanced pixel-snapped SDF station markers (`tripMarker_vertex` / `tripMarker_fragment`).
/// Shares `CameraProjectionUniforms`, immutable uploads, and `MetalPipelineFactory` with All-Lines.
final class TripLayer {
    struct TripUniforms {
        var projection: CameraProjectionUniforms  // 40 bytes
        var hwUnselectedPx: Float                 // 40
        var hwSelCasingPx: Float                  // 44
        var hwSelCorePx: Float                    // 48
        var contentScale: Float                   // 52
        var crossDayPeriodMp: Float               // 56
        var crossDayDuty: Float                   // 60
        var unprovenPeriodMp: Float               // 64
        var unprovenDuty: Float                   // 68
        var styleZoom: Float                      // 72
        var passRadiusPx: Float                   // 76
        var termRadiusUnselPx: Float              // 80
        var termRadiusSelPx: Float                // 84
        var ringWidthPx: Float                    // 88
        var callRadiusPx: Float                   // 92
        var pxPerMp: Float                        // 96
        var casingPass: Float                     // 100
        var _pad: SIMD2<Float> = .zero            // 104
        var casingColor: SIMD4<Float>             // 112 (total 128 bytes)
    }

    private let ribbonPipeline: MTLRenderPipelineState
    private let srgbTarget: Bool
    private let fadePipeline: MTLRenderPipelineState
    private let markerPipeline: MTLRenderPipelineState
    private var cached: PreparedTripMesh?
    // Keep the old upload through the outgoing zoom capture.
    var pending: PreparedTripMesh?

    init(device: MTLDevice, library: MTLLibrary, pixelFormat: MTLPixelFormat, sampleCount: Int) throws {
        srgbTarget = pixelFormat == .bgra8Unorm_srgb || pixelFormat == .rgba8Unorm_srgb
        fadePipeline = try MetalPipelineFactory.makePipeline(
            device: device,
            vertex: try MetalPipelineFactory.function(library, "tripFade_vertex"),
            fragment: try MetalPipelineFactory.function(library, "tripFade_fragment"),
            pixelFormat: pixelFormat, sampleCount: sampleCount, scaleDestination: true)
        ribbonPipeline = try MetalPipelineFactory.makePipeline(
            device: device,
            vertex: try MetalPipelineFactory.function(library, "tripRibbon_vertex"),
            fragment: try MetalPipelineFactory.function(library, "tripRibbon_fragment"),
            pixelFormat: pixelFormat, sampleCount: sampleCount)
        markerPipeline = try MetalPipelineFactory.makePipeline(
            device: device,
            vertex: try MetalPipelineFactory.function(library, "tripMarker_vertex"),
            fragment: try MetalPipelineFactory.function(library, "tripMarker_fragment"),
            pixelFormat: pixelFormat, sampleCount: sampleCount)
    }

    func purgeMemory() {
        pending = nil
        cached = nil
    }

    func encode(_ mesh: TripMesh?, camera: CameraState, encoder: MTLRenderCommandEncoder, drawableSizePx: SIMD2<Int>,
                hasNetwork: Bool) {
        func fade(_ opacity: Float) {
            // Metal blends in linear light. Core Animation composites the
            // resulting sRGB overlay with MapKit using premultiplied colors.
            let rgb = srgbTarget ? pow(opacity, 2.2) : opacity
            var factor = SIMD4<Float>(rgb, rgb, rgb, opacity)
            encoder.setRenderPipelineState(fadePipeline)
            encoder.setFragmentBytes(&factor, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        guard let mesh else { cached = nil; return }
        if mesh.hasSelection && hasNetwork {
            // The background will be attenuated again with the other trips.
            fade(TripStyle.networkDim / TripStyle.selectDim)
        }
        guard !mesh.isEmpty else {
            if mesh.hasSelection && hasNetwork { fade(TripStyle.selectDim) }
            cached = nil
            return
        }

        let buffers: PreparedTripMesh
        if let cached, cached.mesh === mesh {
            buffers = cached
        } else if let ready = pending, ready.mesh === mesh {
            buffers = ready
            pending = nil
            cached = ready
        } else {
            // Direct assignments and memory-pressure recovery.
            buffers = PreparedTripMesh(mesh: mesh, device: ribbonPipeline.device)
            cached = buffers
        }
        let vertexBuffer = buffers.vertexBuffer
        let indexBuffer = buffers.indexBuffer
        let markerBuffer = buffers.markerBuffer

        let cs = Float(camera.contentScale)
        let mpp = Float(camera.mapPointsPerPoint)
        let pxPerMp = Float(camera.contentScale / camera.mapPointsPerPoint)
        let metrics = TripStyle.frameMetrics(atZoom: camera.styleZoom)

        var uniforms = TripUniforms(
            projection: CameraProjectionUniforms(camera: camera, originMp: mesh.originMp, drawableSizePx: drawableSizePx),
            hwUnselectedPx: metrics.halfWidthUnselectedPt * cs,
            hwSelCasingPx: metrics.halfWidthSelectedCasingPt * cs,
            hwSelCorePx: metrics.halfWidthSelectedCorePt * cs,
            contentScale: cs,
            crossDayPeriodMp: metrics.crossDayPeriodPt * mpp,
            crossDayDuty: metrics.crossDayDuty,
            unprovenPeriodMp: metrics.unprovenPeriodPt * mpp,
            unprovenDuty: metrics.unprovenDuty,
            styleZoom: Float(camera.styleZoom),
            passRadiusPx: metrics.passRadiusPt * cs,
            termRadiusUnselPx: metrics.terminalRadiusUnselectedPt * cs,
            termRadiusSelPx: metrics.terminalRadiusSelectedPt * cs,
            ringWidthPx: metrics.ringWidthPt * cs,
            callRadiusPx: metrics.callRadiusPt * cs,
            pxPerMp: pxPerMp,
            casingPass: 0,
            casingColor: mesh.selectedCasingColor
        )

        func ribbons(_ range: Range<Int>, casing: Bool = false) {
            guard !range.isEmpty, let vb = vertexBuffer, let ib = indexBuffer else { return }
            encoder.setRenderPipelineState(ribbonPipeline)
            encoder.setVertexBuffer(vb, offset: 0, index: 0)
            uniforms.casingPass = casing ? 1 : 0
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<TripUniforms>.stride, index: 1)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<TripUniforms>.stride, index: 1)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: range.count,
                                          indexType: .uint32, indexBuffer: ib,
                                          indexBufferOffset: range.lowerBound * MemoryLayout<UInt32>.stride)
        }

        func markers(_ range: Range<Int>) {
            guard !range.isEmpty, let mb = markerBuffer else { return }
            encoder.setRenderPipelineState(markerPipeline)
            encoder.setVertexBuffer(mb, offset: range.lowerBound * MemoryLayout<TripMarkerInstance>.stride, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<TripUniforms>.stride, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: range.count)
        }

        let sel = mesh.selectedIndexRange
        ribbons(0..<sel.lowerBound)
        ribbons(sel.upperBound..<mesh.indices.count)
        markers(0..<mesh.selectedMarkerStart)
        if mesh.hasSelection {
            // Fade once per group so repeated journeys never build up opacity.
            fade(TripStyle.selectDim)
            ribbons(sel, casing: true)
            ribbons(sel)
            markers(mesh.selectedMarkerStart..<mesh.markers.count)
        }
    }
}

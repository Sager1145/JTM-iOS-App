import Foundation
import Metal
import simd
import TransitCore

/// Shared 40-byte MapPoint-relative camera projection header used identically by
/// `NodeUniforms` (All-Lines station dots) and `TripUniforms` (User-Trip ribbons & markers).
struct CameraProjectionUniforms {
    var originPx: SIMD2<Float>
    var colX: SIMD2<Float>
    var colY: SIMD2<Float>
    var axisX: SIMD2<Float>
    var halfScreenPx: SIMD2<Float>

    init(camera: CameraState, originMp: Vec2, drawableSizePx: SIMD2<Int>) {
        let cs = camera.contentScale
        let o = camera.view(originMp) * cs
        let scale = cs / camera.mapPointsPerPoint
        let ax = camera.axisX
        self.originPx = SIMD2(Float(o.x), Float(o.y))
        self.colX = SIMD2(Float(ax.x * scale), Float(ax.y * scale))
        self.colY = SIMD2(Float(-ax.y * scale), Float(ax.x * scale))
        self.axisX = SIMD2(Float(ax.x), Float(ax.y))
        self.halfScreenPx = SIMD2(Float(drawableSizePx.x), Float(drawableSizePx.y)) * 0.5
    }
}

/// Only transient, per-pass uploads belong in this pool. A completed pass
/// does not imply that a retained mesh or station set has stopped using its bytes.
final class MetalBufferPool {
    private struct Slot {
        let buffer: MTLBuffer
        var usedInPass: UInt64
    }

    private let device: MTLDevice
    private let maxSlots: Int
    private let minCapacity: Int
    private var slots: [Slot] = []

    init(device: MTLDevice, maxSlots: Int = 16, minCapacity: Int = 64 * 1024) {
        self.device = device
        self.maxSlots = maxSlots
        self.minCapacity = minCapacity
    }

    func acquire(byteCount: Int, passIndex: UInt64, completedPass: UInt64) -> MTLBuffer? {
        guard byteCount > 0 else { return nil }
        if let i = slots.firstIndex(where: { $0.usedInPass <= completedPass && $0.buffer.length >= byteCount }) {
            slots[i].usedInPass = passIndex
            return slots[i].buffer
        }
        var cap = minCapacity
        while cap < byteCount { cap *= 2 }
        guard let nb = device.makeBuffer(length: cap, options: .storageModeShared) else { return nil }
        if slots.count >= maxSlots, let j = slots.firstIndex(where: { $0.usedInPass <= completedPass }) {
            slots.remove(at: j)
        }
        slots.append(Slot(buffer: nb, usedInPass: passIndex))
        return nb
    }

    func upload(_ bytes: UnsafeRawBufferPointer, passIndex: UInt64, completedPass: UInt64) -> MTLBuffer? {
        guard let base = bytes.baseAddress, bytes.count > 0,
              let buf = acquire(byteCount: bytes.count, passIndex: passIndex, completedPass: completedPass) else { return nil }
        buf.contents().copyMemory(from: base, byteCount: bytes.count)
        return buf
    }

    func purgeIdle(completedPass: UInt64) {
        slots.removeAll { $0.usedInPass <= completedPass }
    }
}

enum MetalPipelineFactory {
    static func function(_ library: MTLLibrary, _ name: String) throws -> MTLFunction {
        guard let fn = library.makeFunction(name: name) else { throw MetalRailRendererError.function(name) }
        return fn
    }

    static func makeTexture2D(
        device: MTLDevice,
        pixelFormat: MTLPixelFormat,
        width: Int,
        height: Int,
        bytes: [UInt8],
        bytesPerRow: Int,
        storageMode: MTLStorageMode = .shared
    ) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: pixelFormat, width: width, height: height, mipmapped: false)
        d.usage = .shaderRead
        d.storageMode = storageMode
        guard let tex = device.makeTexture(descriptor: d) else { return nil }
        bytes.withUnsafeBytes {
            if let base = $0.baseAddress {
                tex.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                            withBytes: base, bytesPerRow: bytesPerRow)
            }
        }
        return tex
    }

    static func makePipeline(
        device: MTLDevice,
        vertex: MTLFunction,
        fragment: MTLFunction,
        pixelFormat: MTLPixelFormat,
        sampleCount: Int,
        vertexDescriptor: MTLVertexDescriptor? = nil,
        premultipliedRGB: Bool = true,
        scaleDestination: Bool = false
    ) throws -> MTLRenderPipelineState {
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = vertex
        d.fragmentFunction = fragment
        d.vertexDescriptor = vertexDescriptor
        d.rasterSampleCount = sampleCount
        let c = d.colorAttachments[0]!
        c.pixelFormat = pixelFormat
        c.isBlendingEnabled = true
        c.rgbBlendOperation = .add
        c.alphaBlendOperation = .add
        c.sourceRGBBlendFactor = premultipliedRGB ? .one : .sourceAlpha
        c.sourceAlphaBlendFactor = .one
        c.destinationRGBBlendFactor = .oneMinusSourceAlpha
        c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        if scaleDestination {
            // Scale premultiplied RGB and coverage together within this render pass.
            c.sourceRGBBlendFactor = .zero
            c.sourceAlphaBlendFactor = .zero
            c.destinationRGBBlendFactor = .sourceColor
            c.destinationAlphaBlendFactor = .sourceAlpha
        }
        return try device.makeRenderPipelineState(descriptor: d)
    }
}


extension MTLDevice {
    func immutableBuffer<T>(copying elements: [T]) -> MTLBuffer? {
        guard !elements.isEmpty else { return nil }
        return elements.withUnsafeBytes {
            makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)
        }
    }
}

import Foundation
import CoreGraphics
import Metal

/// CubeRenderer 资源创建失败原因（只用于本地错误处理与日志，绝不静默成功）。
enum CubeRendererError: LocalizedError {
    case shaderFunctionMissing(String)
    case bufferCreationFailed(String)
    case pipelineCreationFailed(String)
    case depthStateCreationFailed

    var errorDescription: String? {
        switch self {
        case .shaderFunctionMissing(let name):
            return "内联 shader 缺少函数：\(name)"
        case .bufferCreationFailed(let name):
            return "\(name) MTLBuffer 创建失败"
        case .pipelineCreationFailed(let detail):
            return "立方体渲染管线创建失败：\(detail)"
        case .depthStateCreationFailed:
            return "MTLDepthStencilState 创建失败"
        }
    }
}

/// M4 最小立方体 Metal 渲染编码（纯 Apple 公开 API，非游戏画面 / 非 MC 方块）。
/// 顶点/索引缓冲、深度纹理、深度状态与一次 `drawIndexedPrimitives` 编码；
/// 所有资源创建失败均抛错，由 `MetalSurface` 按 `.pipelineFailed` 保守降级。
final class CubeRenderer {
    /// 内联 Metal shader（`#include <metal_stdlib>`，避免新增 .metal 编译阶段）。
    /// `[[attribute(0)]]` position、`[[attribute(1)]]` color、`[[buffer(1)]]` 列主序 MVP。
    static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct FclCubeVertexIn {
        float3 position [[attribute(0)]];
        float3 color    [[attribute(1)]];
    };

    struct FclCubeVertexOut {
        float4 position [[position]];
        float3 color;
    };

    vertex FclCubeVertexOut fcl_cube_vertex(
        FclCubeVertexIn in [[stage_in]],
        constant float4x4 &mvp [[buffer(1)]]
    ) {
        FclCubeVertexOut out;
        out.position = mvp * float4(in.position, 1.0);
        out.color = in.color;
        return out;
    }

    fragment float4 fcl_cube_fragment(FclCubeVertexOut in [[stage_in]]) {
        return float4(in.color, 1.0);
    }
    """

    private let device: MTLDevice
    private let pipelineState: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState
    private let vertexBuffer: MTLBuffer
    private let indexBuffer: MTLBuffer
    private var depthTexture: MTLTexture? = nil
    private let startedAt: Date = Date()
    /// 当前旋转状态（默认自动双轴自转，保持 M4 既有行为；可由输入驱动覆盖）。
    private var rotation: CubeRotationState = .automatic

    /// 创建全部 Metal 资源；任一失败即抛错，绝不静默成功。
    init(device: MTLDevice) throws {
        self.device = device

        let library: MTLLibrary
        do {
            library = try device.makeLibrary(source: Self.shaderSource, options: nil)
        } catch {
            throw CubeRendererError.pipelineCreationFailed("makeLibrary(source:) 失败：\(error)")
        }
        guard let vertexFunction = library.makeFunction(name: "fcl_cube_vertex") else {
            throw CubeRendererError.shaderFunctionMissing("fcl_cube_vertex")
        }
        guard let fragmentFunction = library.makeFunction(name: "fcl_cube_fragment") else {
            throw CubeRendererError.shaderFunctionMissing("fcl_cube_fragment")
        }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertexFunction
        descriptor.fragmentFunction = fragmentFunction
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        descriptor.depthAttachmentPixelFormat = .depth32Float

        let vertexDescriptor = MTLVertexDescriptor()
        vertexDescriptor.attributes[0].format = .float3
        vertexDescriptor.attributes[0].offset = 0
        vertexDescriptor.attributes[0].bufferIndex = 0
        vertexDescriptor.attributes[1].format = .float3
        vertexDescriptor.attributes[1].offset = 12
        vertexDescriptor.attributes[1].bufferIndex = 0
        vertexDescriptor.layouts[0].stride = BlockScene.vertexStride
        vertexDescriptor.layouts[0].stepFunction = .perVertex
        descriptor.vertexDescriptor = vertexDescriptor

        do {
            self.pipelineState = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            throw CubeRendererError.pipelineCreationFailed("makeRenderPipelineState 失败：\(error)")
        }

        let depthDescriptor = MTLDepthStencilDescriptor()
        depthDescriptor.depthCompareFunction = .less
        depthDescriptor.isDepthWriteEnabled = true
        guard let depthState = device.makeDepthStencilState(descriptor: depthDescriptor) else {
            throw CubeRendererError.depthStateCreationFailed
        }
        self.depthState = depthState

        guard let vertexBuffer = Self.makeBuffer(device: device, floats: BlockScene.cubeVertices) else {
            throw CubeRendererError.bufferCreationFailed("顶点")
        }
        self.vertexBuffer = vertexBuffer

        guard let indexBuffer = Self.makeBuffer(device: device, uint16s: BlockScene.cubeIndices) else {
            throw CubeRendererError.bufferCreationFailed("索引")
        }
        self.indexBuffer = indexBuffer
    }

    /// 随 `drawableSize` 重建 `.depth32Float` 深度纹理；宽高任一 <= 0 时清空并跳过（防止零尺寸创建）。
    func rebuildDepthTexture(_ size: CGSize) {
        let width = Int(size.width.rounded(.up))
        let height = Int(size.height.rounded(.up))
        guard width > 0, height > 0 else {
            depthTexture = nil
            return
        }
        if let current = depthTexture, current.width == width, current.height == height {
            return
        }
        let texDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .depth32Float,
            width: width,
            height: height,
            mipmapped: false
        )
        texDescriptor.usage = [.renderTarget]
        depthTexture = device.makeTexture(descriptor: texDescriptor)
        if depthTexture == nil {
            Logging.error("M4 几何自检深度纹理创建失败（\(width)x\(height)），保守跳过该帧")
        }
    }

    /// 设置旋转状态（仅作用于 M4 几何自检立方体，不注入游戏）。
    func setRotation(_ state: CubeRotationState) {
        rotation = state
    }

    /// 返回当前深度纹理（若尺寸变化则尝试重建），供 `MetalSurface` 绑定 depthAttachment。
    func currentDepthTexture(for size: CGSize) -> MTLTexture? {
        let width = Int(size.width.rounded(.up))
        let height = Int(size.height.rounded(.up))
        if let current = depthTexture, current.width == width, current.height == height {
            return current
        }
        rebuildDepthTexture(size)
        return depthTexture
    }

    /// 编码一次立方体绘制；深度纹理缺失时返回 false（由调用方保守降级，不静默成功）。
    /// - Parameters:
    ///   - encoder: 已创建的 MTLRenderCommandEncoder。
    ///   - drawableSize: 当前 CAMetalLayer.drawableSize。
    /// - Returns: 是否成功提交绘制指令。
    @discardableResult
    func encode(encoder: MTLRenderCommandEncoder, drawableSize: CGSize) -> Bool {
        guard currentDepthTexture(for: drawableSize) != nil else {
            return false
        }
        let aspect = drawableSize.height > 0 ? Float(drawableSize.width / drawableSize.height) : 1.0
        let elapsed = Date().timeIntervalSince(startedAt)
        let mvp: [Float]
        if rotation.isAutomatic {
            mvp = BlockScene.mvpColumnMajor(timeSeconds: elapsed, aspectRatio: aspect)
        } else {
            mvp = BlockScene.mvpColumnMajor(
                yaw: rotation.yaw,
                pitch: rotation.pitch,
                aspectRatio: aspect
            )
        }

        encoder.setRenderPipelineState(pipelineState)
        encoder.setDepthStencilState(depthState)
        encoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
        mvp.withUnsafeBytes { rawBuffer in
            if let base = rawBuffer.baseAddress {
                encoder.setVertexBytes(base, length: rawBuffer.count, index: 1)
            }
        }
        encoder.drawIndexedPrimitives(
            type: .triangle,
            indexCount: BlockScene.indexCount,
            indexType: .uint16,
            indexBuffer: indexBuffer,
            indexBufferOffset: 0
        )
        return true
    }

    /// 诚实标签（UI / 日志 / 无障碍文案统一使用）。
    static func honestLabel() -> String {
        return BlockScene.honestLabel()
    }

    // MARK: - 私有实现

    private static func makeBuffer(device: MTLDevice, floats: [Float]) -> MTLBuffer? {
        return floats.withUnsafeBytes { rawBuffer -> MTLBuffer? in
            guard let base = rawBuffer.baseAddress else { return nil }
            return device.makeBuffer(bytes: base, length: rawBuffer.count, options: [])
        }
    }

    private static func makeBuffer(device: MTLDevice, uint16s: [UInt16]) -> MTLBuffer? {
        return uint16s.withUnsafeBytes { rawBuffer -> MTLBuffer? in
            guard let base = rawBuffer.baseAddress else { return nil }
            return device.makeBuffer(bytes: base, length: rawBuffer.count, options: [])
        }
    }
}

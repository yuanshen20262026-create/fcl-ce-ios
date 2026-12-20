import Foundation

/// 渲染后端选择（原创策略）：仅给推荐，不创建任何渲染资源。
enum RendererBackend: String, CaseIterable {
    /// 由运行时按设备自动选择（真机 spike 后生效）。
    case auto
    /// OpenGL ES 兼容层（GL4ES）。
    case gl4es
    /// Vulkan → Metal 兼容层（MoltenVK）。
    case moltenVK
    /// Vulkan 原生 → Metal（Zink，实验性）。
    case zink
    /// 纯软件渲染（降级兜底）。
    case software
}

/// 渲染后端选择策略：按能力位与用户提示给出推荐。
/// 这里只是策略数据层，真正的后端初始化属真机 spike。
final class RendererPolicy {
    static let shared = RendererPolicy()
    private init() {}

    /// 按能力快照与提示串推荐后端。
    /// - Parameters:
    ///   - capability: 当前运行时能力快照。
    ///   - hint: 用户或模组包给出的后端提示（RendererBackend.rawValue），可为空。
    /// - Returns: 推荐后端；图形能力不可用时一律降级为 .software。
    func recommended(for capability: RuntimeCapability, hint: String? = nil) -> RendererBackend {
        guard capability.graphics else {
            return .software
        }
        if let hint = hint, let backend = RendererBackend(rawValue: hint) {
            return backend
        }
        return .auto
    }

    /// 后端的可读说明，用于设置页与诊断输出。
    func note(for backend: RendererBackend) -> String {
        switch backend {
        case .auto:
            return "自动选择（需真机 spike 验证）"
        case .gl4es:
            return "GL4ES 兼容层（依赖 Vendor/GL4ES，尚未集成）"
        case .moltenVK:
            return "MoltenVK 转译（依赖 Vendor/MoltenVK，尚未集成）"
        case .zink:
            return "Zink 实验后端（需真机 spike）"
        case .software:
            return "软件渲染降级（仅启动器模式）"
        }
    }
}

import Foundation

/// JIT 能力探测结果（原创流程模型）。
enum JitCapability: String {
    case available
    case needsExternalHelper
    case requiresSideload
    case unknown
}

/// JIT 探测与引导（骨架，T03 实现真实探测）。
final class JitManager {
    static let shared = JitManager()

    /// T03：结合 get-task-allow 与 TrollStore / AltJIT 环境做真实探测。
    func probe() -> JitCapability {
        .requiresSideload
    }

    /// 按档位给出引导文案。
    func guidance(for capability: JitCapability) -> String {
        switch capability {
        case .available:
            return "JIT 已可用。"
        case .needsExternalHelper:
            return "请在电脑上运行 AltJIT / pymobiledevice3 开启 JIT（iOS 17.0.1+）。"
        case .requiresSideload:
            return "请用 TrollStore 安装本应用以获得自动 JIT（支持 iOS 14.0β2–16.6.1 / 16.7RC / 17.0）。"
        case .unknown:
            return "无法判断 JIT 状态，请查阅 docs/BUILD_IPA.md。"
        }
    }
}

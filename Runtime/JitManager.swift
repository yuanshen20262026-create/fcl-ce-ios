import Foundation
import UIKit

/// JIT 能力探测结果（原创流程模型）。
enum JitCapability: String {
    case available
    case needsExternalHelper
    case requiresSideload
    case unknown

    /// 是否可直接使用 JIT（仅 .available 为可用）。
    var isUsable: Bool {
        return self == .available
    }
}

/// JIT 探测与引导（骨架，真机 spike 实现真实探测）。
/// 本类只做能力判定与 URL scheme 跳转，绝不注入 JIT 或提权。
final class JitManager {
    static let shared = JitManager()
    private init() {}

    /// TrollStore 2.0.12+ 自动 JIT 的 URL scheme。
    private let trollStoreJITScheme = "apple-magnifier://enable-jit"

    /// 探测当前 JIT 能力。占位：恒返回需侧载，真实探测留待真机 spike。
    func probe() -> JitCapability {
        // TODO(runtime spike): 结合 get-task-allow / TrollStore / AltJIT 环境做真实探测。
        return .requiresSideload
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
            return "无法判断 JIT 状态，请查阅 docs/DISTRIBUTION.md。"
        }
    }

    /// 对应档位的引导 URL（TrollStore 档返回自动 JIT scheme）。
    func guideURL(for capability: JitCapability) -> URL? {
        switch capability {
        case .requiresSideload:
            return URL(string: trollStoreJITScheme)
        case .needsExternalHelper:
            return URL(string: "https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5")
        case .available, .unknown:
            return nil
        }
    }

    /// 尝试通过 URL scheme 触发系统 JIT 引导（仅跳转，不注入 JIT）。
    /// - Returns: 是否存在可发起的引导 URL；实际跳转结果由 completion 回报。
    @discardableResult
    func openSystemJITGuide(completion: ((Bool) -> Void)? = nil) -> Bool {
        guard let url = guideURL(for: probe()) else {
            completion?(false)
            return false
        }
        UIApplication.shared.open(url, options: [:]) { success in
            completion?(success)
        }
        return true
    }
}

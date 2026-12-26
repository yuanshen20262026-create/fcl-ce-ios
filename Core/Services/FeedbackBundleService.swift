import Foundation
import UIKit

/// 反馈包聚合脱敏 + 系统分享（L-09/S-02/L-10）。
final class FeedbackBundleService {
    static let shared = FeedbackBundleService()

    /// 包内版本文案（`版本（构建 N）`）；与关于页同一读取口径，修复此处原先硬编码 "0.2.6" 的问题。
    static var versionText: String {
        let info = Foundation.Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "未知"
        let build = info?["CFBundleVersion"] as? String ?? "未知"
        return "\(short)（构建 \(build)）"
    }

    /// 反馈包内容模型。
    struct Bundle {
        var version: String = FeedbackBundleService.versionText
        var deviceModel: String = ""
        var systemVersion: String = ""
        var diagnostics: String = ""
        var launcherLogs: String = ""
    }

    /// 聚合成脱敏文本（凭据经 Redaction 过滤）。
    func compose() -> Bundle {
        let launcher = String(data: AtomicFile.readIfExists(from: Paths.logsRoot.appendingPathComponent("launcher.log")) ?? Data(), encoding: .utf8) ?? ""
        return Bundle(
            deviceModel: UIDevice.current.model,
            systemVersion: UIDevice.current.systemVersion,
            diagnostics: DiagnosticsService.shared.explainPlaceholder(),
            launcherLogs: Redaction.sanitize(launcher)
        )
    }

    /// 渲染为可分享文本，并写入临时文件供系统分享面板使用。
    func renderText(_ bundle: Bundle) -> String {
        """
        === FCL-CE 反馈包（社区非官方版）===
        版本：\(bundle.version)
        设备：\(bundle.deviceModel) / iOS \(bundle.systemVersion)
        --- 诊断结论 ---
        \(bundle.diagnostics)
        --- 启动器日志（已脱敏）---
        \(bundle.launcherLogs)
        """
    }

    /// 写入分享文件并返回 URL。
    func exportFile() throws -> URL {
        let text = renderText(compose())
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let target = Paths.cacheRoot.appendingPathComponent("feedback-\(stamp).txt")
        try AtomicFile.write(Data(text.utf8), to: target)
        return target
    }
}

/// 诊断结论占位扩展（避免循环依赖 DiagnosticsRuleService 的具体实现）。
private extension DiagnosticsService {
    func explainPlaceholder() -> String {
        "诊断结论请在崩溃诊断页查看；此处仅聚合原始日志。"
    }
}

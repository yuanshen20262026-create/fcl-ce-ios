import Foundation

/// 更新检查（D4 决策）：只产出提示与文档链接，不做应用内更新（D-04/S-01/T-13）。
final class UpdateCheckService {
    /// 单例（与项目其它 Service 一致）。
    static let shared = UpdateCheckService()
    private init() {}

    /// 更新提示模型。
    struct UpdateNotice: Identifiable, Hashable {
        var identifier: String = "notice"
        var currentVersion: String
        var latestVersion: String
        var title: String
        var message: String
        var documentURL: String

        var id: String { identifier }
    }

    /// 侧载文档地址（D4）。
    let distributionDocumentURL = "https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5"

    /// 检查更新：骨架返回"已是最新"提示；真实 version_map 请求在后续批次接入。
    func check(currentVersion: String = "0.2.6") async -> Result<UpdateNotice, FclError> {
        let notice = UpdateNotice(
            currentVersion: currentVersion,
            latestVersion: currentVersion,
            title: "已是最新版本",
            message: "iOS 侧载版不提供应用内自动更新。请前往发布页查看最新版本，并按侧载文档重新安装。",
            documentURL: distributionDocumentURL
        )
        return .success(notice)
    }
}

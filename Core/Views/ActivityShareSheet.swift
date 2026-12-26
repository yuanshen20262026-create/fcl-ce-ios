import SwiftUI

/// 系统分享面板封装（iOS 15 可用）：`UIActivityViewController` 的 SwiftUI 包装。
/// 供世界导出（W-02）与整合包导出（P-04）共用，不引入第三方依赖。
/// 注意：iPad 上由 `.sheet` 以 form sheet 承接，无需额外 popover 锚点。
struct ActivityShareSheet: UIViewControllerRepresentable {
    /// 待分享条目（文件 URL / 文本等）。
    let items: [Any]

    /// 默认构造：空条目时不崩溃（面板显示为空白，调用方应优先给出失败反馈）。
    init(items: [Any] = []) {
        self.items = items
    }

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.excludedActivityTypes = nil
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {
        // 条目由 SwiftUI 的呈现周期驱动；面板打开后无需增量更新。
    }
}

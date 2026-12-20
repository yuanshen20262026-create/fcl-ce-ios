import SwiftUI
import UIKit

/// 分享码复制/长按 + FCL↔ZL 转换 UI（T-04/T-05）。
struct LayoutShareView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var code = ""
    @State private var feedback = ""
    @State private var converted = false

    private let codec = LayoutShareCodec.shared

    var body: some View {
        Form {
            Section("导出分享码") {
                if let layout = container.layoutStore.list().first {
                    Text(codec.encode(layout))
                        .font(.system(size: 10, design: .monospaced))
                        .lineLimit(3)
                        .textSelection(.enabled)
                    Button("复制分享码") {
                        UIPasteboard.general.string = codec.encode(layout)
                        feedback = "已复制（前缀 FCLCE2）"
                    }
                    Button(converted ? "恢复 FCL 格式" : "转换为 ZL 格式") {
                        let next = converted ? layout : codec.convertToZL(layout)
                        try? container.layoutStore.save(next)
                        converted.toggle()
                        feedback = converted ? "已转换为 ZL 基准" : "已恢复 FCL 基准"
                    }
                } else {
                    Text("暂无布局可分享").font(.footnote).foregroundStyle(.secondary)
                }
            }
            Section("导入分享码") {
                TextField("粘贴 FCLCE1/FCLCE2 分享码", text: $code)
                    .textFieldStyle(.roundedBorder)
                Button("导入") { importCode() }
            }
            if !feedback.isEmpty {
                Section { Text(feedback).font(.footnote) }
            }
        }
        .navigationTitle("布局分享")
    }

    private func importCode() {
        do {
            let layout = try codec.decode(code)
            try? container.layoutStore.save(layout)
            feedback = "已导入：\(layout.layoutName)"
        } catch let error as FclError {
            feedback = "导入失败：\(error.reason)"
        } catch {
            feedback = "导入失败：\(error.localizedDescription)"
        }
    }
}

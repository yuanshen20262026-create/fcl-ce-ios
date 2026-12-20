import SwiftUI

/// 失败人话化诊断 + 日志分享（N-06）。
struct MultiplayerDiagnosisView: View {
    @State private var logLine = ""
    @State private var conclusion = ""

    private let service = MultiplayerService.shared

    var body: some View {
        Form {
            Section("粘贴一行联机日志") {
                TextField("例如：connection timed out", text: $logLine)
                    .textFieldStyle(.roundedBorder)
                Button("分析") { conclusion = service.diagnose(logLine: logLine) }
            }
            if !conclusion.isEmpty {
                Section("诊断结论") {
                    Text(conclusion).font(.footnote)
                }
            }
            Section {
                Button("导出反馈包") {
                    _ = try? FeedbackBundleService.shared.exportFile()
                }
            }
        }
        .navigationTitle("联机诊断")
    }
}

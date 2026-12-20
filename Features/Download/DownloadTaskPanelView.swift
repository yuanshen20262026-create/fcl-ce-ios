import SwiftUI

/// 全局下载任务面板（D-10/D-11/T-11）：实时状态、取消、清理已完成。
struct DownloadTaskPanelView: View {
    @EnvironmentObject private var container: AppContainer
    @Environment(\.presentationMode) private var presentationMode

    private var tasks: [DownloadTask] {
        container.downloadTaskStore.list()
    }

    var body: some View {
        NavigationView {
            List {
                if tasks.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "tray")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text("暂无下载任务").font(.footnote).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                } else {
                    ForEach(tasks) { task in
                        taskRow(task)
                    }
                }
            }
            .navigationTitle("下载任务")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { presentationMode.wrappedValue.dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清理已完成") {
                        try? container.downloadTaskStore.clearCompleted()
                    }
                }
            }
            .onAppear {
                container.downloadTaskStore.recoverPending()
            }
        }
    }

    private func taskRow(_ task: DownloadTask) -> some View {
        HStack {
            Image(systemName: statusIcon(task.state))
                .foregroundStyle(statusColor(task.state))
            VStack(alignment: .leading, spacing: 3) {
                Text(task.displayName).font(.headline)
                Text(statusText(task.state))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if task.state == .running || task.state == .pending {
                Button("取消") {
                    container.downloadService.cancel(id: task.id)
                    try? container.downloadTaskStore.remove(identifier: task.id)
                }
                .font(.caption)
                .foregroundStyle(.red)
            }
        }
    }

    private func statusIcon(_ state: DownloadState) -> String {
        switch state {
        case .pending: return "clock"
        case .running: return "arrow.down.circle"
        case .paused: return "pause.circle"
        case .completed: return "checkmark.circle"
        case .failed: return "exclamationmark.triangle"
        case .cancelled: return "xmark.circle"
        }
    }

    private func statusColor(_ state: DownloadState) -> Color {
        switch state {
        case .completed: return .green
        case .failed: return .red
        case .running: return .blue
        default: return .secondary
        }
    }

    private func statusText(_ state: DownloadState) -> String {
        switch state {
        case .pending: return "排队中"
        case .running: return "下载中"
        case .paused: return "已暂停（可续传）"
        case .completed: return "已完成并校验"
        case .failed: return "失败"
        case .cancelled: return "已取消"
        }
    }
}

import SwiftUI

/// 联机教程入口 + 会话选择（N-01/N-02）。
struct MultiplayerHomeView: View {
    @EnvironmentObject private var container: AppContainer

    private var sessions: [MultiplayerSession] { container.sessionStore.list() }

    var body: some View {
        NavigationView {
            List {
                Section("教程") {
                    NavigationLink("联机使用说明") {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("局域网开房 / 加入").font(.headline)
                                Text("同一 Wi-Fi 下，一方开启局域网世界，另一方在多人游戏列表加入。")
                                Text("中继联机为 spike 项，当前仅提供节点配置，连通性待真机验证。")
                                    .foregroundStyle(.secondary)
                            }
                            .padding()
                        }
                        .navigationTitle("联机说明")
                    }
                }
                Section("会话") {
                    ForEach(sessions) { session in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(session.mode == .lan ? "局域网会话" : "中继会话")
                                .font(.headline)
                            Text(session.serverAddress.isEmpty ? "本地开房" : session.serverAddress)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    NavigationLink("节点列表") {
                        RelayNodeListView().environmentObject(container)
                    }
                    NavigationLink("开房 / 加入") {
                        RoomListView().environmentObject(container)
                    }
                    NavigationLink("故障诊断") {
                        MultiplayerDiagnosisView()
                    }
                }
            }
            .navigationTitle("联机")
        }
    }
}

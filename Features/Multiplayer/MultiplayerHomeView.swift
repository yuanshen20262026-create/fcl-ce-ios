import SwiftUI

/// 联机教程入口 + 会话 + 红石/陶瓦入口 + 第三方联机开关 + 联机日志导出（N-01/N-02/N-09）。
/// v0.3.3：接入红石联机与陶瓦联机（启动器层），如实标注能力边界（隧道/陶瓦内核未集成）。
struct MultiplayerHomeView: View {
    @EnvironmentObject private var container: AppContainer

    @State private var thirdPartyEnabled = false
    @State private var logFeedback = ""
    @State private var sharedLog: SharedLogFile?

    /// 分享用文件包装（`URL` 不满足 `Identifiable`）。
    private struct SharedLogFile: Identifiable {
        let id = UUID()
        let url: URL
    }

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
                                Text("红石联机（启动器层）").font(.headline)
                                Text("节点拉取与测速、本地端口探测、公网地址解析、失败诊断真实可用；隧道内核（hongshic）未集成，不打包第三方可执行文件，启动只会进入「未集成」失败态。")
                                    .foregroundStyle(.secondary)
                                Text("陶瓦联机（Terracotta）").font(.headline)
                                Text("用户须知、开关、邀请码基本格式检查与状态流转可用；Terracotta / EasyTier 内核未集成（iOS 无 VPNService），无法真正开房或加入房间。")
                                    .foregroundStyle(.secondary)
                                Text("以上均为启动器层能力，进入游戏仍需运行时（真机）。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding()
                        }
                        .navigationTitle("联机说明")
                    }
                }

                Section {
                    Toggle("启用多人联机（第三方）", isOn: $thirdPartyEnabled)
                        .onChange(of: thirdPartyEnabled) { newValue in
                            try? container.configStore.updateThirdPartyMultiplayer(newValue)
                            MultiplayerLogService.shared.record("多人联机（第三方）开关：\(newValue ? "开启" : "关闭")")
                        }
                    Text("启用即表示你承诺：在整个多人联机过程中严格遵守所在国家或地区的全部法律法规。Terracotta 为第三方开源免费软件，连接成功后房间内玩家 P2P 直连，不经过第三方服务器中转。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("多人联机（第三方）")
                }

                Section {
                    NavigationLink("红石联机") {
                        HongshiRelayView().environmentObject(container)
                    }
                    NavigationLink("陶瓦联机（Terracotta）") {
                        TerracottaView().environmentObject(container)
                    }
                    Text("能力边界：节点/端口/地址解析/诊断已可用；红石隧道与陶瓦联机内核未集成（不打包第三方可执行文件），启动只会进入「未集成」失败态，不会伪造连接成功、房间或邀请码。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("多人联机入口")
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
                        MultiplayerDiagnosisView().environmentObject(container)
                    }
                }

                Section {
                    Button("导出联机日志") { exportMultiplayerLog() }
                    if !logFeedback.isEmpty {
                        Text(logFeedback).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("联机日志")
                } footer: {
                    Text("合并 logs/launcher.log 尾部（≤32KB / ≤400 行）与本次联机操作记录（logs/multiplayer.log），落盘到 temp 后弹系统分享面板；无日志时明确提示。")
                }
            }
            .navigationTitle("联机")
            .onAppear {
                thirdPartyEnabled = container.configStore.isThirdPartyMultiplayerEnabled
            }
            .sheet(item: $sharedLog) { file in
                ActivityShareSheet(items: [file.url])
            }
        }
    }

    private func exportMultiplayerLog() {
        switch MultiplayerLogService.shared.exportLog() {
        case .success(let url):
            logFeedback = "已生成联机日志：\(url.lastPathComponent)"
            sharedLog = SharedLogFile(url: url)
        case .failure(let error):
            logFeedback = error.reason
            sharedLog = nil
        }
    }
}

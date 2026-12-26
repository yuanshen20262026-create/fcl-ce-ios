import SwiftUI

/// 联机教程入口 + 会话 + 红石/陶瓦入口 + 第三方联机开关 + 联机日志导出（N-01/N-02/N-09）。
/// v0.3.3.1：红石隧道改为纯 Swift 主机侧协议实现、陶瓦为 iOS 特供兼容模式（均仅 FCL-CE iOS 互通），如实标注能力边界。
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
                                Text("红石联机").font(.headline)
                                Text("节点拉取与测速、本地端口探测、公网地址复制、失败诊断可用；主机侧隧道由纯 Swift 实现，经红石中继 8080 控制 / 8000 数据端口转发到本机 127.0.0.1:端口。好友在 Minecraft「多人游戏 → 直接连接」输入公网地址即可（需先在游戏内对局域网开放）。")
                                    .foregroundStyle(.secondary)
                                Text("陶瓦联机（Terracotta，iOS 特供兼容模式）").font(.headline)
                                Text("房主用红石中继隧道真实开房并生成 iOS 特供邀请码（FCLI1-…），客人输入邀请码（或直接粘贴 主机:端口）经 TCP 探测后可加入。仅 FCL-CE iOS 之间互通，非官方 Terracotta / EasyTier 协议，官方陶瓦网络不互通。")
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
                    Text("启用即表示你承诺：在整个多人联机过程中严格遵守所在国家或地区的全部法律法规。Terracotta 是第三方开源免费软件。iOS 特供兼容模式通过红石中继服务器转发流量（并非 P2P 直连，官方 Terracotta 的 P2P 技术未集成），仅 FCL-CE iOS 用户互通；联机体验取决于中继节点与各参与者网络状况。")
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
                    Text("能力边界：红石隧道与陶瓦 iOS 特供兼容模式已真实可用（仅 FCL-CE iOS 互通，非官方 Terracotta 协议，官方陶瓦网络不互通，且不打包第三方可执行文件）；进入游戏本体仍需运行时（真机）。")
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

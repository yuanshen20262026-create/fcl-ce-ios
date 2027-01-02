import SwiftUI

/// 联机页（v0.4.0 按安卓 `ui_multiplayer` 重做）：
/// 左列三入口（陶瓦 / 红石 / 关于）+ 右侧「启用多人联机」开关与联机日志导出 +
/// 开房 / 加入两份教程入口 + 红石节点区。
/// 既有 7 项功能（教程、开关、红石、陶瓦、会话、节点/开房/诊断、日志导出）全部保留，按安卓分区归位。
/// v0.3.3.1 能力边界：红石隧道为纯 Swift 主机侧协议实现、陶瓦为 iOS 特供兼容模式（均仅 FCL-CE iOS 互通）。
struct MultiplayerHomeView: View {
    @EnvironmentObject private var container: AppContainer

    @State private var entry: MultiplayerEntry = .hongshi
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
            GeometryReader { proxy in
                let wide = proxy.size.width >= 560
                VStack(spacing: 0) {
                    topBar
                    Divider()
                    if wide {
                        HStack(alignment: .top, spacing: 0) {
                            leftColumn
                                .frame(width: 150)
                            Divider()
                            entryContent
                                .frame(maxWidth: .infinity)
                        }
                    } else {
                        VStack(spacing: 0) {
                            compactEntries
                            Divider()
                            entryContent
                        }
                    }
                }
            }
            .navigationTitle("联机")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                thirdPartyEnabled = container.configStore.isThirdPartyMultiplayerEnabled
            }
            .sheet(item: $sharedLog) { file in
                ActivityShareSheet(items: [file.url])
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - 顶部：开关 + 日志导出

    private var topBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Toggle("启用多人联机（第三方）", isOn: $thirdPartyEnabled)
                    .onChange(of: thirdPartyEnabled) { newValue in
                        try? container.configStore.updateThirdPartyMultiplayer(newValue)
                        MultiplayerLogService.shared.record("多人联机（第三方）开关：\(newValue ? "开启" : "关闭")")
                    }
                Button {
                    exportMultiplayerLog()
                } label: {
                    Label("导出联机日志", systemImage: "square.and.arrow.up")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
            }
            if !logFeedback.isEmpty {
                Text(logFeedback)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text("启用即表示你承诺：在整个多人联机过程中严格遵守所在国家或地区的全部法律法规。Terracotta 是第三方开源免费软件；iOS 特供兼容模式通过红石中继服务器转发流量（并非 P2P 直连），仅 FCL-CE iOS 用户互通。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - 左列三入口

    private var leftColumn: some View {
        VStack(spacing: 8) {
            ForEach(MultiplayerEntry.allCases) { item in
                entryButton(item)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
    }

    private var compactEntries: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(MultiplayerEntry.allCases) { item in
                    entryButton(item)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
    }

    private func entryButton(_ item: MultiplayerEntry) -> some View {
        Button {
            entry = item
        } label: {
            HStack(spacing: 6) {
                Image(systemName: item.iconName).font(.footnote)
                Text(item.rawValue).font(.footnote)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(entry == item ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06))
            )
            .foregroundStyle(entry == item ? Color.accentColor : Color.secondary)
        }
        .buttonStyle(PlainButtonStyle())
    }

    // MARK: - 入口内容

    @ViewBuilder
    private var entryContent: some View {
        switch entry {
        case .terracotta:
            terracottaSection
        case .hongshi:
            hongshiSection
        case .about:
            aboutSection
        }
    }

    private var terracottaSection: some View {
        List {
            Section("陶瓦联机（Terracotta，iOS 特供兼容模式）") {
                NavigationLink("进入陶瓦联机") {
                    TerracottaView().environmentObject(container)
                }
                Text("房主用红石中继隧道真实开房并生成 iOS 特供邀请码（FCLI1-…），客人输入邀请码（或直接粘贴 主机:端口）经 TCP 探测后可加入。仅 FCL-CE iOS 之间互通，非官方 Terracotta / EasyTier 协议，官方陶瓦网络不互通。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Section("教程") {
                NavigationLink("开房教程（房主）") {
                    MultiplayerTutorialView(kind: .host)
                }
                NavigationLink("加入教程（客人）") {
                    MultiplayerTutorialView(kind: .join)
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private var hongshiSection: some View {
        List {
            Section("红石联机") {
                NavigationLink("进入红石联机") {
                    HongshiRelayView().environmentObject(container)
                }
                NavigationLink("节点列表（红石节点区）") {
                    RelayNodeListView().environmentObject(container)
                }
                NavigationLink("开房 / 加入") {
                    RoomListView().environmentObject(container)
                }
                NavigationLink("故障诊断") {
                    MultiplayerDiagnosisView().environmentObject(container)
                }
            }
            Section("红石节点区") {
                Text("节点值用于公网转发；未选择或节点不可达时会给出明确失败原因，不静默回退。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Section("会话（\(sessions.count)）") {
                if sessions.isEmpty {
                    Text("暂无联机会话")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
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
            }
        }
        .listStyle(.insetGrouped)
    }

    private var aboutSection: some View {
        List {
            Section("联机教程") {
                NavigationLink("联机使用说明（总览）") {
                    MultiplayerTutorialView(kind: .overview)
                }
                NavigationLink("开房教程（房主）") {
                    MultiplayerTutorialView(kind: .host)
                }
                NavigationLink("加入教程（客人）") {
                    MultiplayerTutorialView(kind: .join)
                }
            }
            Section("能力边界") {
                Text("红石隧道与陶瓦 iOS 特供兼容模式已真实可用（仅 FCL-CE iOS 互通，非官方 Terracotta 协议，官方陶瓦网络不互通，且不打包第三方可执行文件）；进入游戏本体仍需运行时（真机）。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text("以上均为启动器层能力，进入游戏仍需运行时（真机）。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Section("日志") {
                Text("合并 logs/launcher.log 尾部（≤32KB / ≤400 行）与本次联机操作记录（logs/multiplayer.log），落盘到 temp 后弹系统分享面板；无日志时明确提示。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Button {
                    exportMultiplayerLog()
                } label: {
                    Label("导出联机日志", systemImage: "square.and.arrow.up")
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    // MARK: - 日志导出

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

/// 联机页左列的三条入口（对齐安卓 `ui_multiplayer`）。
enum MultiplayerEntry: String, CaseIterable, Identifiable {
    case terracotta = "陶瓦"
    case hongshi = "红石"
    case about = "关于"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .terracotta: return "square.grid.2x2"
        case .hongshi: return "antenna.radiowaves.left.and.right"
        case .about: return "info.circle"
        }
    }
}

/// 联机教程（开房 / 加入 / 总览三份内容，本地内置文本）。
struct MultiplayerTutorialView: View {
    enum Kind {
        case overview
        case host
        case join
    }

    let kind: Kind

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                switch kind {
                case .overview:
                    Text("局域网开房 / 加入").font(.headline)
                    Text("同一 Wi-Fi 下，一方开启局域网世界，另一方在多人游戏列表加入。")
                    Text("红石联机").font(.headline)
                    Text("节点拉取与测速、本地端口探测、公网地址复制、失败诊断可用；主机侧隧道由纯 Swift 实现，经红石中继 8080 控制 / 8000 数据端口转发到本机 127.0.0.1:端口。好友在 Minecraft「多人游戏 → 直接连接」输入公网地址即可（需先在游戏内对局域网开放）。")
                        .foregroundStyle(.secondary)
                    Text("陶瓦联机（Terracotta，iOS 特供兼容模式）").font(.headline)
                    Text("房主用红石中继隧道真实开房并生成 iOS 特供邀请码（FCLI1-…），客人输入邀请码（或直接粘贴 主机:端口）经 TCP 探测后可加入。仅 FCL-CE iOS 之间互通，非官方 Terracotta / EasyTier 协议，官方陶瓦网络不互通。")
                        .foregroundStyle(.secondary)
                case .host:
                    Text("开房（房主）").font(.headline)
                    Text("1. 先在 Minecraft 里进入世界并对局域网开放（记下端口）。")
                    Text("2. 回到启动器「联机 → 红石 → 开房 / 加入」，选择节点并创建房间。")
                    Text("3. 把生成的房间地址 / 陶瓦邀请码发给好友。")
                    Text("4. 好友连上后，你在 Minecraft「多人游戏」里会看到对应会话。")
                        .foregroundStyle(.secondary)
                case .join:
                    Text("加入（客人）").font(.headline)
                    Text("1. 拿到房主给的公网地址（主机:端口）或陶瓦邀请码。")
                    Text("2. 在「联机 → 红石 → 开房 / 加入」粘贴地址，或「陶瓦」输入邀请码。")
                    Text("3. 连接成功后，在 Minecraft「多人游戏 → 直接连接」输入同一地址即可进入。")
                    Text("4. 连不上时打开「故障诊断」查看具体失败原因（不静默失败）。")
                        .foregroundStyle(.secondary)
                }
                Text("以上均为启动器层能力，进入游戏仍需运行时（真机）。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
        .navigationTitle("联机说明")
        .navigationBarTitleDisplayMode(.inline)
    }
}

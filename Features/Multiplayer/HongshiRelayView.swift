import SwiftUI
import UIKit

/// 红石联机（N-03/N-04/N-05/N-06/N-08）：
/// 节点选择与刷新、本地游戏端口检测、纯 Swift 红石中继隧道启停、公网地址复制/长按复制、
/// 隧道实时日志、内核日志解析与失败诊断。
struct HongshiRelayView: View {
    @EnvironmentObject private var container: AppContainer
    @StateObject private var tunnel = HongshiTunnelService.shared

    @State private var selectedIdentifier = ""
    @State private var portText = ""
    @State private var status = ""
    @State private var feedback = ""
    @State private var isRefreshing = false
    @State private var isDetecting = false
    @State private var logInput = ""
    @State private var parsedAddress = ""
    @State private var diagnosis = ""
    @State private var revision = 0

    private var nodes: [RelayNode] {
        _ = revision
        return container.relayNodeStore.list()
    }

    private var selectedNode: RelayNode? {
        if let match = nodes.first(where: { $0.identifier == selectedIdentifier }) {
            return match
        }
        return nodes.first
    }

    /// 公网地址直接取运行态地址（不伪造、不长期保留旧地址）。
    private var publicAddress: String {
        if case .running(let address) = tunnel.state {
            return address
        }
        return ""
    }

    private var recentLogs: [String] {
        Array(tunnel.logs.suffix(40))
    }

    var body: some View {
        Form {
            Section {
                ForEach(nodes, id: \.identifier) { node in
                    Button { selectNode(node) } label: { nodeRow(node) }
                    .buttonStyle(PlainButtonStyle())
                }
                if nodes.isEmpty {
                    Text("暂无中继节点：请点「刷新官方节点」（官方接口不可用时自动回退内置种子节点）")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Button(isRefreshing ? "正在刷新官方节点…" : "刷新官方节点") { refreshNodes() }
                    .disabled(isRefreshing)
                if !feedback.isEmpty {
                    Text(feedback).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("中继节点（\(nodes.count)）")
            } footer: {
                Text("排序：自定义置顶，其后按 TCP 延迟升序（\(Int(HongshiNodeService.probeTimeoutSeconds * 1000)) ms 超时），不可达排后不丢弃。节点端口 4396 仅用于测速，隧道固定使用节点主机名 + 8080 控制 / 8000 数据端口。")
            }

            Section {
                TextField("自动检测后填入，或手动输入（例如 25565）", text: $portText)
                    .keyboardType(.numberPad)
                Button(isDetecting ? "正在检测本地端口…" : "检测端口") { detectPorts() }
                    .disabled(isDetecting)
                if !status.isEmpty {
                    Text(status).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("游戏端口")
            } footer: {
                Text("请先在游戏内对局域网开放；检测会并发探测 127.0.0.1 的 \(LocalPortProbe.candidatePorts().count) 个候选端口（每端口 150 ms 超时）。")
            }

            Section {
                Button(tunnel.state.isActive ? "停止红石联机" : "启动红石联机") { toggleTunnel() }
                Text(tunnel.state.summary)
                    .font(.footnote)
                    .foregroundStyle(tunnel.state.isBlocking ? Color.orange : Color.secondary)
                if !tunnel.lastArguments.isEmpty {
                    Text("调用参数（兼容口径）：" + tunnel.lastArguments.joined(separator: " "))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("红石隧道")
            } footer: {
                Text("主机侧隧道由纯 Swift 实现：连接红石中继 节点主机:8080 建立控制隧道，经 节点主机:8000 数据端口把好友流量转发到本机 127.0.0.1:端口。好友在 Minecraft「多人游戏 → 直接连接」输入上方公网地址即可（需先在游戏内对局域网开放；HTTP/TLS 扫描探测会被直接丢弃）。游戏本体运行仍需运行时（iOS 启动器暂不能自动拉起游戏）。")
            }

            Section {
                if publicAddress.isEmpty {
                    Text("暂无公网地址（隧道运行中才会显示）").font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text(publicAddress)
                        .font(.body.monospaced())
                        .onLongPressGesture { copyPublicAddress() }
                    Button("复制公网地址") { copyPublicAddress() }
                }
            } header: {
                Text("公网地址")
            } footer: {
                Text("公网地址取自中继 create_tunnel 响应（节点主机:分配端口），长按地址行或点按钮复制；未运行时不显示旧地址。")
            }

            Section {
                if recentLogs.isEmpty {
                    Text("暂无隧道日志（启动后显示真实协议事件）")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(recentLogs.enumerated()), id: \.offset) { pair in
                                Text(pair.element)
                                    .font(.caption2.monospaced())
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .frame(minHeight: 80, maxHeight: 180)
                }
            } header: {
                Text("隧道日志（最近 \(recentLogs.count) 行 / 共 \(tunnel.logs.count) 行）")
            }

            Section {
                TextEditor(text: $logInput)
                    .frame(minHeight: 88)
                    .font(.caption.monospaced())
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                Button("解析公网地址") { parseAddressFromLog() }
                Button("诊断失败原因") { diagnoseFromLog() }
                if !parsedAddress.isEmpty {
                    Text("解析结果：\(parsedAddress)").font(.footnote)
                }
                if !diagnosis.isEmpty {
                    Text(diagnosis).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("日志粘贴解析 / 失败诊断")
            } footer: {
                Text("粘贴内核输出（或一行日志）：解析会先剥 ANSI 颜色转义，跳过回环/内网地址（127.* / 10.* / 192.168.* / 169.254.* / 172.16–31.* / localhost / ::1）与等于当前游戏端口的端口；诊断覆盖协议失败（拒绝建隧道、数据管道被拒、握手失败、控制连接断开等）与原有 7 条规则。")
            }
        }
        .navigationTitle("红石联机")
        .onAppear {
            if selectedIdentifier.isEmpty {
                selectedIdentifier = nodes.first?.identifier ?? ""
            }
        }
    }

    // MARK: - 子视图

    private func nodeRow(_ node: RelayNode) -> some View {
        HStack {
            Image(systemName: isSelected(node) ? "largecircle.fill.circle" : "circle")
                .foregroundStyle(isSelected(node) ? Color.accentColor : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(node.displayName.isEmpty ? node.endpoint : node.displayName)
                    .font(.subheadline)
                Text("\(node.endpoint) · \(kindLabel(node.kind)) · \(node.latencyMs < 0 ? "未测速 / 不可达" : "\(node.latencyMs) ms")")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .contentShape(Rectangle())
    }

    private func isSelected(_ node: RelayNode) -> Bool {
        selectedNode?.identifier == node.identifier
    }

    private func kindLabel(_ kind: NodeKind) -> String {
        switch kind {
        case .official: return "官方"
        case .seed: return "内置种子"
        case .custom: return "自定义"
        }
    }

    // MARK: - 动作

    private func selectNode(_ node: RelayNode) {
        selectedIdentifier = node.identifier
        MultiplayerLogService.shared.record("红石：选择节点 \(node.displayName)(\(node.endpoint))")
    }

    private func refreshNodes() {
        guard !isRefreshing else { return }
        isRefreshing = true
        feedback = "正在请求官方节点列表（超时 5 秒）…"
        Task {
            let outcome = await HongshiNodeService.fetchOfficialNodes()
            await MainActor.run {
                if outcome.source == .official {
                    try? container.relayNodeStore.replaceOfficial(outcome.nodes)
                } else {
                    try? container.relayNodeStore.replaceSeeds(outcome.nodes)
                }
                revision += 1
                if !nodes.contains(where: { $0.identifier == selectedIdentifier }) {
                    selectedIdentifier = nodes.first?.identifier ?? ""
                }
                feedback = outcome.message
                isRefreshing = false
            }
        }
    }

    private func detectPorts() {
        guard !isDetecting else { return }
        isDetecting = true
        status = "正在检测本地端口…"
        Task {
            let ports = await LocalPortProbe.probeOpenPorts()
            await MainActor.run {
                isDetecting = false
                if let first = ports.first {
                    portText = String(first)
                    status = "检测到开放端口：" + ports.map(String.init).joined(separator: ", ")
                } else {
                    status = "未发现游戏 LAN 端口（请先在游戏内对局域网开放）"
                }
                MultiplayerLogService.shared.record(
                    "红石：端口检测 → " + (ports.isEmpty ? "无开放端口" : ports.map(String.init).joined(separator: ","))
                )
            }
        }
    }

    private func toggleTunnel() {
        if tunnel.state.isActive {
            tunnel.stop()
            parsedAddress = ""
            return
        }
        tunnel.start(node: selectedNode, portText: portText)
    }

    private func copyPublicAddress() {
        guard !publicAddress.isEmpty else {
            feedback = "暂无公网地址可复制"
            return
        }
        UIPasteboard.general.string = publicAddress
        feedback = "已复制公网地址：\(publicAddress)"
        MultiplayerLogService.shared.record("红石：复制公网地址 \(publicAddress)")
    }

    private func currentGamePort() -> Int {
        let trimmed = portText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let port = Int(trimmed), (1...65535).contains(port) else { return -1 }
        return port
    }

    private func parseAddressFromLog() {
        let gamePort = currentGamePort()
        var found: String?
        for line in logInput.components(separatedBy: .newlines) {
            if let address = HongshiDiagnostics.parseEndpoint(line: line, gamePort: gamePort) {
                found = address
                break
            }
        }
        if let address = found {
            parsedAddress = address
            MultiplayerLogService.shared.record("红石：从日志解析到公网地址 \(address)")
        } else {
            parsedAddress = "未在日志中发现公网地址（已跳过回环/内网地址与本地游戏端口）"
            MultiplayerLogService.shared.record("红石：日志未解析到公网地址")
        }
    }

    private func diagnoseFromLog() {
        diagnosis = HongshiDiagnostics.diagnoseFailure(log: logInput)
        MultiplayerLogService.shared.record("红石：失败诊断 → \(diagnosis)")
    }
}

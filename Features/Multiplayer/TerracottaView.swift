import SwiftUI
import UIKit

/// 陶瓦联机（Terracotta，N-09）——「iOS 特供兼容模式」。
/// 不集成官方 Terracotta / EasyTier 内核，改为纯 Swift 红石中继隧道承载开房/加入，
/// 仅支持 FCL-CE iOS 之间互通，非官方 Terracotta 协议，官方陶瓦网络不互通。
struct TerracottaView: View {
    @EnvironmentObject private var container: AppContainer
    @StateObject private var service = TerracottaService.shared

    @State private var codeInput = ""
    @State private var portText = ""
    @State private var portStatus = ""
    @State private var isDetectingPort = false
    @State private var noticeFeedback = ""

    /// 用户须知（保留第三方声明与法律提示，并如实说明 iOS 特供兼容模式）。
    static let userNotice = """
    用户须知

    Terracotta 是第三方开源免费软件，使用中如遇问题请通过相关渠道向开发者反馈。
    iOS 特供兼容模式通过红石中继服务器转发流量（并非 P2P 直连，官方 Terracotta 的 P2P 技术未集成），仅 FCL-CE iOS 用户互通；联机体验取决于中继节点与各参与者网络状况。
    在整个多人联机过程中，你必须严格遵守所在国家或地区的全部法律法规。
    当前 iOS 版为「iOS 特供兼容模式」：不集成官方 Terracotta / EasyTier 内核，由纯 Swift 红石中继隧道承载开房与加入，仅支持 FCL-CE iOS 之间互通；非官方 Terracotta 协议，官方陶瓦网络不互通。
    """

    private var enabled: Bool {
        container.configStore.isThirdPartyMultiplayerEnabled
    }

    /// 房主节点：取节点列表第一个；列表为空时不伪造种子，提示未选择节点并禁用创建。
    private var hostNode: RelayNode? {
        container.relayNodeStore.list().first
    }

    private var hostNodeDisplay: String {
        if let node = hostNode {
            let name = node.displayName.isEmpty ? node.host : node.displayName
            return "\(name)（主机名 \(node.host)，中继 8080/8000）"
        }
        return "未选择节点（请先在「节点列表」刷新或添加节点）"
    }

    private var codeDecodeResult: Result<String, TerracottaCodeError>? {
        let trimmed = TerracottaRoomCode.sanitize(codeInput)
        guard !trimmed.isEmpty else { return nil }
        return TerracottaRoomCode.decode(trimmed)
    }

    private var codeHintColor: Color {
        guard let result = codeDecodeResult else { return Color.secondary }
        switch result {
        case .success: return Color.green
        case .failure: return Color.red
        }
    }

    private var codeHintText: String {
        guard let result = codeDecodeResult else {
            return "输入 iOS 特供邀请码（FCLI1-…）或直接粘贴 主机:端口"
        }
        switch result {
        case .success(let address):
            return "邀请码校验通过，可加入：\(address)"
        case .failure(let error):
            return error.message
        }
    }

    private var isCodeValid: Bool {
        guard let result = codeDecodeResult else { return false }
        if case .success = result { return true }
        return false
    }

    var body: some View {
        Form {
            Section {
                Text(TerracottaService.terracottaKernelStatus)
                Text(TerracottaService.easyTierStatus)
                Text("当前状态：\(service.state.title)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("陶瓦兼容层（iOS 特供，如实标注）")
            } footer: {
                Text("iOS 无 VPNService 且不打包第三方可执行文件：本页用纯 Swift 红石中继隧道承载开房/加入，仅 FCL-CE iOS 之间互通；非官方 Terracotta 协议，官方陶瓦网络不互通。进入游戏仍需运行时。")
            }

            if !enabled {
                Section {
                    Text("请先返回联机首页，阅读用户须知并开启「启用多人联机（第三方）」开关，再使用陶瓦联机。")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }

            if case .waiting = service.state {
                hostSection
                guestSection
                Section {
                    Text(Self.userNotice)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("用户须知")
                }
            } else {
                Section {
                    stateContent
                } header: {
                    Text("陶瓦联机")
                }
            }
        }
        .navigationTitle("陶瓦联机")
        .onDisappear {
            if service.state.isActive {
                service.backToWaiting()
            }
        }
    }

    // MARK: - 房主区（等待态）

    private var hostSection: some View {
        Section {
            Text("房主节点：\(hostNodeDisplay)")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("游戏端口（例如 25565）", text: $portText)
                .keyboardType(.numberPad)
            Button(isDetectingPort ? "正在检测本地端口…" : "检测端口") { detectPorts() }
                .disabled(isDetectingPort)
            if !portStatus.isEmpty {
                Text(portStatus).font(.caption2).foregroundStyle(.secondary)
            }
            Button("开始创建房间") {
                service.startHosting(node: hostNode, portText: portText)
            }
            .disabled(!enabled || isDetectingPort || hostNode == nil)
        } header: {
            Text("我要开房（房主）")
        } footer: {
            Text("先在游戏内对局域网开放，再检测/填写游戏端口。创建后经红石中继隧道生成 iOS 特供邀请码；仅 FCL-CE iOS 客人可加入。")
        }
    }

    // MARK: - 客人区（等待态）

    private var guestSection: some View {
        Section {
            TextField("FCLI1-… 或 主机:端口", text: $codeInput)
                .autocapitalization(.none)
                .disableAutocorrection(true)
            Text(codeHintText)
                .font(.caption2)
                .foregroundStyle(codeHintColor)
            Button("加入房间") {
                service.join(code: codeInput)
            }
            .disabled(!enabled || !isCodeValid)
            if !noticeFeedback.isEmpty {
                Text(noticeFeedback).font(.caption).foregroundStyle(.orange)
            }
        } header: {
            Text("我要加入（客人）")
        } footer: {
            Text("输入房主提供的 iOS 特供邀请码（FCLI1-…）或直接粘贴房主公网地址（主机:端口）。官方陶瓦 / PCL2CE / Scaffolding 邀请码（含 /）不互通，会明确提示。")
        }
    }

    // MARK: - 按状态切换内容

    @ViewBuilder
    private var stateContent: some View {
        switch service.state {
        case .waiting:
            emptyView
        case .hostScanning:
            progressContent(
                title: "正在准备创建房间…",
                detail: "请确认游戏已对局域网开放并填写端口，然后点「开始创建房间」。",
                backTitle: "返回（将关闭房间）"
            )
        case .hostStarting:
            progressContent(
                title: "正在创建房间…",
                detail: "正在通过红石中继隧道创建房间并生成 iOS 特供邀请码（公网地址来自中继响应）。",
                backTitle: "返回（将关闭房间）"
            )
        case .hostOK(let code):
            hostOKContent(code: code)
        case .guestStarting:
            progressContent(
                title: "正在准备加入房间…",
                detail: "邀请码校验通过，即将探测房间地址。",
                backTitle: "返回（不会影响其他玩家）"
            )
        case .guestConnecting:
            progressContent(
                title: "正在加入房间…",
                detail: "正在用 TCP 探测房主公网地址（约 \(Int(TerracottaService.guestProbeTimeoutSeconds)) 秒超时）。",
                backTitle: "返回（不会影响其他玩家）"
            )
        case .guestOK(let address):
            guestOKContent(address: address)
        case .exception(let failure):
            exceptionContent(failure)
        }
    }

    private var emptyView: some View {
        Text("请从等待页选择开房或加入。").font(.footnote).foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func progressContent(title: String, detail: String, backTitle: String) -> some View {
        HStack(spacing: 8) {
            ProgressView()
            Text(title).font(.subheadline)
        }
        Text(detail)
            .font(.caption2)
            .foregroundStyle(.secondary)
        Button(backTitle) { service.backToWaiting() }
    }

    @ViewBuilder
    private func hostOKContent(code: String) -> some View {
        Text("房间已创建").font(.headline)
        Text("iOS 特供邀请码（仅 FCL-CE iOS 互通）").font(.caption).foregroundStyle(.secondary)
        Text(code)
            .font(.body.monospaced())
            .onLongPressGesture { copyText(code, toast: "邀请码已复制到剪贴板") }
        Button("复制邀请码") { copyText(code, toast: "邀请码已复制到剪贴板") }
        if !noticeFeedback.isEmpty {
            Text(noticeFeedback).font(.caption2).foregroundStyle(.secondary)
        }
        Text("公网地址：").font(.caption).foregroundStyle(.secondary)
        Text(service.hostAddress)
            .font(.body.monospaced())
            .onLongPressGesture { copyText(service.hostAddress, toast: "公网地址已复制到剪贴板") }
        Button("复制公网地址") { copyText(service.hostAddress, toast: "公网地址已复制到剪贴板") }
        Text("请把邀请码或公网地址发给使用 FCL-CE iOS 的好友：对方在「陶瓦联机 → 我要加入」输入邀请码（或直接粘贴地址）即可。好友进入 Minecraft 后到「多人游戏 → 直接连接」输入该公网地址（你需先在游戏内对局域网开放）。")
            .font(.caption2)
            .foregroundStyle(.secondary)
        Button("返回（关闭房间）") { service.backToWaiting() }
    }

    @ViewBuilder
    private func guestOKContent(address: String) -> some View {
        Text("已连到房间地址").font(.headline)
        Text("房间地址：").font(.caption).foregroundStyle(.secondary)
        Text(address)
            .font(.body.monospaced())
            .onLongPressGesture { copyText(address, toast: "房间地址已复制到剪贴板") }
        Button("复制地址") { copyText(address, toast: "房间地址已复制到剪贴板") }
        Text("已连到房间地址；请启动游戏，在 Minecraft「多人游戏 → 直接连接」中输入下方地址加入房主世界（房主需先对局域网开放；游戏本体运行仍需运行时）。")
            .font(.caption2)
            .foregroundStyle(.secondary)
        Button("返回（不会影响其他玩家）") { service.backToWaiting() }
    }

    @ViewBuilder
    private func exceptionContent(_ failure: TerracottaFailure) -> some View {
        Text(service.state.title).font(.headline)
        Text(failure.message)
            .font(.footnote)
            .foregroundStyle(.orange)
        if !service.lastFailureDetail.isEmpty && service.lastFailureDetail != failure.message {
            Text("详细原因：\(service.lastFailureDetail)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        Button("返回等待（可重试）") { service.backToWaiting() }
    }

    // MARK: - 动作

    private func detectPorts() {
        guard !isDetectingPort else { return }
        isDetectingPort = true
        portStatus = "正在检测本地端口…"
        Task {
            let ports = await LocalPortProbe.probeOpenPorts()
            await MainActor.run {
                isDetectingPort = false
                if let first = ports.first {
                    portText = String(first)
                    portStatus = "检测到开放端口：" + ports.map(String.init).joined(separator: ", ")
                } else {
                    portStatus = "未发现游戏 LAN 端口（请先在游戏内对局域网开放）"
                }
                MultiplayerLogService.shared.record(
                    "陶瓦：端口检测 → " + (ports.isEmpty ? "无开放端口" : ports.map(String.init).joined(separator: ","))
                )
            }
        }
    }

    private func copyText(_ text: String, toast: String) {
        guard !text.isEmpty else { return }
        UIPasteboard.general.string = text
        noticeFeedback = toast
        MultiplayerLogService.shared.record("陶瓦：\(toast)")
    }
}

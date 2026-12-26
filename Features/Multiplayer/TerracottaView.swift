import SwiftUI
import UIKit

/// 陶瓦联机（Terracotta，N-09）：状态流转 UI + 邀请码格式检查 + 用户须知 + 诚实降级。
/// 能力边界：iOS 无 Android `VPNService`，且按约束不打包 Terracotta / EasyTier 可执行文件，
/// 因此开房 / 加入只会进入「未集成」失败态，不伪造 `hostOK` / `guestOK` / 邀请码 / 备用地址。
struct TerracottaView: View {
    @EnvironmentObject private var container: AppContainer
    @StateObject private var service = TerracottaService.shared

    @State private var codeInput = ""
    @State private var noticeFeedback = ""

    /// 与安卓 `terracotta_confirm` / `terracotta_status_uninitialized_desc` 对齐的用户须知。
    static let userNotice = """
    用户须知

    Terracotta 是第三方开源免费软件，使用中如遇问题请通过相关渠道向开发者反馈。
    Terracotta 使用 P2P 技术：连接成功后房间内玩家直连，不经过第三方服务器中转，最终联机体验主要取决于各参与者的网络状况。
    在整个多人联机过程中，你必须严格遵守所在国家或地区的全部法律法规。
    当前 iOS 版未集成陶瓦联机内核（不随包分发），仅提供用户须知、邀请码格式检查与状态流转，不会真正建房或加入房间。
    """

    private var enabled: Bool {
        container.configStore.isThirdPartyMultiplayerEnabled
    }

    private var codeCheck: TerracottaRoomCodeCheck {
        TerracottaService.validateRoomCodeFormat(codeInput)
    }

    private var codeHintColor: Color {
        switch codeCheck {
        case .empty: return Color.secondary
        case .invalid: return Color.red
        case .formatOk: return Color.green
        }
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
                Text("内核元数据（诚实标注）")
            } footer: {
                Text("iOS 版无 Android VPNService，且按约束不打包第三方可执行文件：不编造内核 / EasyTier 版本号。")
            }

            if !enabled {
                Section {
                    Text("请先返回联机首页，阅读用户须知并开启「启用多人联机（第三方）」开关，再使用陶瓦联机。")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }

            Section {
                stateContent
            } header: {
                Text("陶瓦联机")
            }
        }
        .navigationTitle("陶瓦联机")
    }

    // MARK: - 按状态切换内容

    @ViewBuilder
    private var stateContent: some View {
        switch service.state {
        case .waiting:
            waitingContent
        case .hostScanning:
            hostScanningContent
        case .hostStarting:
            progressContent(title: "正在创建房间…", backTitle: "返回（将停止创建房间）")
        case .hostOK(let code):
            hostOKContent(code: code)
        case .guestStarting:
            guestStartingContent
        case .guestConnecting:
            progressContent(title: "正在加入房间…", backTitle: "返回（不会阻止其他玩家加入房间）")
        case .guestOK(let address):
            guestOKContent(address: address)
        case .exception(let failure):
            exceptionContent(failure)
        }
    }

    @ViewBuilder
    private var waitingContent: some View {
        Text("我要开房（房主）").font(.headline)
        Text("创建房间并生成邀请码，与朋友一起游玩")
            .font(.caption)
            .foregroundStyle(.secondary)
        Button("我要开房") { service.requestHost() }
            .disabled(!enabled)

        Divider()

        Text("我要加入（客人）").font(.headline)
        Text("输入房主提供的邀请码加入游戏世界")
            .font(.caption)
            .foregroundStyle(.secondary)
        TextField("邀请码（例如 U/XXXX-XXXX-XXXX-XXXX）", text: $codeInput)
            .textFieldStyle(.roundedBorder)
            .autocapitalization(.allCharacters)
            .disableAutocorrection(true)
        if !codeCheck.hint.isEmpty {
            Text(codeCheck.hint)
                .font(.caption2)
                .foregroundStyle(codeHintColor)
        }
        Button("加入房间") {
            let result = service.requestJoin(code: codeInput)
            switch result {
            case .formatOk:
                noticeFeedback = ""
            case .empty:
                noticeFeedback = "请输入邀请码"
            case .invalid:
                noticeFeedback = "邀请码格式不合法（不能含空白或控制字符，长度不超过 \(TerracottaService.maxRoomCodeLength)）"
            }
        }
        .disabled(!enabled || codeCheck != .formatOk)
        if !noticeFeedback.isEmpty {
            Text(noticeFeedback).font(.caption).foregroundStyle(.orange)
        }

        Divider()

        Text(Self.userNotice)
            .font(.caption2)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var hostScanningContent: some View {
        Text("正在扫描局域网世界").font(.headline)
        Text("请打开存档，按 ESC 选择「对局域网开放」，再选择「开启局域网世界」。")
            .font(.footnote)
            .foregroundStyle(.secondary)
        Button("开始创建房间") { service.startHosting() }
            .disabled(!enabled)
        Button("返回（将同时停止扫描局域网世界）") { service.backToWaiting() }
    }

    @ViewBuilder
    private var guestStartingContent: some View {
        HStack(spacing: 8) {
            ProgressView()
            Text("正在准备加入房间…").font(.subheadline)
        }
        Text("说明：iOS 版未集成陶瓦联机内核，下一步只会进入「未集成」失败态，不会真正加入房间。")
            .font(.caption2)
            .foregroundStyle(.secondary)
        Button("开始加入房间") { service.startJoining(code: codeInput) }
            .disabled(!enabled)
        Button("返回（不会阻止其他玩家加入房间）") { service.backToWaiting() }
    }

    @ViewBuilder
    private func progressContent(title: String, backTitle: String) -> some View {
        HStack(spacing: 8) {
            ProgressView()
            Text(title).font(.subheadline)
        }
        Text("说明：iOS 版未集成陶瓦联机内核，此处不会真正完成，将进入「未集成」失败态。")
            .font(.caption2)
            .foregroundStyle(.secondary)
        Button(backTitle) { service.backToWaiting() }
    }

    @ViewBuilder
    private func hostOKContent(code: String) -> some View {
        Text("房间已创建").font(.headline)
        Text("邀请码（已复制）：").font(.caption).foregroundStyle(.secondary)
        Text(code)
            .font(.body.monospaced())
            .onLongPressGesture { copyText(code, toast: "邀请码已复制到剪贴板") }
        Button("复制邀请码") { copyText(code, toast: "邀请码已复制到剪贴板") }
        Text("请提醒好友在 fclce - 多人联机 或 HMCL / PCL CE 中选择客人模式并输入该邀请码。")
            .font(.caption2)
            .foregroundStyle(.secondary)
        Button("返回（将关闭房间，其他玩家会离开且无法重进）") { service.backToWaiting() }
    }

    @ViewBuilder
    private func guestOKContent(address: String) -> some View {
        Text("已加入房间").font(.headline)
        Text("请启动游戏，进入多人游戏，双击 Terracotta 大厅。备用地址：")
            .font(.caption)
        Text(address)
            .font(.body.monospaced())
            .onLongPressGesture { copyText(address, toast: "备用地址已复制到剪贴板") }
        Button("复制备用地址") { copyText(address, toast: "备用地址已复制到剪贴板") }
        Text("非必要请不要使用该地址。").font(.caption2).foregroundStyle(.secondary)
        Button("返回（不会阻止其他玩家加入房间）") { service.backToWaiting() }
    }

    @ViewBuilder
    private func exceptionContent(_ failure: TerracottaFailure) -> some View {
        Text(service.state.title).font(.headline)
        Text(failure.message)
            .font(.footnote)
            .foregroundStyle(.orange)
        Button("返回等待（请重试）") { service.dismissException() }
        Button("回到等待页") { service.backToWaiting() }
    }

    // MARK: - 动作

    private func copyText(_ text: String, toast: String) {
        UIPasteboard.general.string = text
        noticeFeedback = toast
        MultiplayerLogService.shared.record("陶瓦：\(toast)")
    }
}

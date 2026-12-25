import SwiftUI

/// 运行时自检视图（M2 + M3 前置）：
/// 直观展示「真实 Metal 纯色帧 + 真实 JIT 探测结论 + JRE 运行时资产清单 + 能力快照 + 输入事件分发」，
/// 顶部与底部均明确「游戏运行时未集成、start() 仍失败、不代表游戏可玩」。
/// 复用 `GameSurfaceHostingView` / `MetalSurfaceTelemetry`，不另造渲染通道。
struct RuntimeSelfCheckView: View {
    @StateObject private var telemetry = MetalSurfaceTelemetry()
    @State private var jitReport = JitProbeReport(conclusion: "尚未探测")
    @State private var capability: RuntimeCapability = .launcherOnly
    @State private var inputSnapshot = InputBridgeSnapshot()
    @State private var inputTestResult: String = "尚未发送测试事件"
    @State private var startResult: String = "未调用 start()（JVM 尚未集成）"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                honestyBanner
                metalCard
                jitCard
                jreAssetCard
                capabilityCard
                inputCard
                startCard
                reloadButton
            }
            .padding()
        }
        .navigationTitle("运行时自检")
        .onAppear {
            reloadAll()
        }
    }

    // MARK: - 卡片

    private var honestyBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("游戏运行时未集成", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            Text("M2 / M3 前置仅验证底层能力并规划 JRE 资产清单与 JVM 参数：Metal 纯色帧、JIT 真实探测、输入事件分发、资产元数据与 SHA-256 校验能力。start() 仍失败、status() 恒为 .notIntegrated，不代表游戏可玩。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var metalCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Metal 成帧（真实纯色帧）", systemImage: "rectangle.on.rectangle")
                .font(.headline)
            GameSurfaceHostingView(rendererName: "M2-ColorFrame", telemetry: telemetry)
                .frame(height: 180)
                .cornerRadius(10)
            Text(telemetry.snapshot.summary())
                .font(.footnote)
            Text("最近帧时间：\(formattedDate(telemetry.snapshot.lastFrameAt))")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("清屏固定色 RGB(0.12, 0.35, 0.68)，仅验证成帧管线，非游戏画面。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var jitCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("JIT 真实探测", systemImage: "cpu")
                .font(.headline)
            Text("判定：\(jitReport.capability.rawValue)（isUsable=\(jitReport.capability.isUsable)）")
                .font(.subheadline.bold())
            Text(jitReport.conclusion)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Group {
                Text("kern.hv_vmm_present=\(jitReport.hvVmmPresent.map { "\($0)" } ?? "不可用")")
                Text("kern.osrelease=\(jitReport.osRelease ?? "不可用")")
                Text("hw.machine=\(jitReport.machine ?? "不可用")")
                Text("p_flag=\(jitReport.processFlags.map { String(format: "0x%08x", $0) } ?? "不可用")")
                Text("CS_DEBUGGED=\(jitReport.csDebugged) · P_TRACED=\(jitReport.pTraced)")
                Text("executableMemory=\(jitReport.executableMemory.detail)")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            Text(JitManager.shared.guidance(for: jitReport.capability))
                .font(.caption)
                .foregroundStyle(.orange)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var jreAssetCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("JRE 运行时资产（M3 前置清单）", systemImage: "archivebox")
                .font(.headline)
            ForEach(JreAssetCatalog.all) { asset in
                let plan = JreAssetCatalog.deploymentPlan(for: asset)
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(asset.version) · \(asset.fileName)")
                        .font(.subheadline.bold())
                    Group {
                        Text("字节数：\(asset.formattedByteCount)")
                        Text("SHA-256 前 16 位：\(asset.shortSHA256)")
                        Text("架构：\(asset.architecture) · 解释器：\(asset.interpreter.displayName)（requiresJIT=\(asset.interpreter.requiresJIT)）")
                        Text("部署目标：\(plan.runtimeRoot.path)")
                        Text("关键 dylib：\(asset.keyDylibRelativePaths.count) 项")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
            }
            Text("资产未随包；需真机侧载环境下载校验后 dlopen；JVM 拉起 / 显示桥 / 图形转译 / 输入注入属 M3–M5，尚未集成。")
                .font(.footnote)
                .foregroundStyle(.orange)
            Text("Half-JIT 资产的官方 SHA-256 未探明，清单留空，禁止臆造或静默通过校验。本页仅展示清单与路径规划，不提供「一键下载并运行」入口。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var capabilityCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("能力快照", systemImage: "checklist")
                .font(.headline)
            Text(capability.summary())
                .font(.footnote)
            Text("isGameRuntimeReady=\(capability.isGameRuntimeReady()) · isLauncherOnly=\(capability.isLauncherOnly())")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let jitDetail = capability.jitDetail {
                Text("JIT 证据：\(jitDetail)").font(.caption).foregroundStyle(.secondary)
            }
            if let graphicsDetail = capability.graphicsDetail {
                Text("图形证据：\(graphicsDetail)").font(.caption).foregroundStyle(.secondary)
            }
            if let inputDetail = capability.inputDetail {
                Text("输入证据：\(inputDetail)").font(.caption).foregroundStyle(.secondary)
            }
            if let probedAt = capability.probedAt {
                Text("探测时间：\(formattedDate(probedAt))").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("输入事件管线", systemImage: "hand.tap")
                .font(.headline)
            Button("发送测试事件（keyDown / keyUp space）") {
                runInputSelfTest()
            }
            .buttonStyle(.bordered)
            Text(inputSnapshot.summary())
                .font(.footnote)
            Text(inputTestResult)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("事件仅分发给本页临时监听并立即注销，未注入游戏；GLFW 键码 space=\(InputBridge.shared.glfwCode(for: "space").map { "\($0)" } ?? "未知")")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var startCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("启动能力验证", systemImage: "bolt.slash")
                .font(.headline)
            Button("调用 RuntimeBridge.start()（应如实失败）") {
                verifyStart()
            }
            .buttonStyle(.bordered)
            Text(startResult)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var reloadButton: some View {
        Button(action: reloadAll) {
            Label("重新探测", systemImage: "arrow.clockwise")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
    }

    // MARK: - 动作

    /// 统一重新探测：能力快照、JIT 明细与输入管线统计。
    private func reloadAll() {
        capability = RuntimeBridge().capability()
        jitReport = JitManager.shared.probeDetailed()
        inputSnapshot = InputBridge.shared.snapshot()
    }

    /// 输入管线自检：注册临时闭包监听 → 发送事件 → 注销 → 显示分发计数（未注入游戏）。
    private func runInputSelfTest() {
        var received: [String] = []
        let listenerID = InputBridge.shared.addListener { event in
            received.append(String(describing: event))
        }
        InputBridge.shared.send(.keyDown(symbol: "space"))
        InputBridge.shared.send(.keyUp(symbol: "space"))
        InputBridge.shared.removeListener(listenerID)
        inputSnapshot = InputBridge.shared.snapshot()
        inputTestResult = "临时监听收到：\(received.joined(separator: " → "))；监听器已注销；未注入游戏。"
        Logging.note("运行时自检输入管线完成（未注入游戏）：\(inputTestResult)")
    }

    /// 验证禁止静默成功不变量：start() 必须如实返回失败。
    private func verifyStart() {
        startResult = "正在调用 start()…"
        Task {
            let result = await RuntimeBridge().start(command: [], environment: [:])
            await MainActor.run {
                switch result {
                case .success:
                    startResult = "异常：start() 不应返回成功（违反禁止静默成功）"
                    Logging.error("运行时自检发现 start() 违反禁止静默成功不变量")
                case .failure(let error):
                    startResult = "\(error.code)：\(error.reason)（未启动任何进程）"
                }
            }
        }
    }

    private func formattedDate(_ date: Date?) -> String {
        guard let date = date else {
            return "无"
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .medium
        return formatter.string(from: date)
    }
}

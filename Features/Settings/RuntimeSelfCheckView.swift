import SwiftUI

/// 运行时自检视图（M2 + M3 本体）：
/// 直观展示「真实 Metal 纯色帧 + 真实 JIT 探测结论 + JRE 资产清单与部署路径 + JNI/JVM 链路 + 能力快照 + 输入事件分发」，
/// 顶部明确「JNI 代码链路已实现但须真机验证、本版仍不能进游戏、start() 仍失败」。
/// 复用 `GameSurfaceHostingView` / `MetalSurfaceTelemetry`，不另造渲染通道。
struct RuntimeSelfCheckView: View {
    @StateObject private var telemetry = MetalSurfaceTelemetry()
    @State private var jitReport = JitProbeReport(conclusion: "尚未探测")
    @State private var capability: RuntimeCapability = .launcherOnly
    @State private var inputSnapshot = InputBridgeSnapshot()
    @State private var inputTestResult: String = "尚未发送测试事件"
    @State private var startResult: String = "未调用 start()（游戏运行时未集成）"
    @State private var jniResult: JniLaunchResult = JniLaunchResult(
        outcome: .failed(.deviceVerificationRequired("尚未执行链路探测")),
        iosDebuggerPreconditions: JniAbi.iosDebuggerPreconditions
    )

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                honestyBanner
                metalCard
                jitCard
                jreAssetCard
                jniChainCard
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
            Label("JNI 代码链路已实现，但真机未验证、仍不能进游戏", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            Text("M3 本体已用原创 JNI 1.8 ABI 声明实现 dlopen/dlsym → JNI_CreateJavaVM → GetVersion 门控 → 最小 JDK 引导类字节码自检的代码链路，但本版未随包附带 JRE、未做真机验证。须真机侧载 + 部署 JRE 后验证；start() 仍失败、status() 恒为 .notIntegrated、isGameRuntimeReady() 恒 false，不宣称游戏可玩。")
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
            Text("资产未随包；需真机侧载环境下载校验后由 JvmLauncher 经 dlopen 加载；显示桥 / 方块渲染 / 输入注入属 M4–M5，尚未集成。")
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

    private var jniChainCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("JNI / JVM 链路（M3 本体）", systemImage: "terminal")
                .font(.headline)

            HStack(spacing: 10) {
                Button("静态链路探测（不创建 JVM）") {
                    runJniChainProbe()
                }
                .buttonStyle(.bordered)
                Button("执行 JNI 字节码自检（须已部署 JRE）") {
                    runJniBytecodeSelfCheck()
                }
                .buttonStyle(.borderedProminent)
            }

            Group {
                Text("ABI 布局断言：\(JniAbi.validateStructLayout() ? "通过（JniVMOption=16B / JniVMInitArgs=24B，GetVersion=4）" : "失败：\(JniAbi.layoutDiagnostics() ?? "未知差异")")")
                Text("dlopen 目标：\(jniResult.dlopenTargetPath ?? defaultLibjvmPath)")
                Text("JNI_CreateJavaVM 函数在位：\(jniResult.jniSymbolResolved ? "已解析" : "未解析（静态探测不 dlopen，或未命中符号）")")
                Text("JVM 参数数量：\(jniResult.argumentCount) 条（ignoreUnrecognized=JNI_FALSE）")
                Text("结论：\(jniResult.outcome.rawValue) · 真机字节码验证时间：\(formattedDate(jniResult.verifiedAt))")
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if let javaVersion = jniResult.javaVersion, !javaVersion.isEmpty {
                Text("java.version：\(javaVersion)（真实 JNI 调用返回）")
                    .font(.footnote)
            }
            if let helloOutput = jniResult.helloOutput, !helloOutput.isEmpty {
                Text("System.out.println 文本：\(helloOutput)（无待决 Java 异常）")
                    .font(.footnote)
            }
            if let error = jniResult.error {
                Text("失败原因：\(error.reason)")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }

            if !jniResult.trace.isEmpty {
                Text("执行追踪：").font(.caption.bold())
                ForEach(jniResult.trace.indices, id: \.self) { index in
                    let step = jniResult.trace[index]
                    Text("\(step.succeeded ? "✓" : "✗") \(step.stage)\(step.detail.map { "：\($0)" } ?? "")")
                        .font(.caption)
                        .foregroundStyle(step.succeeded ? .secondary : .orange)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("真机 LLDB 调试前置条件（非 JVM 参数，不会写入 JavaVMInitArgs）：")
                    .font(.caption.bold())
                ForEach(jniResult.iosDebuggerPreconditions, id: \.self) { command in
                    Text(command).font(.caption).foregroundStyle(.secondary)
                }
            }

            Text("诚实边界：代码链路已实现，须真机侧载 + 部署 JRE 后验证；本版仍不能进游戏，不提供「一键运行游戏」按钮。")
                .font(.footnote)
                .foregroundStyle(.orange)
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
            if let jniDetail = capability.jniDetail {
                Text("JNI 证据：\(jniDetail)").font(.caption).foregroundStyle(.secondary)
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

    private var defaultLibjvmPath: String {
        return JreAssetCatalog.deploymentPlan(for: JreAssetCatalog.defaultAsset)
            .keyDylibURLs.first?.path ?? "未知"
    }

    /// 统一重新探测：能力快照、JIT 明细、输入管线统计与 JNI 静态链路。
    private func reloadAll() {
        runJniChainProbe()
        capability = RuntimeBridge.shared.capability()
        jitReport = JitManager.shared.probeDetailed()
        inputSnapshot = InputBridge.shared.snapshot()
    }

    /// JNI 静态链路探测：不 dlopen、不创建 JVM，绝不宣称真机已验证。
    private func runJniChainProbe() {
        let result = RuntimeBridge.shared.probeJniChain()
        jniResult = result
        capability = RuntimeBridge.shared.capability()
        Logging.structured("JNI 静态链路探测", fields: result.logFields())
    }

    /// 真实 JNI 字节码自检（须真机侧载 + 已部署 JRE；异步执行不阻塞主线程）。
    private func runJniBytecodeSelfCheck() {
        let request = RuntimeBridge.shared.defaultJniSelfCheckRequest()
        RuntimeBridge.shared.runJniSelfCheck(request: request) { result in
            self.jniResult = result
            self.capability = RuntimeBridge.shared.capability()
        }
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
            let result = await RuntimeBridge.shared.start(command: [], environment: [:])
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

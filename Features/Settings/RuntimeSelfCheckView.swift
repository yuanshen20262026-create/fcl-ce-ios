import SwiftUI

/// 运行时自检视图（M2 + M3 本体 + M4/M5 代码链路 + R1/R2.1/R2.2 自检）：
/// 直观展示「真实 Metal 成帧 / M4 最小立方体几何自检 / 真实 JIT 探测 / JRE 资产清单与部署路径 /
/// JNI-JVM 链路 / M4 显示桥与结构化转译链 / M5 .minecraft 代码链路 / 能力快照 / 输入事件分发 /
/// v0.3.5 R2.1 内置 JRE 自检 / v0.3.6 R2.2 图形桥自检（7 库 dlopen 探测 + MetalANGLE EGL 初始化探测 + JVM 内输入回环自检；Swift 侧推送本轮未启用）」。
/// 顶部明确「M4/M5 与图形桥均为代码链路、须真机验证、本版仍不能进游戏、start() 仍失败」。
/// 复用 `GameSurfaceHostingView` / `MetalSurfaceTelemetry`，不另造渲染通道。
struct RuntimeSelfCheckView: View {
    @StateObject private var telemetry = MetalSurfaceTelemetry()
    @State private var jitReport = JitProbeReport(conclusion: "尚未探测")
    @State private var capability: RuntimeCapability = .launcherOnly
    @State private var inputSnapshot = InputBridgeSnapshot()
    @State private var inputTestResult: String = "尚未发送测试事件"
    @State private var startResult: String = "未调用 start()（游戏运行时未集成）"
    @State private var jniResult: JniLaunchResult = JniLaunchResult(
        outcome: .failed,
        iosDebuggerPreconditions: JniAbi.iosDebuggerPreconditions,
        error: .deviceVerificationRequired("尚未执行链路探测")
    )

    // M4 状态
    @State private var renderMode: MetalRenderMode = .colorFrame
    @State private var m4Proposal: DisplayBridgeProposal = RuntimeBridge.shared.probeM4Chain()
    @State private var inputForwardingContract: DisplayInputForwardingContract = InputBridge.shared.forwardingContract()
    @State private var forwardTestResult: String = "尚未发送契约映射测试"
    // M4 输入驱动旋转（经 InputBridge 分发，仅作用于自检立方体，未注入游戏）
    @State private var cubeInputState = CubeInputState()
    @State private var cubeRotation: CubeRotationState = .automatic
    @State private var inputListenerID: ListenerID? = nil
    @State private var isDraggingSurface: Bool = false

    // M5 状态
    @State private var m5LayoutLines: [String] = MinecraftDirectoryLayout.defaultLayout.layoutLines()
    @State private var m5ChainSummary: String = "尚未运行 M5 样例链路"
    @State private var m5PreviewSummary: String = "尚未生成命令行预览"
    @State private var m5SampleGameArgs: [String] = []
    @State private var m5Warnings: [String] = []
    @State private var localScanResult: LocalScanResult? = nil

    // v0.3.4 R1 内置运行时资产清点（仅在 reloadAll 刷新，不在视图初始化时同步扫描；扫描在后台队列执行）
    @State private var embeddedRuntimeReport: EmbeddedRuntimeInventoryReport? = nil
    // 清点请求序号：仅用于丢弃过期回写，避免重复触发 reloadAll 时旧结果覆盖新结果
    @State private var embeddedRuntimeScanSequence: Int = 0

    // v0.3.5 R2.1 内置 JRE 启动自检（JNI 自检接入 + JLI 最小主类自检）
    @State private var selectedJavaMajor: BundledJavaMajor = .default
    @State private var jliResult: JliSelfCheckResult? = nil
    @State private var jliRunning: Bool = false
    // JNI 自检运行标记：与 jliRunning / graphicsBridgeJliRunning / graphicsBridgeProbeRunning 一起互斥禁用
    // （单进程仅支持一个 JVM，JNI / JLI / 图形桥 JLI 共享门闩；图形库 probe 运行期间也互斥）。
    @State private var jniRunning: Bool = false

    // v0.3.6 R2.2 图形桥（第一方 JNI 桥 + 7 库 dlopen/符号探测 + MetalANGLE EGL 初始化探测 + JVM 内输入回环自检；Swift 侧推送本轮未启用）
    @State private var graphicsBridgeReport: GraphicsBridgeReport? = nil
    @State private var graphicsBridgeProbeRunning: Bool = false
    @State private var graphicsBridgeJliResult: JliSelfCheckResult? = nil
    @State private var graphicsBridgeJliRunning: Bool = false
    @State private var jniBridgeStatusText: String = "尚未探测 JNI 桥"

    // v0.3.7 R2.3 真实 EGL 上下文自检（与 JNI/JLI/图形桥按钮互斥，不占用 JvmProcessGate）
    @State private var r23EglSelfCheckRunning: Bool = false
    @State private var r23EglSelfCheckResult: String = "尚未执行 R2.3 真实 EGL 上下文自检"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                honestyBanner
                embeddedRuntimeCard
                jliBootstrapSelfCheckCard
                graphicsBridgeCard
                r23EglSelfCheckCard
                m4RenderChainCard
                jitCard
                jreAssetCard
                jniChainCard
                m5MinecraftCard
                capabilityCard
                inputCard
                startCard
                portingSelfCheckCard
                reloadButton
            }
            .padding()
        }
        .navigationTitle("运行时自检")
        .onAppear {
            reloadAll()
            registerInputListener()
            // 轻量探测第一方 JNI 桥（stat + dlsym，不创建 JVM、不建表面）；
            // 重活（JVM 内图形桥自检 / 7 库 dlopen）必须由按钮触发。
            refreshJniBridgeStatus()
        }
        .onDisappear {
            unregisterInputListener()
        }
    }

    // MARK: - v0.3.0 移植自检（纯函数断言）

    /// 把 v0.3.0~v0.3.4 纯函数断言直接展示出来：内置运行时资产清单（R1）与既有断言、UI 缩放六档映射、摇杆疾跑阈值/键值、
    /// 旧布局与分享码兼容、快照回退、诊断报告、模组清单解析、Java 推荐、世界 level.dat 解析、
    /// gzip/NBT 往返、游戏规则逻辑与写回保序、资源包/光影扫描判定、渲染器兼容规则、日志尾部增量、Keychain JSON、
    /// 红石节点规范化/官方 JSON 解析回退/延迟排序/迁移、红石隧道协议与真实状态、公网地址解析与失败诊断、
    /// 端口候选、陶瓦特供邀请码/状态机/元数据、第三方联机开关 JSON 兼容、联机日志合并与尾部截断。
    /// 断言全部为确定性纯函数，无外部依赖，不触发任何网络、Keychain 或运行时调用。
    private var portingSelfCheckCard: some View {
        let assertions = PortingSelfCheck.assertions()
        let passed = assertions.filter { $0.passed }.count
        return VStack(alignment: .leading, spacing: 8) {
            Label("v0.3.6 移植自检（内置运行时资产清点 / 图形桥 JNI/EGL（R2.2） / 红石隧道协议 / 联机房间码 / 地址解析与诊断 / 端口候选 / 陶瓦特供状态机 / 联机日志）", systemImage: "checkmark.seal")
                .font(.headline)
            Text("\(passed)/\(assertions.count) 通过")
                .font(.subheadline.bold())
                .foregroundStyle(passed == assertions.count ? Color.green : Color.orange)
            ForEach(Array(assertions.enumerated()), id: \.offset) { _, assertion in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(assertion.passed ? "✓" : "✗") \(assertion.name)")
                        .font(.caption)
                        .foregroundStyle(assertion.passed ? Color.secondary : Color.orange)
                    if !assertion.detail.isEmpty {
                        Text(assertion.detail)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 卡片

    private var honestyBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("v0.3.6 R2.2：图形桥已接入 JNI 探测/EGL 初始化自检与 JVM 内 native→Java 输入回环（未真机验证），本版仍不能进游戏", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            Text("v0.3.6 R2.2 把图形桥接到「第一方 JNI 桥 + 库加载/符号解析 + MetalANGLE EGL 初始化探测 + JVM 内 native→Java 输入回环自检」这一层：CI 用 xcrun clang -dynamiclib 编译 Runtime/bridge/libfclcebridge.dylib（导出 4 个 C 符号与 5 个 JNI 函数（含 nativeShutdown），API 版本 1），JLI_Launch 以 fclce.bridge.GraphicsBridgeProbe 为最小主类在 JVM 内对 7 个内置渲染库做 dlopen/符号探测、对 MetalANGLE EGL 做初始化探测（eglGetDisplay/eglInitialize/eglQueryString/eglTerminate），并在 JVM 内用 nativeInputSelfTest 做 native→Java 输入回环自检（写入 fclce.bridge.InputSink）。**Swift 侧输入推送接口已导出（fclce_bridge_input_push / input_snapshot）但本轮未启用**：JLI 是同步调用、返回前 JavaVM 已 DestroyJavaVM，探针在 main 返回前先调 NativeBridge.nativeShutdown() 清空 C 侧状态，故按钮一律不提供，常驻 JVM 后（R2.3）再接通。**明确不做**：不创建游戏表面/GL 上下文、不绑定 UIView/CAMetalLayer、不注入游戏。R2.1 的内置 JRE JNI/JLI 自检链路保持不变；真机需侧载并开启 JIT/TX，模拟器/无 JIT 会失败；**全部未真机验证**。LWJGL 自带 libglfw/libopenal/libfreetype 等为 macOS 构建、iOS 不可加载（GLFW 窗口路径待后续）。start() 仍失败、status() 仍为 .notIntegrated、isGameRuntimeReady() 仍为 false，本版仍不能进游戏。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - v0.3.4 R1 内置运行时资产清点

    /// 清点 IPA 内 `Runtime/` 下的 12 项第三方资产（4 JRE + 3 LWJGL + 5 渲染器）。
    /// 只在 reloadAll 刷新一次；只读统计 + 解析 JRE `release`，不 dlopen、不启动任何进程。
    private var embeddedRuntimeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("内置运行时资产（R1：JRE + 渲染库已打进 IPA；R2.1：内置 JRE 进入自检链路；R2.2：图形桥 JNI/EGL 探测接入）", systemImage: "shippingbox")
                .font(.headline)
            if let report = embeddedRuntimeReport {
                Text("\(report.bundledCount)/\(report.assets.count) 项完整 · 共 \(report.totalFiles) 个文件 / \(EmbeddedRuntimeAssetStatus.formattedBytes(report.totalBytes))")
                    .font(.subheadline.bold())
                    .foregroundStyle(report.isComplete ? Color.green : Color.orange)
                Text(report.summary())
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                ForEach(report.assets, id: \.asset.id) { status in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(status.isComplete ? "✓" : "✗") \(status.asset.displayName) · \(status.asset.version)")
                            .font(.caption)
                            .foregroundStyle(status.isComplete ? Color.secondary : Color.orange)
                        Group {
                            Text("许可证：\(status.asset.license) · 类别：\(status.asset.kind.displayName)")
                            Text("落点：Runtime/\(status.asset.relativePath) · 文件数：\(status.fileCount) / \(EmbeddedRuntimeAssetStatus.formattedBytes(status.totalBytes))")
                            if let detected = status.detectedVersion, !detected.isEmpty {
                                Text("release JAVA_VERSION：\(detected)（预期 \(EmbeddedRuntimeCatalog.expectedJavaVersion(for: status.asset) ?? "未知")，一致性：\(status.versionMatchesExpectation ? "一致" : "不一致")）")
                            }
                            if !status.missingPaths.isEmpty {
                                Text("缺失路径：\(status.missingPaths.joined(separator: "、"))")
                            }
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 2)
                }
            } else {
                Text("尚未清点：点击下方「重新探测」读取 IPA 内 Runtime/ 目录。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Text("内置 JRE 已进入 JNI/JLI 自检链路（R2.1，未真机验证）；R2.2 图形桥已接入 JNI 探测/EGL 初始化自检与 JVM 内 native→Java 输入回环自检（未真机验证），但游戏启动、表面/GL 上下文与输入注入未接通，本版仍不能进游戏。")
                .font(.footnote)
                .foregroundStyle(.orange)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - v0.3.5 R2.1 内置 JRE 启动自检（JNI / JLI 最小主类）

    /// 选择内置 JRE 主版本（8/17/21/25），分别触发：
    /// - JNI 自检：JvmLauncher 走内置 `Runtime/java_runtimes/...` 的 `libjvm.dylib`（GetVersion + System 字节码）；
    /// - JLI 最小主类自检：JliLauncher dlopen 内置 `libjli.dylib` → `JLI_Launch` → `fclce.Bootstrap`。
    /// 失败一律如实展示原因，不兜底成成功；结果不改变 isGameRuntimeReady() / start() 语义。
    private var jliBootstrapSelfCheckCard: some View {
        let runtime = BundledJavaRuntimeCatalog.runtime(for: selectedJavaMajor)
        return VStack(alignment: .leading, spacing: 8) {
            Label("内置 JRE 启动自检（R2.1）", systemImage: "play.circle")
                .font(.headline)
            Text("资产：\(runtime.displayName) · 预期 \(runtime.expectedVersion) · 目录 Runtime/\(runtime.relativeDirectory)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Picker("Java 主版本", selection: $selectedJavaMajor) {
                ForEach(BundledJavaMajor.allCases, id: \.self) { major in
                    let available = BundledJavaRuntimeCatalog.locate(major: major) != nil
                    Text("Java \(major.rawValue)（\(available ? "包内可用" : "包内未找到")）").tag(major)
                }
            }
            .pickerStyle(.menu)

            HStack(spacing: 10) {
                Button("JNI 自检（GetVersion + Java 字节码）") {
                    runJniBytecodeSelfCheck(javaMajor: selectedJavaMajor)
                }
                .buttonStyle(.bordered)
                .disabled(r23EglSelfCheckRunning || jliRunning || jniRunning || graphicsBridgeJliRunning || graphicsBridgeProbeRunning)
                Button("JLI 最小主类自检（fclce.Bootstrap）") {
                    runJliBootstrapSelfCheck()
                }
                .buttonStyle(.borderedProminent)
                .disabled(r23EglSelfCheckRunning || jliRunning || jniRunning || graphicsBridgeJliRunning || graphicsBridgeProbeRunning)
            }

            if jliRunning {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("JLI 自检运行中（单进程仅允许一次 JLI_Launch）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if jniRunning {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("JNI 自检运行中（单进程仅支持一个 JVM，运行期间 probe / JNI / JLI / 图形桥四按钮互斥）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if graphicsBridgeJliRunning {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("图形桥 JLI 自检运行中（共享单 JVM 门闩，probe / JNI / JLI / 图形桥四按钮互斥）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let result = jliResult {
                Text("JLI 结论：\(result.outcome.rawValue) · 返回码：\(result.returnCode.map { "\($0)" } ?? "无")")
                    .font(.subheadline.bold())
                    .foregroundStyle(result.outcome == .succeeded ? Color.green : Color.orange)
                Text(result.summary())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !result.rawOutput.isEmpty {
                    Text("原始输出（截断 2000 字）：\(result.rawOutput)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("尚未执行 JLI 最小主类自检")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text("内置 JRE 已接入自检链路（R2.1），R2.2 起同链路新增图形桥自检（fclce.bridge.GraphicsBridgeProbe）；真机需侧载并开启 JIT/TX 才可能运行；模拟器与无 JIT 环境会失败；未真机验证，本版仍不能进游戏")
                .font(.footnote)
                .foregroundStyle(.orange)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - v0.3.6 R2.2 图形桥自检（JNI 桥 / 7 库 dlopen / MetalANGLE EGL 初始化探测 / JVM 内输入回环）

    /// 图形桥自检卡片（两段 + 说明）：
    /// a) 本进程 dlopen 探测 7 个内置渲染库（只 dlsym 统计符号，不调用 EGL/GL、不建表面）；
    /// b) 在 JVM 内运行 `fclce.bridge.GraphicsBridgeProbe`（第一方 JNI 桥：EGL 初始化探测 +
    ///    JVM 内 native→Java 输入回环自检 nativeInputSelfTest）；
    /// c) **不提供 Swift 侧推送按钮**：JLI 同步返回前 JavaVM 已 DestroyJavaVM（探针 main 返回前调
    ///    `NativeBridge.nativeShutdown()` 清空 C 侧状态），`fclce_bridge_input_push`/`input_snapshot`
    ///    保留为 R2.3 常驻 JVM 的契约；此处用固定说明文本如实交代。
    /// 所有失败如实展示，绝不显示为成功；固定脚注声明未真机验证、不能进游戏。
    private var graphicsBridgeCard: some View {
        let runtime = BundledJavaRuntimeCatalog.runtime(for: selectedJavaMajor)
        return VStack(alignment: .leading, spacing: 8) {
            Label("图形桥自检（R2.2：LWJGL / GL4ES / MetalANGLE）", systemImage: "square.stack.3d.up")
                .font(.headline)
            Text("第一方 JNI 桥：Runtime/bridge/libfclcebridge.dylib（API v1）· 内置 JRE：\(runtime.displayName) · 探针主类：fclce.bridge.GraphicsBridgeProbe")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button("探测内置图形库（本进程 dlopen）") {
                runGraphicsBridgeProbe()
            }
            .buttonStyle(.bordered)
            .disabled(r23EglSelfCheckRunning || graphicsBridgeProbeRunning || jliRunning || jniRunning || graphicsBridgeJliRunning)

            if graphicsBridgeProbeRunning {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("图形库探测运行中（dlopen → dlsym 统计符号 → dlclose；不创建表面/GL 上下文）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let report = graphicsBridgeReport {
                Text(report.summary())
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                ForEach(report.detailLines(), id: \.self) { line in
                    Text(line)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("尚未探测：点击上方按钮对 Runtime/renderers 下 7 个库做 dlopen/dlsym，并判定 LWJGL natives 的 Mach-O 平台标记。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            Button("在 JVM 内运行图形桥自检（JNI → GL4ES/MetalANGLE EGL）") {
                runGraphicsBridgeJliSelfCheck()
            }
            .buttonStyle(.borderedProminent)
            .disabled(r23EglSelfCheckRunning || graphicsBridgeJliRunning || jliRunning || jniRunning || graphicsBridgeProbeRunning)

            if graphicsBridgeJliRunning {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("图形桥 JLI 自检运行中（fclce.bridge.GraphicsBridgeProbe；与 JNI/JLI 自检共享单 JVM 门闩）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let result = graphicsBridgeJliResult {
                Text("图形桥自检结论：\(result.outcome.rawValue) · 模式：\(result.mode.rawValue) · 返回码：\(result.returnCode.map { "\($0)" } ?? "无")")
                    .font(.subheadline.bold())
                    .foregroundStyle(result.outcome == .succeeded ? Color.green : Color.orange)
                Text(result.summary())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let error = result.error {
                    Text("失败原因：\(error.reason)")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if !result.rawOutput.isEmpty {
                    Text("原始输出（截断 1200 字）：\(String(result.rawOutput.prefix(1200)))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("尚未在 JVM 内运行图形桥自检")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            Text("Swift 侧输入推送仅在 JVM 存活期间可用；本轮 JLI 自检返回前 JavaVM 已 DestroyJavaVM（OpenJDK launcher），故本版不提供 Swift 推送按钮；JVM 内 native→Java 输入回环自检已由探针的 nativeInputSelfTest 验证；常驻 JVM 后（R2.3）再接通 Swift 侧推送（未真机验证，本版仍不能进游戏）")
                .font(.caption)
                .foregroundStyle(.secondary)

            Text(jniBridgeStatusText)
                .font(.caption)
                .foregroundStyle(.secondary)

            Text("未真机验证；JVM 内仅完成库加载/符号探测、MetalANGLE EGL 初始化探测与 JVM 内 native→Java 输入回环自检；Swift 侧推送接口（C 侧 fclce_bridge_input_push / input_snapshot）保留未启用；未创建游戏表面/GL 上下文、未绑定 UIView/CAMetalLayer、未注入游戏；LWJGL 自带 libglfw 为 macOS 构建，iOS 不可加载；本版仍不能进游戏")
                .font(.footnote)
                .foregroundStyle(.orange)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - v0.3.7 R2.3 真实 EGL 上下文自检（CAMetalLayer / GL4ES / MetalANGLE）

    /// 原生桥真实 EGL 上下文自检卡片：
    /// 先以 GameSurfaceHostingView(.nativeBridgeGame) 注册 CAMetalLayer 并停掉自有 displayLink，
    /// 再在后台队列调用 `fclce_amethyst_egl_selftest()`。不创建 JVM、不占用 JvmProcessGate、
    /// 不启动游戏、不创建游戏窗口；与 JNI/JLI/图形桥各按钮互斥。
    /// 固定脚注写明「未真机验证」「不能进游戏」。
    private var r23EglSelfCheckCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("R2.3 真实 EGL 上下文自检（CAMetalLayer / GL4ES / MetalANGLE）", systemImage: "rectangle.3.group")
                .font(.headline)
            Text("原生桥：Runtime/bridge/libfclceamethyst.dylib · EGL：@rpath/libEGL.framework/libEGL · GL：libgl4es_114.dylib（org.lwjgl.opengl.libname）")
                .font(.caption)
                .foregroundStyle(.secondary)

            GameSurfaceHostingView(
                rendererName: "libgl4es_114.dylib",
                renderMode: .nativeBridgeGame,
                telemetry: nil
            )
            .frame(height: 100)
            .cornerRadius(8)

            Button("R2.3 真实 EGL 上下文自检（eglCreateWindowSurface + eglCreateContext + glGetString）") {
                runR23EglSelfCheck()
            }
            .buttonStyle(.borderedProminent)
            .disabled(r23EglSelfCheckRunning || jliRunning || jniRunning || graphicsBridgeJliRunning || graphicsBridgeProbeRunning)

            if r23EglSelfCheckRunning {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("R2.3 真实 EGL 自检运行中（后台队列；与 JNI / JLI / 图形桥按钮互斥）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Text(r23EglSelfCheckResult)
                .font(.caption)
                .foregroundStyle(r23EglSelfCheckResult.hasPrefix("FCLCE_EGL_SELFTEST_OK") ? Color.green : Color.orange)

            Text("说明：自检返回 FCLCE_EGL_SELFTEST_OK 仅证明 CAMetalLayer 与 EGL/GL 链真实可用；不创建 JVM、不启动游戏、未注入输入。未真机验证，本版仍不能进游戏。")
                .font(.footnote)
                .foregroundStyle(.orange)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var m4RenderChainCard: some View {
        let chain = RendererPolicy.shared.chain(for: .auto)
        return VStack(alignment: .leading, spacing: 8) {
            Label("M4 渲染链路（显示桥 / 转译链 / 几何自检）", systemImage: "cube.transparent")
                .font(.headline)
            Picker("渲染模式", selection: $renderMode) {
                Text("M2 纯色帧").tag(MetalRenderMode.colorFrame)
                Text("M4 几何自检立方体").tag(MetalRenderMode.cubeSelfCheck)
            }
            .pickerStyle(.segmented)
            interactiveCubeSurface
            Text(renderMode == .cubeSelfCheck
                 ? "M4 几何自检（可交互旋转）：事件经 InputBridge 分发，仅作用于本自检立方体，未注入游戏（纯 Metal 深度测试立方体，与真机 GL4ES→MetalANGLE 链路不同）"
                 : "M2 纯色帧：清屏固定色 RGB(0.12, 0.35, 0.68)，仅验证成帧管线，非游戏画面。")
                .font(.caption)
                .foregroundStyle(.orange)
            if renderMode == .cubeSelfCheck {
                Text(cubeRotationSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                cubeControlButtons
            }
            Text(telemetry.snapshot.summary())
                .font(.footnote)
            Text("最近帧时间：\(formattedDate(telemetry.snapshot.lastFrameAt))")
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()
            Text("显示桥契约：\(m4Proposal.state.displayText)")
                .font(.subheadline.bold())
            Text(m4Proposal.contract.summary())
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("所需 native 符号（仅契约名，不解析地址、不 dlopen）：\(m4Proposal.contract.requiredNativeSymbolNames.joined(separator: ", "))")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(m4Proposal.contract.honestNote())
                .font(.caption)
                .foregroundStyle(.orange)

            Divider()
            Text("结构化图形转译链：\(chain.summary())")
                .font(.subheadline.bold())
            ForEach(chain.nodes, id: \.order) { node in
                Text(node.note())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(chain.vendorRequirements, id: \.name) { vendor in
                Text("Vendor：\(vendor.summary())")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(chain.honestNote())
                .font(.caption)
                .foregroundStyle(.orange)

            Divider()
            Button("发送测试输入事件（仅契约映射）") {
                runInputForwardingTest()
            }
            .buttonStyle(.bordered)
            Text(forwardTestResult)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("输入转发：\(inputForwardingContract.injectionStatus) · native 符号：\(inputForwardingContract.requiredNativeInputSymbols.joined(separator: ", "))")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("内置 JRE 已进入 JNI/JLI 自检链路（R2.1）；R2.2 图形桥只做库加载/符号探测与 EGL 初始化探测（未真机验证），未创建表面/GL 上下文、未注入游戏；游戏启动与输入注入仍未接通，本版仍不能进游戏。")
                .font(.footnote)
                .foregroundStyle(.orange)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    /// M4 自检表面 + 拖拽手势（把触点归一化到 0...1 后经 InputBridge 分发，不绕过输入管线）。
    private var interactiveCubeSurface: some View {
        GeometryReader { geometry in
            GameSurfaceHostingView(
                rendererName: renderMode == .cubeSelfCheck ? "M4-CubeSelfCheck" : "M2-ColorFrame",
                renderMode: renderMode,
                inputRotation: cubeRotation,
                telemetry: telemetry
            )
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let normalizedX = self.normalizedCoordinate(value.location.x, extent: geometry.size.width)
                        let normalizedY = self.normalizedCoordinate(value.location.y, extent: geometry.size.height)
                        if self.isDraggingSurface {
                            InputBridge.shared.send(.pointerMove(x: normalizedX, y: normalizedY))
                        } else {
                            self.isDraggingSurface = true
                            InputBridge.shared.send(.pointerDown(x: normalizedX, y: normalizedY))
                        }
                    }
                    .onEnded { value in
                        let normalizedX = self.normalizedCoordinate(value.location.x, extent: geometry.size.width)
                        let normalizedY = self.normalizedCoordinate(value.location.y, extent: geometry.size.height)
                        self.isDraggingSurface = false
                        InputBridge.shared.send(.pointerUp(x: normalizedX, y: normalizedY))
                    }
            )
        }
        .frame(height: 180)
        .cornerRadius(10)
    }

    private var cubeRotationSummary: String {
        if cubeRotation.isAutomatic {
            return "旋转状态：自动双轴自转（未注入游戏）"
        }
        return String(
            format: "旋转状态：手动 yaw=%.2f pitch=%.2f（事件经 InputBridge 分发，未注入游戏）",
            cubeRotation.yaw,
            cubeRotation.pitch
        )
    }

    /// 方向键 + 重置按钮（无障碍可达；仍只驱动自检立方体）。
    private var cubeControlButtons: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button("← yaw-") { sendCubeKey("arrowLeft") }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("左转立方体")
                Button("→ yaw+") { sendCubeKey("arrowRight") }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("右转立方体")
                Button("↑ pitch+") { sendCubeKey("arrowUp") }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("上仰立方体")
                Button("↓ pitch-") { sendCubeKey("arrowDown") }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("下俯立方体")
            }
            Button("重置为自动旋转") {
                resetCubeRotation()
            }
            .buttonStyle(.bordered)
            Text("方向键 / 拖拽事件经 InputBridge 分发（日志保持「未注入游戏」）；离开本页自动注销监听。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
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
            Label("JRE 运行时资产（历史 M3 前置清单，仅供参考）", systemImage: "archivebox")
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
            Text("历史 M3 前置清单保留为参考：R1 起 4 套 JRE（8/17/21/25）已随 IPA 内置、实际清点见上方「内置运行时资产」卡片；R2.1 起内置 JRE 进入 JNI/JLI 自检链路，R2.2 起图形桥进入 JNI 探测/EGL 初始化自检与输入回环（见上方「内置 JRE 启动自检」「图形桥自检」卡片）；游戏启动、表面/GL 上下文与输入注入未接通，本版仍不能进游戏、未真机验证。")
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
                Button("执行 JNI 字节码自检（JRE 已内置，须真机验证）") {
                    runJniBytecodeSelfCheck()
                }
                .buttonStyle(.borderedProminent)
                .disabled(r23EglSelfCheckRunning || jliRunning || jniRunning || graphicsBridgeJliRunning || graphicsBridgeProbeRunning)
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
                ForEach(Array(jniResult.trace.enumerated()), id: \.offset) { _, step in
                    Text("\(step.succeeded ? "✓" : "✗") \(step.stage)\(step.detail.map { "：\($0)" } ?? "")")
                        .font(.caption)
                        .foregroundStyle(step.succeeded ? Color.secondary : Color.orange)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("真机 LLDB 调试前置条件（非 JVM 参数，不会写入 JavaVMInitArgs）：")
                    .font(.caption.bold())
                ForEach(jniResult.iosDebuggerPreconditions, id: \.self) { command in
                    Text(command).font(.caption).foregroundStyle(.secondary)
                }
            }

            Text("诚实边界：内置 JRE 已进入 JNI/JLI 自检链路（R2.1，未真机验证），R2.2 图形桥已接入 JNI 探测/EGL 初始化自检与 JVM 内 native→Java 输入回环自检（同样未真机验证），但游戏启动、表面/GL 上下文与输入注入未接通，本版仍不能进游戏，不提供「一键运行游戏」按钮。")
                .font(.footnote)
                .foregroundStyle(.orange)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var m5MinecraftCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("M5 .minecraft 加载（样例预览 + 沙盒只读扫描）", systemImage: "folder.badge.gearshape")
                .font(.headline)
            m5SampleSection
            Divider()
            m5SandboxScanSection
            Text("内置 JRE 已进入 JNI/JLI 自检链路（R2.1），R2.2 图形桥接入 JNI 探测/EGL 自检/JVM 内输入回环自检（未真机验证），但表面/GL 上下文与游戏输入注入未接通，本版仍不能进游戏。")
                .font(.footnote)
                .foregroundStyle(.orange)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    /// 样例预览（保留既有的内置最小样例链路与原有文案）。
    private var m5SampleSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("样例预览").font(.subheadline.bold())
            ForEach(m5LayoutLines, id: \.self) { line in
                Text(line).font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            Button("运行 M5 样例链路自检（内置最小样例 JSON）") {
                runM5SampleChain()
            }
            .buttonStyle(.bordered)
            Text(m5ChainSummary)
                .font(.footnote)
            Text(m5PreviewSummary)
                .font(.caption)
                .foregroundStyle(.secondary)
            if !m5SampleGameArgs.isEmpty {
                Text("预览 gameArguments（节选）：\(Array(m5SampleGameArgs.prefix(6)).joined(separator: " "))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !m5Warnings.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("告警：").font(.caption.bold())
                    ForEach(m5Warnings, id: \.self) { warning in
                        Text("· \(warning)").font(.caption).foregroundStyle(.orange)
                    }
                }
            }
            Text("样例数据，非真实 .minecraft，未启动游戏；iOS natives 按 osx Beta 近似匹配，须 V9 真机校验。")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }

    /// 沙盒扫描结果（新增：只读扫描真实 `.minecraft/versions`，不下载、不写文件）。
    private var m5SandboxScanSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("沙盒扫描结果").font(.subheadline.bold())
            Button("扫描本地 .minecraft（只读）") {
                runLocalScan()
            }
            .buttonStyle(.bordered)
            if let result = localScanResult {
                Text(result.honestNotice())
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(result.summary())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !result.versions.isEmpty {
                    ForEach(result.versions, id: \.id) { version in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(version.summaryLine())
                                .font(.caption)
                                .foregroundStyle(version.isFullyReady ? Color.secondary : Color.orange)
                            if !version.warnings.isEmpty {
                                ForEach(Array(version.warnings.prefix(4).enumerated()), id: \.offset) { _, warning in
                                    Text("  · \(warning)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                if !result.scanWarnings.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("扫描告警：").font(.caption.bold())
                        ForEach(result.scanWarnings, id: \.self) { warning in
                            Text("· \(warning)").font(.caption).foregroundStyle(.orange)
                        }
                    }
                }
                Text("只读扫描：不下载、不校验 SHA-1、不启动游戏；真实启动仍需接通游戏启动与表面/GL 上下文、输入注入（V9/V11；内置 JRE 已进入 JNI/JLI 自检链路（R2.1，未真机验证），R2.2 图形桥仅接入库加载/符号探测与 EGL 初始化探测，JRE/渲染库已随包内置）。扫描成功也不代表真机已验证（M5 链路仍标记为代码链路已实现、待真机验证）。")
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else {
                Text("尚未扫描：点击上方按钮只读扫描 \(MinecraftDirectoryLayout.defaultLayout.versionsDirectory.path)；不会创建目录、不会下载任何文件。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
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
            Text("M4 显示链路：\(capability.displayChainStatus.displayText) · M5 加载链路：\(capability.minecraftChainStatus.displayText)")
                .font(.caption)
                .foregroundStyle(.orange)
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
            if let displayDetail = capability.displayDetail {
                Text("M4 证据：\(displayDetail)").font(.caption).foregroundStyle(.secondary)
            }
            if let minecraftDetail = capability.minecraftDetail {
                Text("M5 证据：\(minecraftDetail)").font(.caption).foregroundStyle(.secondary)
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

    // MARK: - 内置最小样例数据（非真实 .minecraft）

    private static let sampleVersionJSON = """
    {
      "id": "fcl-sample-1.0",
      "type": "release",
      "mainClass": "net.minecraft.client.main.Main",
      "assetIndex": { "id": "fcl-sample-assets", "sha1": "0000000000000000000000000000000000000000" },
      "libraries": [
        {
          "name": "com.example:sample-lib:1.0",
          "downloads": { "artifact": { "path": "com/example/sample-lib/1.0/sample-lib-1.0.jar" } }
        },
        {
          "name": "org.sample:native-lib:1.0",
          "rules": [{"action": "allow", "os": {"name": "osx", "arch": "aarch64"}}],
          "natives": {"osx": "natives-osx"},
          "downloads": { "classifiers": { "natives-osx": { "path": "org/sample/native-lib/1.0/native-lib-1.0-natives-osx.jar" } } }
        },
        {
          "name": "net.example:windows-only:1.0",
          "rules": [{"action": "allow", "os": {"name": "windows"}}]
        }
      ],
      "arguments": {
        "game": [
          "--username", "${auth_player_name}",
          "--version", "${version_name}",
          "--accessToken", "${auth_access_token}",
          "--gameDir", "${game_directory}",
          "--assetsDir", "${assets_root}",
          "--assetIndex", "${assets_index_name}"
        ]
      }
    }
    """.data(using: .utf8) ?? Data()

    private static let sampleAssetIndexJSON = """
    {
      "objects": {
        "minecraft/sounds/step.stone.ogg": { "hash": "ab1234567890abcdef1234567890abcdef1234567", "size": 128 }
      },
      "virtual": false
    }
    """.data(using: .utf8) ?? Data()

    // MARK: - 动作

    private var defaultLibjvmPath: String {
        return BundledJavaRuntimeCatalog.deploymentPlan(for: selectedJavaMajor)
            .keyDylibURLs.first?.path ?? "未知"
    }

    /// 统一重新探测：能力快照、JIT 明细、输入管线统计、JNI 静态链路、M4/M5 代码链路。
    /// 内置运行时资产清点需递归扫描约 500MB 的 `Runtime/`，改由后台队列执行（见 `scheduleEmbeddedRuntimeInspection()`），避免阻塞主线程。
    func reloadAll() {
        runJniChainProbe()
        m4Proposal = RuntimeBridge.shared.probeM4Chain()
        inputForwardingContract = InputBridge.shared.forwardingContract()
        capability = RuntimeBridge.shared.capability()
        jitReport = JitManager.shared.probeDetailed()
        inputSnapshot = InputBridge.shared.snapshot()
        runM5SampleChain()
        scheduleEmbeddedRuntimeInspection()
    }

    /// 后台只读清点内置运行时资产（不 dlopen、不启动任何进程），完成回主线程写 `@State`。
    /// 请求序号用于丢弃过期回写：只有最后一次触发的清点结果会更新 `embeddedRuntimeReport`。
    private func scheduleEmbeddedRuntimeInspection() {
        embeddedRuntimeScanSequence += 1
        let sequence = embeddedRuntimeScanSequence
        DispatchQueue.global(qos: .userInitiated).async {
            let report = EmbeddedRuntimeInventoryInspector.inspect()
            DispatchQueue.main.async {
                guard self.embeddedRuntimeScanSequence == sequence else { return }
                self.embeddedRuntimeReport = report
            }
        }
    }

    /// JNI 静态链路探测：不 dlopen、不创建 JVM，绝不宣称真机已验证。
    private func runJniChainProbe() {
        let result = RuntimeBridge.shared.probeJniChain()
        jniResult = result
        capability = RuntimeBridge.shared.capability()
        Logging.structured("JNI 静态链路探测", fields: result.logFields())
    }

    /// 真实 JNI 字节码自检（R2.1 起走内置 JRE 的部署计划；须真机验证，异步执行不阻塞主线程）。
    /// 运行期间置 `jniRunning`，与 JLI / 图形桥 JLI 自检及图形库 probe 互斥；回调在主队列复位并写回结果。
    private func runJniBytecodeSelfCheck(javaMajor: BundledJavaMajor = .default) {
        guard !r23EglSelfCheckRunning, !jniRunning, !jliRunning,
              !graphicsBridgeJliRunning, !graphicsBridgeProbeRunning else { return }
        jniRunning = true
        let request = RuntimeBridge.shared.defaultJniSelfCheckRequest(javaMajor: javaMajor)
        RuntimeBridge.shared.runJniSelfCheck(request: request) { result in
            DispatchQueue.main.async {
                self.jniRunning = false
                self.jniResult = result
                self.capability = RuntimeBridge.shared.capability()
            }
        }
    }

    /// JLI 最小主类自检（JLI_Launch → fclce.Bootstrap）；运行中禁用按钮，结果如实展示失败原因。
    private func runJliBootstrapSelfCheck() {
        guard !r23EglSelfCheckRunning, !jliRunning, !jniRunning, !graphicsBridgeJliRunning, !graphicsBridgeProbeRunning else { return }
        jliRunning = true
        jliResult = nil
        RuntimeBridge.shared.runJliBootstrapSelfCheck(javaMajor: selectedJavaMajor) { result in
            self.jliRunning = false
            self.jliResult = result
        }
    }

    /// 图形库静态探测（dlopen/dlsym/dlclose）：在后台队列执行，回主队列写 @State。
    private func runGraphicsBridgeProbe() {
        guard !r23EglSelfCheckRunning, !graphicsBridgeProbeRunning, !graphicsBridgeJliRunning, !jliRunning, !jniRunning else { return }
        graphicsBridgeProbeRunning = true
        DispatchQueue.global(qos: .userInitiated).async {
            // 注意：probeGraphicsBridge() 会 dlopen 第三方库，必须在后台队列调用。
            let report = RuntimeBridge.shared.probeGraphicsBridge()
            DispatchQueue.main.async {
                self.graphicsBridgeReport = report
                self.graphicsBridgeProbeRunning = false
                Logging.structured("图形桥静态探测完成（dlopen/dlsym，未创建表面/上下文）", fields: [
                    "primaryChainLoadable": "\(report.primaryChainLoadable)",
                    "libraries": "\(report.libraries.count)",
                    "lwjglNatives": "\(report.lwjglNatives.count)"
                ])
            }
        }
    }

    /// JVM 内图形桥自检（JLI_Launch → fclce.bridge.GraphicsBridgeProbe）：
    /// 与 JNI / JLI 自检共享单 JVM 门闩，结果在主队列回写，失败如实展示。
    private func runGraphicsBridgeJliSelfCheck() {
        guard !r23EglSelfCheckRunning, !graphicsBridgeJliRunning, !jliRunning, !jniRunning, !graphicsBridgeProbeRunning else { return }
        graphicsBridgeJliRunning = true
        graphicsBridgeJliResult = nil
        RuntimeBridge.shared.runGraphicsBridgeSelfCheck(javaMajor: selectedJavaMajor) { result in
            // JliLauncher 的 completion 恒在主队列触发，此处可直接写 @State。
            self.graphicsBridgeJliRunning = false
            self.graphicsBridgeJliResult = result
            // JLI 返回前 JVM 已销毁（探针 main 返回前调 nativeShutdown），故此处刷新应显示「就绪=否」。
            self.refreshJniBridgeStatus()
        }
    }

    /// R2.3 真实 EGL 上下文自检（后台队列，不占用 JvmProcessGate，不创建 JVM / 游戏窗口）。
    /// 结果如实展示 OK 或 stage/error；与 JNI / JLI / 图形桥按钮互斥。
    private func runR23EglSelfCheck() {
        guard !r23EglSelfCheckRunning, !jliRunning, !jniRunning,
              !graphicsBridgeJliRunning, !graphicsBridgeProbeRunning else { return }
        r23EglSelfCheckRunning = true
        r23EglSelfCheckResult = "正在执行 R2.3 真实 EGL 上下文自检…"
        RuntimeBridge.shared.runR23EglSelfCheck { result in
            self.r23EglSelfCheckRunning = false
            self.r23EglSelfCheckResult = result
        }
    }

    /// 轻量探测第一方 JNI 桥（stat + dlopen/dlsym，不创建 JVM、不建表面），只刷新状态文本。
    /// 不提供 Swift 侧推送入口：JLI 自检返回前 JVM 已 DestroyJavaVM，本版 Swift 推送不可达。
    private func refreshJniBridgeStatus() {
        let status = JniBridge.shared.probe(runtimeRoot: BundledJavaRuntimeCatalog.runtimeBaseURL())
        jniBridgeStatusText = status.displayText
    }

    /// M4 输入转发契约映射测试（仅契约映射，不调用任何 native 注入接口）。
    private func runInputForwardingTest() {
        let contract = InputBridge.shared.forwardingContract()
        inputForwardingContract = contract
        let mapped = contract.map(.keyDown(symbol: "space"))
        forwardTestResult = "契约映射：\(mapped?.summary() ?? "nil")；\(contract.honestNote())"
        Logging.note("输入转发契约映射测试（未注入游戏）：\(forwardTestResult)")
    }

    /// M5 纯函数链路自检：内置最小样例 JSON → VersionJsonLoader → ClasspathBuilder → AssetIndexLoader → previewGameCommand。
    /// 失败显式记录 error 日志，绝不静默成功；不读真实 `.minecraft`。
    private func runM5SampleChain() {
        let layout = RuntimeBridge.shared.probeM5Chain()
        m5LayoutLines = layout.layoutLines()
        let loadResult = VersionJsonLoader.load(from: Self.sampleVersionJSON)
        switch loadResult {
        case .success(let manifest):
            let resolution = ClasspathBuilder.resolve(manifest: manifest, layout: layout, platform: .iosBeta)
            let assetResult = AssetIndexLoader.load(from: Self.sampleAssetIndexJSON)
            let assetSummary: String
            var assetCount = 0
            switch assetResult {
            case .success(let index):
                let closure = AssetIndexLoader.closure(from: index, layout: layout)
                assetCount = closure.entries.count
                assetSummary = closure.summary()
            case .failure(let error):
                assetSummary = "样例 assetIndex 解析失败：\(error.localizedDescription)"
            }
            let preview = LaunchService.shared.previewGameCommand(
                manifest: manifest,
                layout: layout,
                platform: .iosBeta,
                profile: LauncherProfile.sample(title: "M5样例"),
                options: .standard,
                accessToken: ""
            )
            m5ChainSummary = "样例版本 id=\(manifest.id) · \(resolution.summary()) · \(assetSummary)"
            m5PreviewSummary = preview.summary()
            m5SampleGameArgs = preview.gameArguments
            m5Warnings = preview.warnings
            Logging.structured("M5 纯函数链路自检（样例数据，非真实 .minecraft）", fields: [
                "versionId": manifest.id,
                "jarCount": "\(resolution.jars.count)",
                "nativesCount": "\(resolution.natives.count)",
                "assetCount": "\(assetCount)",
                "mainClass": preview.mainClass ?? "缺失"
            ])
        case .failure(let error):
            m5ChainSummary = "M5 样例解析失败（不静默成功）：\(error.localizedDescription)"
            m5PreviewSummary = "未生成命令行预览"
            m5SampleGameArgs = []
            m5Warnings = []
            Logging.error("M5 样例解析失败（不静默成功）：\(error.localizedDescription)")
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

    // MARK: - M4 输入驱动旋转（经 InputBridge，未注入游戏）

    /// 注册 InputBridge 监听（onAppear 调用；已注册时跳过，防止重复注册）。
    private func registerInputListener() {
        guard inputListenerID == nil else { return }
        inputListenerID = InputBridge.shared.addListener { event in
            var state = self.cubeInputState
            if state.handle(event) {
                self.cubeInputState = state
                if self.cubeRotation != state.rotation {
                    self.cubeRotation = state.rotation
                }
                self.inputSnapshot = InputBridge.shared.snapshot()
            }
        }
        Logging.note("M4 自检输入监听已注册（仅作用于自检立方体，未注入游戏）")
    }

    /// 注销 InputBridge 监听（onDisappear 调用）。
    private func unregisterInputListener() {
        if let listenerID = inputListenerID {
            InputBridge.shared.removeListener(listenerID)
            inputListenerID = nil
            Logging.note("M4 自检输入监听已注销")
        }
    }

    /// 发送方向键事件（经 InputBridge；仅作用于 M4 自检立方体）。
    private func sendCubeKey(_ symbol: String) {
        InputBridge.shared.send(.keyDown(symbol: symbol))
    }

    /// 重置为自动双轴自转（本地纯函数 + 同步 @State）。
    private func resetCubeRotation() {
        cubeInputState.resetToAutomatic()
        cubeRotation = cubeInputState.rotation
        Logging.note("M4 自检立方体已重置为自动旋转（仅作用于自检，未注入游戏）")
    }

    /// 把触点像素坐标归一化到 0...1。
    private func normalizedCoordinate(_ value: CGFloat, extent: CGFloat) -> Float {
        guard extent > 0 else { return 0 }
        let ratio = Double(value / extent)
        return Float(min(1.0, max(0.0, ratio)))
    }

    // MARK: - M5 沙盒只读扫描

    /// 只读扫描本地 `.minecraft/versions`（不创建目录、不写文件、不下载；失败进 warnings/parseError）。
    private func runLocalScan() {
        let layout = MinecraftDirectoryLayout.defaultLayout
        let result = MinecraftLocalScanner.scan(layout: layout, platform: .iosBeta, fileManager: .default)
        localScanResult = result
        Logging.structured("M5 沙盒扫描完成", fields: [
            "versionsDirectoryExists": "\(result.versionsDirectoryExists)",
            "versionCount": "\(result.versions.count)",
            "readyCount": "\(result.readyVersionCount)",
            "warningCount": "\(result.scanWarnings.count)"
        ])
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

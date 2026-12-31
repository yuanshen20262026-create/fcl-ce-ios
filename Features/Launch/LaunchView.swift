import SwiftUI
import UniformTypeIdentifiers

/// 启动页（L-01~L-12）：实例/账户校验、启动预览、首启引导与诊断入口。
/// v0.3.7 真机验证前 P0 修复：
/// - P0-1：点「启动」不再直接调 `LaunchService.launch`（那时 CAMetalLayer 尚未注册，`startGame` 必报
///   `R3_SURFACE_UNREGISTERED`），改为 `fullScreenCover` 展示 `GameSurfaceView`，由它等
///   `NativeSurfaceRegistry.shared.hasCurrentSurface == true` 之后再调 `LaunchService.launch`。
/// - P0-2：新增「导入 .minecraft（zip）」，把 zip 解压进沙盒固定目录
///   `Application Support/FCL-CE/.minecraft`（系统「文件」App 只能访问 Documents，无法直接写入）。
/// 诚实口径：未真机验证，本版仍不能进游戏。
struct LaunchView: View {
    @EnvironmentObject private var bootstrap: AppBootstrap
    @EnvironmentObject private var container: AppContainer

    @State private var selectedProfileId: String = ""
    @State private var showFirstRun = false
    @State private var showCrash = false
    /// 非 nil 时以全屏方式展示游戏页（`fullScreenCover(item:)`），点「退出」置回 nil 关闭。
    @State private var gameLaunchContext: GameLaunchContext? = nil

    // v0.3.7 P0-2：.minecraft zip 导入状态
    @State private var showImporter = false
    @State private var isImporting = false
    @State private var importFailed = false
    @State private var importMessage = ""

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    statusCard
                    profileCard
                    accountCard
                    launchButton
                    minecraftImportCard
                    RuntimePlaceholderView()
                    navigationLinks
                }
                .padding()
            }
            .navigationTitle("启动")
            .sheet(isPresented: $showFirstRun) {
                FirstRunGuideView().environmentObject(container)
            }
            .sheet(isPresented: $showCrash) {
                CrashDiagnosisView().environmentObject(container)
            }
            .fullScreenCover(item: $gameLaunchContext) { context in
                // 注意：fullScreenCover 内容不继承 environmentObject；GameSurfaceView 只用显式传参。
                GameSurfaceView(launchContext: context, onExit: {
                    gameLaunchContext = nil
                })
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.zip]) { result in
                handleImportSelection(result)
            }
        }
        .onAppear {
            if selectedProfileId.isEmpty {
                selectedProfileId = container.configStore.configuration.activeProfileIdentifier
                    ?? container.profileStore.list().first?.identifier ?? ""
            }
        }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("启动器数据", systemImage: "internaldrive")
            Text(bootstrap.isReady ? "数据目录已就绪" : bootstrap.preparationMessage)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var profileCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("实例", systemImage: "square.stack.3d.up")
            if container.profileStore.all.isEmpty {
                Text("还没有实例，请到「版本」页添加。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Picker("选择实例", selection: $selectedProfileId) {
                    ForEach(container.profileStore.all) { profile in
                        Text(profile.title).tag(profile.identifier)
                    }
                }
                .pickerStyle(.menu)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var accountCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("账户", systemImage: "person.crop.circle")
            let accounts = container.accountStore.list()
            if accounts.isEmpty {
                Text("尚无账户，可无账户启动或使用离线账户（L-03）。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("已选账户：\(accounts.first?.playerName ?? "无")")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var launchButton: some View {
        VStack(spacing: 8) {
            Button(action: startLaunch) {
                Label("启动游戏（R3 · 未真机验证）", systemImage: "play.circle")
                    .frame(maxWidth: .infinity)
            }
            .disabled(selectedProfileId.isEmpty)
            Text("点击后进入全屏游戏表面页：注册 CAMetalLayer → 校验 .minecraft/versions/<实例版本>/ → 调用 LaunchService.launch（JLI_Launch → PojavLauncher.main）。未真机验证，本版仍不能进游戏。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                Button("首次启动引导") { showFirstRun = true }
                Spacer()
                Button("崩溃诊断") { showCrash = true }
            }
            .font(.caption)
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    /// P0-2：.minecraft zip 导入卡片（解压到沙盒固定目录，不自动改实例、不自动启动游戏）。
    private var minecraftImportCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("导入 .minecraft（zip）", systemImage: "square.and.arrow.down")
            Button {
                showImporter = true
            } label: {
                HStack(spacing: 6) {
                    if isImporting {
                        ProgressView()
                    }
                    Text(isImporting ? "正在后台解压导入（请保持页面停留）…" : "选择 .minecraft zip 导入")
                }
                .frame(maxWidth: .infinity)
            }
            .disabled(isImporting)
            Text("本 App 的 .minecraft 固定在 Application Support/FCL-CE/.minecraft，系统「文件」App 只能访问 Documents，因此提供 zip 导入入口：把 .minecraft 打包成 zip 后在此选择。若 zip 顶层是 .minecraft/ 则解到 Application Support/FCL-CE；若顶层直接是 versions/、libraries/ 则解到 .minecraft/。")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(MinecraftArchiveImporter.packagingHint)
                .font(.caption2)
                .foregroundStyle(.secondary)
            if !importMessage.isEmpty {
                Text(importMessage)
                    .font(.footnote)
                    .foregroundStyle(importFailed ? Color.orange : Color.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text("导入只把文件放进沙盒，不会自动修改实例或开始游戏；导入后请在「版本」/「启动」页选择与 versions 目录同名的实例。未真机验证，本版仍不能进游戏。")
                .font(.caption2)
                .foregroundStyle(.orange)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var navigationLinks: some View {
        NavigationLink("运行时自检") { RuntimeSelfCheckView() }
    }

    /// 点「启动」：先打稳定配置快照，再打开全屏游戏页；真正的 `LaunchService.launch` 由
    /// `GameSurfaceView` 等到 `hasCurrentSurface == true` 之后调用（避免 `R3_SURFACE_UNREGISTERED`）。
    private func startLaunch() {
        guard !selectedProfileId.isEmpty else { return }
        // L-08：启动前记录一份稳定配置快照（含渲染器/内存/运行时等字段，供崩溃页真正回退）。
        captureStableSnapshot()
        gameLaunchContext = GameLaunchContext(
            profileId: selectedProfileId,
            profiles: container.profileStore,
            accountStore: container.accountStore,
            options: container.configStore.configuration.launchOptions
        )
    }

    /// 处理 `.fileImporter` 选择结果：安全作用域 URL 只在导入期间保持访问，结束后立刻释放。
    private func handleImportSelection(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let accessed = url.startAccessingSecurityScopedResource()
            isImporting = true
            importFailed = false
            importMessage = "正在后台解压导入 .minecraft（大 zip 可能耗时较长，请保持页面停留）…"
            MinecraftArchiveImporter.importArchiveInBackground(zip: url) { result in
                if accessed { url.stopAccessingSecurityScopedResource() }
                isImporting = false
                switch result {
                case .success(let report):
                    importFailed = false
                    importMessage = report.message
                case .failure(let error):
                    importFailed = true
                    importMessage = "导入失败：\(error.reason)"
                }
            }
        case .failure(let error):
            // 用户在系统选择器里点「取消」不是失败，不显示错误文案。
            if (error as NSError).code == NSUserCancelledError { return }
            importFailed = true
            importMessage = "选择失败：\(error.localizedDescription)"
        }
    }

    /// 启动前打稳定配置快照（L-08）；落盘失败只记日志，不阻塞启动，但绝不静默（日志可查）。
    private func captureStableSnapshot() {
        guard !selectedProfileId.isEmpty else { return }
        let options = container.configStore.configuration.launchOptions
        let data = container.configStore.encodedConfiguration()
        do {
            _ = try container.snapshotStore.capture(
                profileId: selectedProfileId,
                configuration: data,
                rendererTag: options.renderer.rawValue,
                note: "启动前快照",
                options: options
            )
        } catch {
            Logging.error("稳定配置快照保存失败：\(error.localizedDescription)")
        }
    }
}

import SwiftUI
import UniformTypeIdentifiers

/// 启动页（L-01~L-12；v0.4.0 按安卓 `ui_main` 重做）：
/// - 公告卡片（标题 + 日期 + 内容 + 「隐藏」，隐藏后持久化到 `ConfigStore.hideAnnouncement`）；
/// - 皮肤 3D 预览区（`SkinPreviewView` 复用；无皮肤时显示占位并标注「占位」，不伪造纹理）；
/// - 紧凑模式（iPhone 竖屏）在顶部嵌入右列折叠卡片条（账户卡 / 版本卡 / 启动按钮）。
/// 实例切换与启动按钮已移到右列（或折叠卡片条），页面内不再有 Picker 与启动按钮。
/// 诚实口径：未真机验证，本版仍不能进游戏。
struct LaunchView: View {
    @EnvironmentObject private var bootstrap: AppBootstrap
    @EnvironmentObject private var container: AppContainer
    @EnvironmentObject private var navigation: ShellNavigationState

    /// 布局模式（由 `ShellContainerView` 注入）。
    var layoutMode: ShellLayoutMode = .threeColumn

    @State private var showFirstRun = false
    @State private var showCrash = false

    // v0.3.7 P0-2：.minecraft zip 导入状态
    @State private var showImporter = false
    @State private var isImporting = false
    @State private var importFailed = false
    @State private var importMessage = ""

    /// 当前账户（用于皮肤预览）。
    private var currentAccount: Account? {
        ShellSelection.currentAccount(
            accountStore: container.accountStore,
            configStore: container.configStore
        )
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    if layoutMode == .compact {
                        ShellFoldedCardStrip()
                    }
                    announcementCard
                    skinCard
                    statusCard
                    launchNoticeCard
                    skinSettingsRow
                    minecraftImportCard
                    RuntimePlaceholderView()
                    navigationLinks
                }
                .padding()
            }
            .navigationTitle("启动")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showFirstRun) {
                FirstRunGuideView().environmentObject(container)
            }
            .sheet(isPresented: $showCrash) {
                CrashDiagnosisView().environmentObject(container)
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.zip]) { result in
                handleImportSelection(result)
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - 公告卡片

    private var announcementCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if container.configStore.isAnnouncementHidden {
                HStack(spacing: 6) {
                    Image(systemName: "bell.slash").foregroundStyle(.secondary)
                    Text("公告已隐藏，可在「设置 → 启动器」重新显示")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Label(LaunchView.announcementTitle, systemImage: "megaphone")
                        .font(.subheadline.bold())
                    Spacer()
                    Text(LaunchView.announcementDateText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(LaunchView.announcementBody)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let url = URL(string: LaunchView.officialURL) {
                    Link("官方发布地址", destination: url)
                        .font(.caption)
                }
                HStack {
                    Spacer()
                    Button("隐藏") {
                        try? container.configStore.updateHideAnnouncement(true)
                    }
                    .font(.caption)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 皮肤预览

    private var skinCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("皮肤预览", systemImage: "person.crop.square")
                Spacer()
                if let account = currentAccount {
                    Text(account.playerName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if let account = currentAccount {
                SkinPreviewCard(
                    account: account,
                    skinImage: container.skinPreviewService.loadLocalSkin(for: account.identifier),
                    model: account.skinModel
                )
                .frame(height: 220)
            } else {
                SkinPlaceholderNotice(
                    message: "尚无账户：请在「账户」页创建账户后再预览皮肤（占位角色，不伪造纹理）"
                )
                .frame(height: 120)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    /// 皮肤入口（跳账户页，账户卡片里可编辑皮肤）。
    private var skinSettingsRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("皮肤与外观", systemImage: "paintpalette")
            Text("皮肤文件在本机选择（PNG），只落本地目录，不上传；模型可在 Steve / Alex 之间切换。")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Button("去账户页编辑皮肤") {
                navigation.open(.account)
            }
            .font(.caption)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 状态与启动说明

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

    private var launchNoticeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("启动方式", systemImage: "play.circle")
            Text("启动按钮在右侧面板（iPhone 竖屏为顶部卡片条）：点卡片可切到「账户」/「版本」页，点齿轮进入该实例设置，长按启动按钮切换渲染器。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text("点击启动后进入全屏游戏表面页：注册 CAMetalLayer → 校验 .minecraft/versions/<实例版本>/ → 调用 LaunchService.launch（JLI_Launch → PojavLauncher.main）。未真机验证，本版仍不能进游戏。")
                .font(.caption2)
                .foregroundStyle(.secondary)
            HStack {
                Button("首次启动引导") { showFirstRun = true }
                Spacer()
                Button("崩溃诊断") { showCrash = true }
            }
            .font(.caption)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

    // MARK: - 导入处理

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

    // MARK: - 公告常量

    /// 公告标题（本地内置，不含远端接口）。
    static let announcementTitle = "社区非官方版 · 使用须知"
    /// 公告日期（本版公告文本日期）。
    static let announcementDateText = "2027-01-02"
    /// 公告正文。
    static let announcementBody = "本应用是社区开发的非官方版本，与 FCL-Team 官方无关；原项目署名为 FCL-Team，本项目遵循 GPL-3.0 开源。"
        + "本版已支持完整版本清单与三类账户登录（微软正版 / 外置认证 / 离线），但游戏运行时（JVM / Metal / JIT / 输入注入）仍未接通："
        + "未真机验证，本版仍不能进游戏。"
    /// 官方发布地址（保留署名与出处）。
    static let officialURL = "https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5"
}

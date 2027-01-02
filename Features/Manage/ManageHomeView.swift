import SwiftUI

/// 管理页（v0.4.0 按安卓 `ui_manage` 重做）：8 个分区
/// 游戏设置 / 管理 / 安装器 / 模组 / 世界 / 资源包 / 光影 / 蓝图。
/// 整合包入口已按安卓行为移到「下载 → 整合包」标签。
struct ManageHomeView: View {
    @EnvironmentObject private var container: AppContainer
    @EnvironmentObject private var navigation: ShellNavigationState

    @State private var section: ManageSection = .gameSettings

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                sectionTabs
                Divider()
                sectionContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .navigationTitle("管理")
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - 分区 Tab

    private var sectionTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(ManageSection.allCases) { item in
                    Button {
                        section = item
                    } label: {
                        Text(item.rawValue)
                            .font(.caption)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(section == item ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05))
                            )
                            .foregroundStyle(section == item ? Color.accentColor : Color.secondary)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
    }

    // MARK: - 分区内容

    @ViewBuilder
    private var sectionContent: some View {
        switch section {
        case .gameSettings:
            gameSettingsSection
        case .management:
            managementSection
        case .installer:
            installerSection
        case .mods:
            ModListView().environmentObject(container)
        case .worlds:
            WorldListView().environmentObject(container)
        case .resourcePacks:
            ResourcePackListView().environmentObject(container)
        case .shaderPacks:
            ShaderPackListView().environmentObject(container)
        case .blueprints:
            BlueprintListView().environmentObject(container)
        }
    }

    /// 游戏设置：当前选中实例的独立设置入口（无选中实例时给统一文案的空态）。
    @ViewBuilder
    private var gameSettingsSection: some View {
        if let profile = ShellSelection.currentProfile(
            profileStore: container.profileStore,
            configStore: container.configStore
        ) {
            VersionSettingsView(profile: profile)
                .environmentObject(container)
        } else {
            emptyState(
                icon: "slider.horizontal.3",
                title: ShellRoute.noSelectedProfileNotice,
                detail: "请先在「版本」页选择或创建一个实例，再回到这里调整该实例的设置。"
            )
        }
    }

    /// 管理分区：实例 / 账户 / 下载队列的汇总与快捷入口。
    private var managementSection: some View {
        List {
            Section("概览") {
                countRow(icon: "square.stack.3d.up", title: "本地实例", count: container.profileStore.list().count)
                countRow(icon: "person.crop.circle", title: "账户", count: container.accountStore.list().count)
                countRow(icon: "arrow.down.circle", title: "下载队列（待处理）", count: container.downloadService.pendingCount())
                countRow(icon: "server.rack", title: "认证服务器", count: container.authServerStore.list().count)
            }
            Section("快捷入口") {
                Button {
                    navigation.open(.version)
                } label: {
                    Label("前往版本页", systemImage: "square.stack.3d.up")
                }
                Button {
                    navigation.open(.account)
                } label: {
                    Label("前往账户页", systemImage: "person.crop.circle")
                }
                Button {
                    navigation.open(.download)
                } label: {
                    Label("前往下载页（安装新版本）", systemImage: "arrow.down.circle")
                }
            }
            Section {
                Text("整合包管理入口按安卓行为放在「下载 → 整合包」标签；本页只做汇总与跳转。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
    }

    /// 安装器分区：加载器能力与诚实边界说明（真实加载器安装属 P1）。
    private var installerSection: some View {
        List {
            Section("加载器") {
                ForEach(LauncherProfile.LoaderFlavor.allCases, id: \.self) { flavor in
                    HStack {
                        Label(flavor.displayName, systemImage: "wrench.and.screwdriver")
                        Spacer()
                        Text(flavor == .plain ? "可真实安装" : "仅合成元数据")
                            .font(.caption2)
                            .foregroundStyle(flavor == .plain ? Color.secondary : Color.orange)
                    }
                }
            }
            Section {
                Text("本版只保证「原版」的真实安装（版本 JSON → jar → 依赖库 → 注册实例）。Fabric / Forge / NeoForge / Quilt / LiteLoader / OptiFine 的真实安装器（下载安装脚本与库）属 P1，当前仅写入加载器元数据标记。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text("未真机验证，本版仍不能进游戏。")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        .listStyle(.insetGrouped)
    }

    // MARK: - 小组件

    private func countRow(icon: String, title: String, count: Int) -> some View {
        HStack {
            Label(title, systemImage: icon)
            Spacer()
            Text("\(count)").foregroundStyle(.secondary)
        }
    }

    private func emptyState(icon: String, title: String, detail: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(.secondary)
            Text(title).font(.footnote)
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 管理页的 8 个分区（顺序与安卓 `ui_manage` 的 Tab 一致）。
enum ManageSection: String, CaseIterable, Identifiable {
    case gameSettings = "游戏设置"
    case management = "管理"
    case installer = "安装器"
    case mods = "模组"
    case worlds = "世界"
    case resourcePacks = "资源包"
    case shaderPacks = "光影"
    case blueprints = "蓝图"

    var id: String { rawValue }
}

import SwiftUI

/// 壳层导航状态（对齐安卓 `MainActivity` 的选中分支 + 返回栈）。
/// 说明：刻意不加 `@MainActor`（`AppContainer` 在非隔离上下文构造，加注解会触发编译错误），
/// 所有状态变更都由 SwiftUI 主线程回调触发。
final class ShellNavigationState: ObservableObject {
    /// 当前页面。
    @Published var page: ShellPage = .launch
    /// 访问历史（「返回」项使用）。
    @Published var history: [ShellPage] = []
    /// 顶部一行提示（如「尚无选中实例」）。
    @Published var notice: String?

    /// 历史最大长度（防止长时间使用后无限增长）。
    private let historyLimit = 32

    /// 是否可返回。
    var canGoBack: Bool { !history.isEmpty }

    /// 侧边栏选中：按 `ShellRoute` 解析（管理页无选中实例时回退版本页并给一行提示）。
    func select(_ page: ShellPage, hasSelectedProfile: Bool) {
        let resolved = ShellRoute.destination(for: page, hasSelectedProfile: hasSelectedProfile)
        if resolved.page != self.page {
            push(self.page)
        }
        withAnimation(.easeOut(duration: 0.25)) {
            self.page = resolved.page
            self.notice = resolved.notice
        }
    }

    /// 直接跳转（右列卡片、安装完成后跳版本页等，不走路由解析）。
    func open(_ page: ShellPage) {
        if page != self.page {
            push(self.page)
        }
        withAnimation(.easeOut(duration: 0.25)) {
            self.page = page
            self.notice = nil
        }
    }

    /// 返回上一页（无历史时回落启动页）。
    func back() {
        let previous = history.popLast() ?? .launch
        withAnimation(.easeOut(duration: 0.25)) {
            page = previous
            notice = nil
        }
    }

    /// 清掉顶部提示（提示已被用户看到）。
    func clearNotice() {
        notice = nil
    }

    private func push(_ page: ShellPage) {
        history.append(page)
        if history.count > historyLimit {
            history.removeFirst(history.count - historyLimit)
        }
    }
}

/// 壳层容器（v0.4.0）：自绘三栏，替换原来的 `TabView`。
/// - 宽 ≥ 700pt（iPad / iPhone 横屏）：侧边栏 + 内容区 + 右列（约 25% 宽）；
/// - 宽 < 700pt（iPhone 竖屏）：侧边栏 + 内容区，右列内容折叠进启动页顶部卡片条。
/// 最低 iOS 15，无法使用 `NavigationSplitView`（iOS 16+），因此全部自绘。
struct ShellContainerView: View {
    @EnvironmentObject private var container: AppContainer
    @StateObject private var navigation = ShellNavigationState()
    @StateObject private var launchAction = LaunchActionController()

    var body: some View {
        GeometryReader { proxy in
            let mode = ShellLayoutMode.resolve(width: Double(proxy.size.width))
            HStack(spacing: 0) {
                ShellSidebarView(mode: mode)
                    .frame(width: mode == .threeColumn ? 84 : 64)
                contentArea(mode: mode)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if mode == .threeColumn {
                    ShellRightColumn()
                        .frame(width: max(210, proxy.size.width * 0.25))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environmentObject(navigation)
        .environmentObject(launchAction)
        .fullScreenCover(item: $launchAction.launchContext) { context in
            // 注意：fullScreenCover 内容不继承 environmentObject；GameSurfaceView 只用显式传参。
            GameSurfaceView(launchContext: context, onExit: {
                launchAction.launchContext = nil
            })
        }
    }

    /// 内容区：顶部提示条 + 当前页（淡入 + 上滑 30pt，250ms）。
    @ViewBuilder
    private func contentArea(mode: ShellLayoutMode) -> some View {
        VStack(spacing: 0) {
            if let notice = navigation.notice {
                noticeBar(notice)
            }
            Group {
                pageView(navigation.page, mode: mode)
            }
            .id(navigation.page)
            .transition(.asymmetric(
                insertion: .opacity.combined(with: .offset(y: 30)),
                removal: .opacity
            ))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        }
    }

    private func noticeBar(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)
            Text(text).font(.caption)
            Spacer()
            Button("知道了") { navigation.clearNotice() }
                .font(.caption)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.thinMaterial)
    }

    @ViewBuilder
    private func pageView(_ page: ShellPage, mode: ShellLayoutMode) -> some View {
        switch page {
        case .launch:
            LaunchView(layoutMode: mode)
        case .manage:
            ManageHomeView()
        case .download:
            DownloadHomeView()
        case .controller:
            ControlPaletteView()
        case .multiplayer:
            MultiplayerHomeView()
        case .setting:
            SettingsView()
        case .account:
            AccountListView()
        case .version:
            VersionListView()
        }
    }
}

/// 左侧竖排侧边栏：严格 6 项 + 返回（账户 / 版本不在侧边栏，由右列卡片进入）。
struct ShellSidebarView: View {
    @EnvironmentObject private var container: AppContainer
    @EnvironmentObject private var navigation: ShellNavigationState
    let mode: ShellLayoutMode

    var body: some View {
        VStack(spacing: 6) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 6) {
                    ForEach(ShellPage.sidebarItems, id: \.self) { item in
                        sidebarItem(item)
                    }
                }
                .padding(.vertical, 4)
            }
            Divider()
            backItem
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 4)
        .frame(maxHeight: .infinity)
        .background(.thinMaterial)
    }

    /// 当前是否已有选中实例（决定「管理」是否回退版本页）。
    private var hasSelectedProfile: Bool {
        ShellSelection.currentProfile(
            profileStore: container.profileStore,
            configStore: container.configStore
        ) != nil
    }

    private func sidebarItem(_ item: ShellPage) -> some View {
        let selected = navigation.page == item
        return Button {
            navigation.select(item, hasSelectedProfile: hasSelectedProfile)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: item.iconName)
                    .font(.system(size: 18, weight: selected ? .semibold : .regular))
                Text(item.title)
                    .font(.system(size: 10))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(selected ? Color.accentColor : Color.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(selected ? Color.accentColor.opacity(0.14) : Color.clear)
            )
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityLabel(Text(item.title))
    }

    private var backItem: some View {
        Button {
            navigation.back()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 16))
                Text("返回")
                    .font(.system(size: 10))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(navigation.canGoBack ? Color.primary : Color.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(PlainButtonStyle())
        .disabled(!navigation.canGoBack)
        .accessibilityLabel(Text("返回"))
    }
}

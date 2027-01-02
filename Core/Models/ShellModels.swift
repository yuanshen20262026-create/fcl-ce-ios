import Foundation

/// 壳层的 8 个页面（与安卓 `UIManager` 的 8 个 ViewPager2 页一一对应）。
/// 注意：账户页与版本页**不是**侧边栏项，它们由右列的「账户卡片 / 版本卡片」进入。
enum ShellPage: String, CaseIterable, Hashable {
    case launch
    case manage
    case download
    case controller
    case multiplayer
    case setting
    case account
    case version

    /// 是否属于侧边栏项（安卓侧边栏只有 6 项）。
    var isSidebarItem: Bool {
        switch self {
        case .launch, .manage, .download, .controller, .multiplayer, .setting: return true
        case .account, .version: return false
        }
    }

    /// 侧边栏 6 项（顺序与安卓一致：启动 / 管理 / 下载 / 控制器 / 联机 / 设置）。
    static var sidebarItems: [ShellPage] {
        allCases.filter { $0.isSidebarItem }
    }

    /// 页面标题（用于切页标题条）。
    var title: String {
        switch self {
        case .launch: return "启动"
        case .manage: return "管理"
        case .download: return "下载"
        case .controller: return "控制器"
        case .multiplayer: return "联机"
        case .setting: return "设置"
        case .account: return "账户"
        case .version: return "版本"
        }
    }

    /// 侧边栏图标（SF Symbols，iOS 15 可用）。
    var iconName: String {
        switch self {
        case .launch: return "play.circle"
        case .manage: return "square.grid.2x2"
        case .download: return "arrow.down.circle"
        case .controller: return "gamecontroller"
        case .multiplayer: return "network"
        case .setting: return "gearshape"
        case .account: return "person.crop.circle"
        case .version: return "square.stack.3d.up"
        }
    }
}

/// 壳层布局模式：宽屏（iPad / 横屏）三栏，窄屏（iPhone 竖屏）紧凑两栏。
/// 用 `Double` 而不是 `CGFloat`：纯 Foundation 文件需要能在 Linux 上被 `swiftc` 直接编译断言。
enum ShellLayoutMode: Equatable {
    case threeColumn
    case compact

    /// 宽度阈值 700pt：达到即三栏（侧边栏 + 内容 + 右列），否则紧凑。
    static let threeColumnThreshold: Double = 700

    /// 由可用宽度判定布局模式。
    static func resolve(width: Double) -> ShellLayoutMode {
        width >= threeColumnThreshold ? .threeColumn : .compact
    }
}

/// 壳层路由解析（纯函数）。
enum ShellRoute {
    /// 「尚无选中实例」提示文案（`ShellRoute` 与各页空态共用同一常量，避免口径分裂）。
    static let noSelectedProfileNotice = "尚无选中实例"

    /// 目标页解析：管理页在没有选中实例时回退到版本页并给一行提示（照搬安卓行为）。
    static func destination(
        for page: ShellPage,
        hasSelectedProfile: Bool
    ) -> (page: ShellPage, notice: String?) {
        if page == .manage && !hasSelectedProfile {
            return (.version, noSelectedProfileNotice)
        }
        return (page, nil)
    }
}

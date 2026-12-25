import SwiftUI
import UIKit

/// 应用入口。最低 iOS 15，使用 SwiftUI App 生命周期。
@main
struct FCLApp: App {
    @StateObject private var bootstrap = AppBootstrap()
    @StateObject private var container = AppContainer()

    init() {
        configureTransparentChrome()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(bootstrap)
                .environmentObject(container)
                .environmentObject(container.themeStore)
                .task {
                    bootstrap.prepare()
                }
        }
    }

    /// Tab 栏 / 导航栏透明化（iOS 15 公开 API），让 ScrollView 类页面透出根背景。
    /// 已知限制：`Form` 页面在 iOS 15 仍保留系统分组背景（`.scrollContentBackground` 为 iOS 16+）。
    private func configureTransparentChrome() {
        if #available(iOS 15.0, *) {
            let tabBarAppearance = UITabBarAppearance()
            tabBarAppearance.configureWithTransparentBackground()
            UITabBar.appearance().standardAppearance = tabBarAppearance
            UITabBar.appearance().scrollEdgeAppearance = tabBarAppearance

            let navigationBarAppearance = UINavigationBarAppearance()
            navigationBarAppearance.configureWithTransparentBackground()
            UINavigationBar.appearance().standardAppearance = navigationBarAppearance
            UINavigationBar.appearance().scrollEdgeAppearance = navigationBarAppearance
        }
    }
}

/// 启动引导对象：在根视图出现前准备数据目录与默认配置。
final class AppBootstrap: ObservableObject {
    @Published private(set) var isReady = false
    @Published var preparationMessage = "正在准备启动器数据目录…"

    func prepare() {
        do {
            try Paths.ensureDirectories()
            isReady = true
            Logging.note("数据目录就绪：\(Paths.applicationSupportRoot.lastPathComponent)")
        } catch {
            preparationMessage = "数据目录准备失败：\(error.localizedDescription)"
            Logging.error(preparationMessage)
        }
    }
}

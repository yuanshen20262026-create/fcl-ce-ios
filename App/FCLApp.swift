import SwiftUI

/// 应用入口。最低 iOS 15，使用 SwiftUI App 生命周期。
@main
struct FCLApp: App {
    @StateObject private var bootstrap = AppBootstrap()
    @StateObject private var container = AppContainer()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(bootstrap)
                .environmentObject(container)
                .task {
                    bootstrap.prepare()
                }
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

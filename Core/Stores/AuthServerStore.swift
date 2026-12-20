import Foundation
import Combine

/// 外置认证服务器仓库（A-03）。
final class AuthServerStore: JSONStore<AuthServer> {
    init() {
        super.init(location: Paths.authServersIndex)
        if items.isEmpty {
            items = AuthServer.presets
            try? persist()
        }
    }

    func list() -> [AuthServer] { items }

    func addCustom(_ server: AuthServer) throws {
        var newServer = server
        newServer.isPreset = false
        items.append(newServer)
        try persist()
    }

    func remove(identifier: String) throws {
        // 预置项不允许删除。
        guard let target = items.first(where: { $0.identifier == identifier }), !target.isPreset else { return }
        items.removeAll { $0.identifier == identifier }
        try persist()
    }
}

import SwiftUI

/// 账户页：本地演示账户模型；真实微软 / 外置登录在 T04 接入。
struct AccountListView: View {
    @State private var accounts: [Account] = []

    var body: some View {
        NavigationView {
            List {
                if accounts.isEmpty {
                    Text("尚未添加账户。微软登录 / 外置登录将在 T04 接入。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(accounts) { account in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(account.playerName).font(.headline)
                            Text(account.kind.rawValue)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("账户")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: addOffline) {
                        Image(systemName: "plus")
                    }
                }
            }
        }
    }

    /// 仅用于骨架演示：生成一个离线账户对象，不持久化、不参与认证。
    private func addOffline() {
        let account = Account(
            identifier: UUID().uuidString,
            playerName: "Player\(accounts.count + 1)",
            kind: .offline,
            accessToken: "",
            tokenExpiresAt: .distantFuture,
            authServer: nil
        )
        accounts.append(account)
    }
}

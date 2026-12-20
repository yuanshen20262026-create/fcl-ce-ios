import SwiftUI

/// 账户列表（A-01~A-04）：类型标识、选中、登录/皮肤/服务器入口。
struct AccountListView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var showMicrosoft = false
    @State private var showExternal = false
    @State private var showServers = false
    @State private var selectedAccountId: String?

    private var accounts: [Account] { container.accountStore.list() }

    var body: some View {
        NavigationView {
            List {
                Section {
                    ForEach(accounts) { account in
                        NavigationLink(destination: SkinPreviewView(account: account).environmentObject(container)) {
                            HStack {
                                Image(systemName: kindIcon(account.kind))
                                    .foregroundStyle(account.identifier == selectedAccountId ? .blue : .secondary)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(account.playerName).font(.headline)
                                    Text(kindLabel(account.kind))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if account.identifier == selectedAccountId {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.blue)
                                }
                            }
                        }
                    }
                    .onDelete { indexSet in
                        let ids = indexSet.map { accounts[$0].identifier }
                        for id in ids { try? container.accountStore.remove(identifier: id) }
                    }
                } header: {
                    Text("账户（\(accounts.count)）")
                }
                Section("添加账户") {
                    Button("离线账户") { addOffline() }
                    Button("微软账户登录") { showMicrosoft = true }
                    Button("外置登录") { showExternal = true }
                }
                Section {
                    NavigationLink("外置服务器管理") {
                        AuthServerListView().environmentObject(container)
                    }
                }
            }
            .navigationTitle("账户")
            .onAppear {
                if selectedAccountId == nil {
                    selectedAccountId = container.configStore.configuration.activeAccountIdentifier
                }
            }
            .sheet(isPresented: $showMicrosoft) {
                MicrosoftLoginView().environmentObject(container)
            }
            .sheet(isPresented: $showExternal) {
                ExternalLoginView().environmentObject(container)
            }
            .sheet(isPresented: $showServers) {
                AuthServerListView().environmentObject(container)
            }
        }
    }

    private func addOffline() {
        let account = AuthService.shared.createOffline(playerName: "Player\(accounts.count + 1)")
        try? container.accountStore.upsert(account)
        if selectedAccountId == nil {
            select(account)
        }
    }

    private func select(_ account: Account) {
        selectedAccountId = account.identifier
        var config = container.configStore.configuration
        config.activeAccountIdentifier = account.identifier
        try? container.configStore.save(config)
    }

    private func kindIcon(_ kind: Account.Kind) -> String {
        switch kind {
        case .microsoft: return "person.badge.key"
        case .offline: return "person.crop.circle"
        case .external: return "server.rack"
        }
    }

    private func kindLabel(_ kind: Account.Kind) -> String {
        switch kind {
        case .microsoft: return "微软账户"
        case .offline: return "离线账户"
        case .external: return "外置账户"
        }
    }
}

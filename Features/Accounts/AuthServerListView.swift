import SwiftUI

/// 外置服务器增删（A-03）：预置项只读，自定义项可删。
struct AuthServerListView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var showAdd = false
    @State private var serverName = ""
    @State private var serverURL = ""

    private var servers: [AuthServer] { container.authServerStore.list() }

    var body: some View {
        List {
            Section {
                ForEach(servers) { server in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(server.name).font(.headline)
                        Text(server.baseURL)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .onDelete { indexSet in
                    let ids = indexSet.map { servers[$0].identifier }
                    for id in ids { try? container.authServerStore.remove(identifier: id) }
                }
            } header: {
                Text("认证服务器（\(servers.count)）")
            }
            Section {
                Text("预置服务器不可删除；可自行添加 LittleSkin 等 authlib-injector 服务。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("外置服务器")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(action: { showAdd = true }) { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showAdd) { addSheet }
    }

    private var addSheet: some View {
        NavigationView {
            Form {
                Section("服务器名称") {
                    TextField("例如：我的认证服", text: $serverName)
                }
                Section("Yggdrasil 根地址") {
                    TextField("https://example.com/api/yggdrasil", text: $serverURL)
                        .textFieldStyle(.roundedBorder)
                        .autocapitalization(.none)
                }
                Section {
                    Button("添加") {
                        let name = serverName.trimmingCharacters(in: .whitespacesAndNewlines)
                        let url = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty, url.hasPrefix("http") else { return }
                        let server = AuthServer(
                            identifier: UUID().uuidString,
                            name: name,
                            baseURL: url
                        )
                        try? container.authServerStore.addCustom(server)
                        serverName = ""
                        serverURL = ""
                        showAdd = false
                    }
                }
            }
            .navigationTitle("添加服务器")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { showAdd = false } }
            }
        }
    }
}

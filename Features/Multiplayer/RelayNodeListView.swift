import SwiftUI

/// 节点列表 / 测速排序 / 自定义地址（N-03/N-04/N-07/N-08）。
struct RelayNodeListView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var showAdd = false
    @State private var host = ""
    @State private var port = "25565"
    @State private var feedback = ""

    private var nodes: [RelayNode] { container.relayNodeStore.list() }
    private let service = MultiplayerService.shared

    var body: some View {
        List {
            Section {
                ForEach(nodes) { node in
                    HStack {
                        Image(systemName: node.isAvailable ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(node.isAvailable ? .green : .secondary)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(node.displayName.isEmpty ? node.endpoint : node.displayName)
                                .font(.headline)
                            Text(node.latencyMs < 0 ? "未测速" : "\(node.latencyMs) ms")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("测速") { probe(node) }.font(.caption)
                    }
                }
                .onDelete { indexSet in
                    let ids = indexSet.map { nodes[$0].identifier }
                    for id in ids { try? container.relayNodeStore.remove(identifier: id) }
                }
            } header: {
                Text("节点（\(nodes.count)）")
            }
            Section {
                Button("测速并排序") { probeAll() }
                Text(service.tunnelStatus()).font(.caption).foregroundStyle(.secondary)
            }
            if !feedback.isEmpty {
                Section { Text(feedback).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("节点列表")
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
                Section("主机") {
                    TextField("relay.example.com", text: $host)
                        .textFieldStyle(.roundedBorder)
                        .autocapitalization(.none)
                }
                Section("端口") {
                    TextField("25565", text: $port)
                        .keyboardType(.numberPad)
                }
                Section {
                    Button("添加") {
                        let h = host.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !h.isEmpty, let p = Int(port), p > 0, p <= 65535 else { return }
                        let node = RelayNode(
                            identifier: UUID().uuidString,
                            host: h,
                            port: p,
                            displayName: h
                        )
                        try? container.relayNodeStore.addCustom(node)
                        host = ""
                        showAdd = false
                    }
                }
            }
            .navigationTitle("自定义节点")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { showAdd = false } }
            }
        }
    }

    private func probe(_ node: RelayNode) {
        Task {
            let result = await service.probe(node: node)
            await MainActor.run {
                try? container.relayNodeStore.updateLatency(identifier: node.identifier, value: result.latencyMs)
                feedback = result.isAvailable ? "\(node.endpoint)：\(result.latencyMs) ms" : "\(node.endpoint)：不可达"
            }
        }
    }

    private func probeAll() {
        Task {
            for node in nodes {
                let result = await service.probe(node: node)
                await MainActor.run {
                    try? container.relayNodeStore.updateLatency(identifier: node.identifier, value: result.latencyMs)
                }
            }
            await MainActor.run { feedback = "测速完成" }
        }
    }
}

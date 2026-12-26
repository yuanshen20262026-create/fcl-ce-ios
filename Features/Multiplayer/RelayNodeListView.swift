import SwiftUI

/// 节点列表 / 测速排序 / 自定义地址 / 刷新官方节点（N-03/N-04/N-07/N-08）。
/// v0.3.3：官方节点拉取（`HongshiNodeService`，失败/空回退内置种子节点）、
/// 自定义节点经 `normalizeNode` 校验并置顶、端口默认 4396（对齐安卓 `HongshiRelay`）。
struct RelayNodeListView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var showAdd = false
    @State private var host = ""
    @State private var port = "\(RelayNode.defaultPort)"
    @State private var feedback = ""
    @State private var addFeedback = ""
    @State private var isRefreshing = false
    @State private var revision = 0

    private var nodes: [RelayNode] {
        _ = revision
        return container.relayNodeStore.list()
    }

    private let service = MultiplayerService.shared

    var body: some View {
        List {
            Section {
                ForEach(nodes, id: \.identifier) { node in
                    HStack {
                        Image(systemName: node.isAvailable ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(node.isAvailable ? .green : .secondary)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(node.displayName.isEmpty ? node.endpoint : node.displayName)
                                .font(.headline)
                            Text("\(node.endpoint) · \(kindLabel(node.kind))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(node.latencyMs < 0 ? "未测速 / 不可达" : "\(node.latencyMs) ms")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("测速") { probe(node) }.font(.caption)
                    }
                }
                .onDelete { indexSet in
                    let ids = indexSet.map { nodes[$0].identifier }
                    for id in ids {
                        guard let target = nodes.first(where: { $0.identifier == id }) else { continue }
                        if target.kind == .custom {
                            try? container.relayNodeStore.remove(identifier: id)
                        } else {
                            feedback = "内置节点不可删除（仅自定义节点可删）"
                        }
                    }
                    revision += 1
                }
                if nodes.isEmpty {
                    Text("暂无节点：请点「刷新官方节点」（官方接口不可用时自动回退内置种子节点 hongshi.site / cn.hongshi.site）")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("节点（\(nodes.count)）")
            }

            Section {
                Button(isRefreshing ? "正在刷新官方节点…" : "刷新官方节点") { refreshOfficialNodes() }
                    .disabled(isRefreshing)
                Button("测速并排序") { probeAll() }
                Text(service.tunnelStatus()).font(.caption).foregroundStyle(.secondary)
            } header: {
                Text("节点来源：官方 hongshi.site/api/server/list（5 秒超时）→ 失败/空回退内置种子")
            }

            if !feedback.isEmpty {
                Section { Text(feedback).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("节点列表")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(action: {
                    host = ""
                    port = "\(RelayNode.defaultPort)"
                    addFeedback = ""
                    showAdd = true
                }) { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showAdd) { addSheet }
    }

    private var addSheet: some View {
        NavigationView {
            Form {
                Section("主机") {
                    TextField("hongshi.site 或 host:port", text: $host)
                        .textFieldStyle(.roundedBorder)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }
                Section {
                    TextField("\(RelayNode.defaultPort)", text: $port)
                        .keyboardType(.numberPad)
                } header: {
                    Text("端口（默认 \(RelayNode.defaultPort)；若主机里已写端口则以其为准）")
                }
                Section {
                    Button("添加") { addCustomNode() }
                    if !addFeedback.isEmpty {
                        Text(addFeedback).font(.footnote).foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("校验规则（对齐安卓 normalizeNode）：去 http(s):// 前缀与路径、去空白、无端口补 \(RelayNode.defaultPort)，host 不能为空，端口 1~65535。自定义节点置顶显示。")
                }
            }
            .navigationTitle("自定义节点")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { showAdd = false } }
            }
        }
    }

    private func addCustomNode() {
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPort = port.trimmingCharacters(in: .whitespacesAndNewlines)
        // 主机里已含端口时以主机为准，否则拼上端口输入框的值再走统一规范化。
        let raw: String
        if trimmedHost.contains(":") {
            raw = trimmedHost
        } else if trimmedPort.isEmpty {
            raw = trimmedHost
        } else {
            raw = "\(trimmedHost):\(trimmedPort)"
        }
        guard let normalized = HongshiNodeService.normalizeNode(raw),
              let parts = HongshiNodeService.splitHostPort(normalized) else {
            addFeedback = "地址不合法：请检查主机与端口（端口需为 1~65535 的整数），例如 hongshi.site:\(RelayNode.defaultPort)"
            return
        }
        let node = RelayNode(
            identifier: "custom-\(UUID().uuidString)",
            host: parts.host,
            port: parts.port,
            displayName: "自定义 (\(parts.host):\(parts.port))"
        )
        do {
            try container.relayNodeStore.addCustom(node)
            MultiplayerLogService.shared.record("自定义节点已添加：\(parts.host):\(parts.port)")
            revision += 1
            host = ""
            port = "\(RelayNode.defaultPort)"
            addFeedback = ""
            showAdd = false
        } catch {
            addFeedback = "保存失败：\(error.localizedDescription)"
        }
    }

    private func kindLabel(_ kind: NodeKind) -> String {
        switch kind {
        case .official: return "官方"
        case .seed: return "内置种子"
        case .custom: return "自定义"
        }
    }

    private func refreshOfficialNodes() {
        guard !isRefreshing else { return }
        isRefreshing = true
        feedback = "正在请求官方节点列表（超时 5 秒）…"
        Task {
            let outcome = await HongshiNodeService.fetchOfficialNodes()
            await MainActor.run {
                if outcome.source == .official {
                    try? container.relayNodeStore.replaceOfficial(outcome.nodes)
                } else {
                    try? container.relayNodeStore.replaceSeeds(outcome.nodes)
                }
                revision += 1
                feedback = outcome.message
                isRefreshing = false
            }
        }
    }

    private func probe(_ node: RelayNode) {
        Task {
            let result = await service.probe(node: node, timeoutSeconds: HongshiNodeService.probeTimeoutSeconds)
            await MainActor.run {
                try? container.relayNodeStore.updateLatency(identifier: node.identifier, value: result.latencyMs)
                feedback = result.isAvailable ? "\(node.endpoint)：\(result.latencyMs) ms" : "\(node.endpoint)：不可达"
                revision += 1
            }
        }
    }

    private func probeAll() {
        Task {
            for node in nodes {
                let result = await service.probe(node: node, timeoutSeconds: HongshiNodeService.probeTimeoutSeconds)
                await MainActor.run {
                    try? container.relayNodeStore.updateLatency(identifier: node.identifier, value: result.latencyMs)
                    revision += 1
                }
            }
            await MainActor.run {
                feedback = "测速完成（按延迟升序，未测通排后不丢弃）"
                revision += 1
            }
        }
    }
}

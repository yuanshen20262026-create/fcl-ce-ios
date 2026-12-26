import SwiftUI

/// 依赖图谱 / 冲突建议 / 自动补全计划 / 方案切换（M-04~M-09/M-12）。
struct ModDependencyView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var presetName = ""
    @State private var feedback = ""

    private var profileId: String { container.configStore.configuration.activeProfileIdentifier ?? "" }

    private var currentMods: [ModInfo] { container.modStore.list(profileId: profileId) }

    private var plan: DependencyResolver.RepairPlan {
        let version = container.profileStore.list().first(where: { $0.identifier == profileId })?.minecraftVersion ?? ""
        return DependencyResolver.shared.analyze(mods: currentMods, minecraftVersion: version, loader: .plain)
    }

    private var presets: [ModPreset] { container.modPresetStore.list(profileId: profileId) }

    var body: some View {
        List {
            Section("依赖数据来源") {
                Text("当前参与分析：\(currentMods.count) 个模组。必需依赖来自「模组」页扫描 mods 目录时解析的 fabric.mod.json / quilt.mod.json / mods.toml / mcmod.info；未解析清单的模组仅按文件名参与。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("依赖补全计划") {
                if plan.missingIdentifiers.isEmpty {
                    Text("依赖已完整").font(.footnote).foregroundStyle(.secondary)
                } else {
                    ForEach(plan.missingIdentifiers, id: \.self) { missing in
                        HStack {
                            Image(systemName: "questionmark.circle")
                            Text("缺失前置：\(missing)").font(.footnote)
                        }
                    }
                    Button("一键补全（加入下载队列）") { enqueueMissing() }
                }
            }
            Section("冲突与建议") {
                if plan.conflicts.isEmpty {
                    Text("未发现冲突").font(.footnote).foregroundStyle(.secondary)
                } else {
                    ForEach(plan.conflicts) { conflict in
                        HStack(alignment: .top) {
                            Image(systemName: conflict.severity == "error" ? "exclamationmark.triangle.fill" : "exclamationmark.circle")
                                .foregroundStyle(conflict.severity == "error" ? .red : .orange)
                            Text(conflict.reason).font(.footnote)
                        }
                    }
                }
                if let renderer = plan.suggestedRenderer {
                    Text("建议渲染器：\(renderer)").font(.footnote).foregroundStyle(.blue)
                }
            }
            Section("模组方案") {
                ForEach(presets) { preset in
                    Button("切换方案：\(preset.presetName)") { apply(preset: preset) }
                }
                HStack {
                    TextField("新方案名称", text: $presetName)
                        .textFieldStyle(.roundedBorder)
                    Button("保存") { savePreset() }
                }
            }
            if !feedback.isEmpty {
                Section { Text(feedback).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("依赖与方案")
    }

    private func enqueueMissing() {
        let tasks = plan.missingIdentifiers.compactMap { name -> DownloadService.TaskItem? in
            guard let url = URL(string: "https://example.invalid/mods/\(name).jar") else { return nil }
            return DownloadService.TaskItem(
                id: UUID().uuidString,
                displayName: name,
                remoteLocation: url,
                destination: Paths.modpacksRoot.appendingPathComponent("\(name).jar"),
                expectedSha1: nil,
                categoryTag: "mod"
            )
        }
        container.downloadService.enqueue(tasks: tasks)
        feedback = "已将 \(tasks.count) 项前置加入下载队列（示例源，待接入真实仓库）"
    }

    private func savePreset() {
        let name = presetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let preset = ModPreset(
            identifier: UUID().uuidString,
            presetName: name,
            enabledModIdentifiers: currentMods.filter { $0.isActive }.map { $0.identifier },
            profileIdentifier: profileId
        )
        try? container.modPresetStore.upsert(preset)
        presetName = ""
        feedback = "方案已保存：\(name)"
    }

    private func apply(preset: ModPreset) {
        let enabled = Set(preset.enabledModIdentifiers)
        var updated = currentMods
        for index in updated.indices {
            updated[index].isActive = enabled.contains(updated[index].identifier)
        }
        try? container.modStore.apply(profileId: profileId, changes: updated)
        feedback = "已切换方案：\(preset.presetName)"
    }
}

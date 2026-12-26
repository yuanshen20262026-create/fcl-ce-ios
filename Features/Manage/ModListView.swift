import SwiftUI
import UIKit

/// 模组列表（M-01/M-11/M-13）：扫描索引、排序、搜索、导入前快检。
/// v0.3.1：工具栏菜单新增「扫描 mods 目录」（真实解析 jar 清单）与「导出模组清单」（写剪贴板）。
struct ModListView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var keyword = ""
    @State private var activeOnly = false
    @State private var showImport = false
    @State private var importedName = ""
    @State private var importFeedback = ""

    private var profileId: String { container.configStore.configuration.activeProfileIdentifier ?? "" }

    private var visibleMods: [ModInfo] {
        let normalized = keyword.lowercased()
        return container.modStore.list(profileId: profileId)
            .filter { mod in
                if activeOnly && !mod.isActive { return false }
                if normalized.isEmpty { return true }
                return mod.preferredName.lowercased().contains(normalized)
                    || mod.versionLabel.lowercased().contains(normalized)
            }
            .sorted { $0.preferredName < $1.preferredName }
    }

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("搜索模组", text: $keyword)
                        .textFieldStyle(.roundedBorder)
                    Toggle("启用", isOn: $activeOnly)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
            }
            Section {
                ForEach(visibleMods) { mod in
                    NavigationLink(destination: ModInfoView(mod: mod).environmentObject(container)) {
                        HStack {
                            Image(systemName: mod.isActive ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(mod.isActive ? .green : .secondary)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(mod.preferredName).font(.headline)
                                Text("\(mod.versionLabel) · \(mod.loader.displayName)\(mod.sourceTag.isEmpty ? "" : " · \(mod.sourceTag)")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } header: {
                Text("模组（\(visibleMods.count)）")
            }
            Section("操作") {
                Button("扫描 mods 目录") { scanMods() }
                Button("导出模组清单（复制到剪贴板）") { exportManifest() }
            }
            Section {
                NavigationLink("依赖与冲突") {
                    ModDependencyView().environmentObject(container)
                }
            }
            if !importFeedback.isEmpty {
                Section {
                    Text(importFeedback).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("模组")
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Menu {
                    Button("扫描 mods 目录") { scanMods() }
                    Button("导出模组清单") { exportManifest() }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(action: { showImport = true }) { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showImport) { importSheet }
    }

    private var importSheet: some View {
        NavigationView {
            Form {
                Section("模组文件名") {
                    TextField("例如：jei-1.20.1.jar", text: $importedName)
                }
                Section {
                    Button("快检并导入") { quickImport() }
                }
                Section {
                    Text("导入前按加载器与游戏版本快检（M-11）。真实文件导入用系统文件面板，后续批次接入。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("导入模组")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { showImport = false } }
            }
        }
    }

    private func quickImport() {
        let name = importedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let candidate = ModInfo(
            identifier: UUID().uuidString,
            fileName: name,
            displayName: name,
            versionLabel: "未知",
            targetMinecraft: container.profileStore.list().first?.minecraftVersion ?? "",
            loader: .plain,
            requiredBy: [],
            conflictingWith: [],
            isActive: true
        )
        let targetVersion = container.profileStore.list().first(where: { $0.identifier == profileId })?.minecraftVersion ?? candidate.targetMinecraft
        if let error = DependencyResolver.shared.preimportCheck(
            candidate: candidate,
            minecraftVersion: targetVersion,
            loader: .plain
        ) {
            importFeedback = "快检未通过：\(error.reason)"
        } else {
            try? container.modStore.upsert(candidate, profileId: profileId)
            importFeedback = "已导入：\(name)"
        }
        importedName = ""
        showImport = false
    }

    /// 扫描模组目录并解析清单（M-01/M-05）；失败与统计都给出明确中文反馈。
    private func scanMods() {
        guard !profileId.isEmpty else {
            importFeedback = "扫描失败：当前未选中实例"
            return
        }
        switch container.modStore.scanDirectory(profileId: profileId) {
        case .failure(let error):
            importFeedback = "扫描失败：\(error.reason)"
            Logging.error("模组目录扫描失败：\(error.reason)")
        case .success(let report):
            importFeedback = "已扫描 \(report.fileCount) 个 jar：解析成功 \(report.parsedCount)，未解析 \(report.unparsedCount)，新增 \(report.addedCount)，更新 \(report.updatedCount)，保留索引 \(report.keptIndexCount)"
            Logging.structured("模组目录扫描完成", fields: [
                "dir": report.directoryPath,
                "files": "\(report.fileCount)",
                "parsed": "\(report.parsedCount)",
                "unparsed": "\(report.unparsedCount)",
                "added": "\(report.addedCount)",
                "updated": "\(report.updatedCount)",
                "keptIndex": "\(report.keptIndexCount)"
            ])
        }
    }

    /// 导出模组清单到系统剪贴板（M-09）；空列表明确提示。
    private func exportManifest() {
        let mods = container.modStore.list(profileId: profileId)
        guard !mods.isEmpty else {
            importFeedback = "导出失败：当前实例没有模组可导出（可先「扫描 mods 目录」或导入模组）"
            return
        }
        let text = container.modStore.exportManifest(profileId: profileId)
        guard !text.isEmpty else {
            importFeedback = "导出失败：清单文本为空"
            return
        }
        UIPasteboard.general.string = text
        importFeedback = "已复制模组清单到剪贴板（\(mods.count) 个模组，\(text.count) 字符）"
        Logging.note("已导出模组清单到剪贴板（\(mods.count) 个模组）")
    }
}

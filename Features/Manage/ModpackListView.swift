import SwiftUI
import UniformTypeIdentifiers

/// 整合包导入 / 安装 / 导出 / 更新 / MultiMC（P-01~P-07）。
/// v0.3.0：导出成功后弹出 `ActivityShareSheet` 系统分享面板（P-04），失败给出明确原因。
struct ModpackListView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var showImporter = false
    @State private var feedback = ""
    @State private var shareItems: [Any] = []
    @State private var showShareSheet = false

    private var packs: [ModpackManifest] { container.modpackStore.list() }

    var body: some View {
        List {
            Section {
                ForEach(packs) { pack in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(pack.displayName).font(.headline)
                        Text("\(pack.format.rawValue) · MC \(pack.minecraftVersion) · \(pack.fileCount) 文件")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 12) {
                            Button("安装") { install(pack) }
                            Button("导出清单") { export(pack) }
                            if pack.installedProfileIdentifier != nil {
                                Label("已安装", systemImage: "checkmark.circle")
                                    .font(.caption)
                                    .foregroundStyle(.green)
                            }
                        }
                        .font(.caption)
                    }
                }
                .onDelete { indexSet in
                    let ids = indexSet.map { packs[$0].identifier }
                    for id in ids { try? container.modpackStore.remove(identifier: id) }
                }
            } header: {
                Text("整合包（\(packs.count)）")
            }
            Section {
                Button("导入整合包 zip") { showImporter = true }
            }
            if !feedback.isEmpty {
                Section { Text(feedback).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("整合包")
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.zip, .json]) { result in
            switch result {
            case .success(let url):
                let accessed = url.startAccessingSecurityScopedResource()
                handleImport(url)
                if accessed { url.stopAccessingSecurityScopedResource() }
            case .failure(let error):
                feedback = "选择失败：\(error.localizedDescription)"
            }
        }
        .sheet(isPresented: $showShareSheet) {
            ActivityShareSheet(items: shareItems)
        }
    }

    private func handleImport(_ url: URL) {
        guard let data = try? Data(contentsOf: url) else {
            feedback = "读取失败"
            return
        }
        let result: Result<ModpackManifest, FclError>
        if url.pathExtension.lowercased() == "json" {
            result = ModpackService.shared.install(
                manifestData: data,
                displayName: url.deletingPathExtension().lastPathComponent
            )
        } else {
            result = ModpackService.shared.importMultiMC(from: url)
        }
        switch result {
        case .success(var manifest):
            manifest.fingerprint = ModpackService.shared.fingerprint(of: data)
            try? container.modpackStore.upsert(manifest)
            feedback = "已导入：\(manifest.displayName)"
        case .failure(let error):
            feedback = "导入失败：\(error.reason)"
        }
    }

    private func install(_ pack: ModpackManifest) {
        guard let data = try? JSONSerialization.data(withJSONObject: ["name": pack.displayName]) else {
            feedback = "安装失败：清单不可用"
            return
        }
        switch ModpackService.shared.install(manifestData: data, displayName: pack.displayName) {
        case .success(let installed):
            try? container.modpackStore.markInstalled(identifier: pack.identifier, profileId: installed.installedProfileIdentifier ?? "")
            feedback = "已安装：\(pack.displayName)"
        case .failure(let error):
            feedback = "安装失败：\(error.reason)"
        }
    }

    /// 导出整合包清单（P-04）：成功后弹出系统分享面板；失败给出明确原因。
    private func export(_ pack: ModpackManifest) {
        switch ModpackService.shared.export(manifest: pack, mods: []) {
        case .success(let url):
            guard FileManager.default.fileExists(atPath: url.path) else {
                feedback = "导出失败：导出文件未生成（\(url.lastPathComponent)）"
                return
            }
            feedback = "已导出：\(url.lastPathComponent)"
            shareItems = [url]
            showShareSheet = true
        case .failure(let error):
            feedback = "导出失败：\(error.reason)"
        }
    }
}

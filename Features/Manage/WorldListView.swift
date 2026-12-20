import SwiftUI
import UniformTypeIdentifiers

/// 世界列表 / 详情 / 导入导出 / 备份（W-01~W-07）。
struct WorldListView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var showImporter = false
    @State private var feedback = ""

    private var profileId: String { container.configStore.configuration.activeProfileIdentifier ?? "" }
    private var worlds: [WorldInfo] { container.worldStore.list(profileId: profileId) }

    var body: some View {
        List {
            Section {
                ForEach(worlds) { world in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(world.worldName).font(.headline)
                        Text("\(world.minecraftVersion) · \(world.byteSize / 1024) KB")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 12) {
                            Button("备份") { backup(world) }
                            Button("还原最新") { restoreLatest(world) }
                            if world.isSnapshotPending {
                                Label("待快照", systemImage: "camera")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                        }
                        .font(.caption)
                    }
                }
                .onDelete { indexSet in
                    let ids = indexSet.map { worlds[$0].identifier }
                    for id in ids { try? container.worldStore.remove(identifier: id, profileId: profileId) }
                }
            } header: {
                Text("世界（\(worlds.count)）")
            }
            Section {
                Button("导入世界 zip") { showImporter = true }
            }
            if !feedback.isEmpty {
                Section { Text(feedback).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("世界")
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.zip]) { result in
            switch result {
            case .success(let url):
                let accessed = url.startAccessingSecurityScopedResource()
                switch container.worldStore.importWorld(from: url, profileId: profileId) {
                case .success(let world): feedback = "已导入：\(world.worldName)"
                case .failure(let error): feedback = "导入失败：\(error.reason)"
                }
                if accessed { url.stopAccessingSecurityScopedResource() }
            case .failure(let error):
                feedback = "选择失败：\(error.localizedDescription)"
            }
        }
    }

    private func backup(_ world: WorldInfo) {
        let folder = Paths.savesDirectory(profileId: profileId).appendingPathComponent(world.folderName, isDirectory: true)
        switch WorldBackupService.shared.backup(worldFolder: folder, profileId: profileId) {
        case .success:
            try? container.worldStore.markBackedUp(identifier: world.identifier, profileId: profileId)
            feedback = "已备份：\(world.worldName)"
        case .failure(let error):
            feedback = "备份失败：\(error.reason)"
        }
    }

    private func restoreLatest(_ world: WorldInfo) {
        let backups = WorldBackupService.shared.listBackups(profileId: profileId)
        guard let latest = backups.first else {
            feedback = "暂无备份"
            return
        }
        switch WorldBackupService.shared.restore(backup: latest, profileId: profileId) {
        case .success(let url): feedback = "已还原到：\(url.lastPathComponent)"
        case .failure(let error): feedback = "还原失败：\(error.reason)"
        }
    }
}

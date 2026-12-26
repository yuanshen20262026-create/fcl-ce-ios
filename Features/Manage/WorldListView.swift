import SwiftUI
import UniformTypeIdentifiers

/// 世界列表 / 详情 / 导入导出 / 备份（W-01~W-07）。
/// v0.3.0：新增「导出」——`ArchiveService.pack` 打包 `saves/<世界目录>` 到
/// `Paths.tempRoot/导出-<世界名>-<时间戳>.zip`，并用 `ActivityShareSheet` 弹出系统分享面板；
/// 失败时给出明确中文原因，不留静默失败。
struct WorldListView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var showImporter = false
    @State private var feedback = ""
    @State private var shareItems: [Any] = []
    @State private var showShareSheet = false
    @State private var rulesWorld: WorldInfo? = nil

    private var profileId: String { container.configStore.configuration.activeProfileIdentifier ?? "" }
    private var worlds: [WorldInfo] { container.worldStore.list(profileId: profileId) }

    var body: some View {
        List {
            Section {
                ForEach(worlds) { world in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(world.worldName).font(.headline)
                        Text("\(world.minecraftVersion) · \(world.byteSize / 1024) KB · 来源：\(world.sourceDisplayName) · 名称来源：\(world.nameSourceDisplayName)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 12) {
                            Button("游戏规则") { rulesWorld = world }
                            Button("备份") { backup(world) }
                            Button("还原最新") { restoreLatest(world) }
                            Button("导出") { export(world) }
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
                Button("重新扫描世界") { scanWorlds() }
                Text("扫描 \(Paths.savesDirectory(profileId: profileId).path) 下的一级子目录：读取 level.dat（gzip + NBT）取世界名/版本/难度，解析失败回退目录名并标注；不丢失既有索引条目（来源区分「扫描」/「索引」）。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
        .sheet(isPresented: $showShareSheet) {
            ActivityShareSheet(items: shareItems)
        }
        .sheet(item: $rulesWorld) { world in
            WorldGameRulesView(world: world, profileId: profileId)
                .environmentObject(container)
        }
    }

    /// 重新扫描 saves/ 目录（W-01，v0.3.1）；失败与统计都给出明确中文反馈。
    private func scanWorlds() {
        guard !profileId.isEmpty else {
            feedback = "扫描失败：当前未选中实例（请先选择实例）"
            return
        }
        switch container.worldStore.scanDirectory(profileId: profileId) {
        case .failure(let error):
            feedback = "扫描失败：\(error.reason)"
            Logging.error("世界目录扫描失败：\(error.reason)")
        case .success(let report):
            feedback = "已扫描 \(report.scannedCount) 个世界目录：level.dat 解析成功 \(report.levelDatParsedCount)，名称回退目录名 \(report.fallbackNameCount)；新增 \(report.addedCount)，更新 \(report.updatedCount)，保留索引条目 \(report.keptIndexCount)"
            Logging.structured("世界目录扫描完成", fields: [
                "saves": report.savesPath,
                "scanned": "\(report.scannedCount)",
                "parsed": "\(report.levelDatParsedCount)",
                "fallback": "\(report.fallbackNameCount)",
                "keptIndex": "\(report.keptIndexCount)"
            ])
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

    // MARK: - 导出（W-02，v0.3.0）

    /// 打包世界目录为临时 zip 并弹出系统分享面板；每步失败都给出明确原因。
    private func export(_ world: WorldInfo) {
        let folder = Paths.savesDirectory(profileId: profileId)
            .appendingPathComponent(world.folderName, isDirectory: true)
        guard FileManager.default.fileExists(atPath: folder.path) else {
            feedback = "导出失败：找不到世界目录 \(world.folderName)（可能已被删除或尚未下载）"
            return
        }
        let tempRoot = Paths.tempRoot
        do {
            try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true, attributes: nil)
        } catch {
            feedback = "导出失败：无法创建临时目录（\(error.localizedDescription)）"
            return
        }
        let safeName = sanitizedFileName(world.worldName)
        let stamp = ISO8601DateFormatter().string(from: Date())
            .replacingOccurrences(of: ":", with: "-")
        let target = tempRoot.appendingPathComponent("导出-\(safeName)-\(stamp).zip")
        switch ArchiveService.pack(directory: folder, to: target) {
        case .failure(let error):
            feedback = "导出失败：\(error.reason)"
        case .success(let url):
            feedback = "已导出：\(url.lastPathComponent)"
            shareItems = [url]
            showShareSheet = true
            Logging.structured("世界已导出", fields: [
                "world": world.worldName,
                "folder": world.folderName,
                "file": url.lastPathComponent
            ])
        }
    }

    /// 文件名净化：去掉路径分隔符与控制字符，空串回退「世界」。
    private func sanitizedFileName(_ raw: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        let cleaned = raw.components(separatedBy: forbidden).joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "世界" : cleaned
    }
}

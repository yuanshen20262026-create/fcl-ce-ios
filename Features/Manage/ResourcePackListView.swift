import SwiftUI
import UniformTypeIdentifiers

/// 资源包管理（R-01~R-04）：扫描、启停、多文件导入、删除。
/// v0.3.2：接入真实目录扫描（目录 + zip，读取 pack.mcmeta 的 pack_format/description），
/// 「重新扫描资源包」显示扫描统计与 pack_format / 目录标注；空目录给明确提示。
struct ResourcePackListView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var showImporter = false
    @State private var feedback = ""
    @State private var scanSummary = ""

    private var packs: [ResourcePack] { container.resourcePackStore.list() }

    var body: some View {
        List {
            Section {
                ForEach(packs) { pack in
                    HStack {
                        Image(systemName: pack.isEnabled ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(pack.isEnabled ? .green : .secondary)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(pack.displayName).font(.headline)
                            Text(detailLine(pack))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let description = pack.packDescription, !description.isEmpty {
                                Text("描述：\(description)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            if let note = pack.scanNote, !note.isEmpty {
                                Text(note)
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }
                        }
                        Spacer()
                        Button("切换") { try? container.resourcePackStore.toggle(identifier: pack.identifier) }
                            .font(.caption)
                    }
                }
                .onDelete { indexSet in
                    let ids = indexSet.map { packs[$0].identifier }
                    for id in ids { try? container.resourcePackStore.remove(identifier: id) }
                }
            } header: {
                Text("资源包（\(packs.count)）")
            }
            Section {
                Button("重新扫描资源包") {
                    scanPacks()
                }
                if !scanSummary.isEmpty {
                    Text(scanSummary)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Button("导入资源包 zip") { showImporter = true }
            } header: {
                Text("目录扫描")
            }
            if !feedback.isEmpty {
                Section { Text(feedback).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("资源包")
        .onAppear {
            container.resourcePackStore.scan()
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.zip]) { result in
            switch result {
            case .success(let url):
                let accessed = url.startAccessingSecurityScopedResource()
                do {
                    let target = Paths.resourcePacksRoot.appendingPathComponent(url.lastPathComponent)
                    try AtomicFile.write(try Data(contentsOf: url), to: target)
                    container.resourcePackStore.scan()
                    feedback = "已导入：\(url.lastPathComponent)"
                    scanSummary = ""
                } catch {
                    feedback = "导入失败：\(error.localizedDescription)"
                }
                if accessed { url.stopAccessingSecurityScopedResource() }
            case .failure(let error):
                feedback = "选择失败：\(error.localizedDescription)"
            }
        }
    }

    private func detailLine(_ pack: ResourcePack) -> String {
        var parts: [String] = ["\(pack.fileSize / 1024) KB"]
        if let isDirectory = pack.isDirectory {
            parts.append(isDirectory ? "目录" : "zip")
        }
        if let format = pack.packFormat {
            parts.append("pack_format \(format)")
        } else {
            parts.append("pack_format 未知")
        }
        parts.append(pack.sourceTag.isEmpty ? "本地" : pack.sourceTag)
        return parts.joined(separator: " · ")
    }

    /// 重新扫描资源包目录并展示统计（失败明确反馈，不静默）。
    private func scanPacks() {
        switch container.resourcePackStore.scanDirectory() {
        case .failure(let error):
            scanSummary = ""
            feedback = "扫描失败：\(error.reason)"
            Logging.error("资源包目录扫描失败：\(error.reason)")
        case .success(let report):
            if report.emptyDirectory {
                scanSummary = "资源包目录为空（\(report.rootPath)）：暂无可扫描的目录或 zip"
            } else {
                scanSummary = "已扫描 \(report.scannedCount) 项（目录 \(report.directoryCount) / zip \(report.zipCount)）：pack.mcmeta 解析成功 \(report.parsedManifestCount)，回退 \(report.fallbackCount)；新增 \(report.addedCount)，更新 \(report.updatedCount)，保留索引 \(report.keptCount)"
            }
            feedback = ""
            Logging.structured("资源包目录扫描完成", fields: [
                "scanned": "\(report.scannedCount)",
                "parsed": "\(report.parsedManifestCount)",
                "fallback": "\(report.fallbackCount)",
                "keptIndex": "\(report.keptCount)"
            ])
        }
    }
}

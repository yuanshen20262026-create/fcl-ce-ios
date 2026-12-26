import SwiftUI
import UniformTypeIdentifiers

/// 光影包管理（SH-01~SH-03）：扫描、启停、导入、删除、兼容提示。
/// v0.3.2：接入真实目录扫描（目录 + zip，识别 shaders 目录结构、读取 profile 展示名与
/// iris / optifine 兼容提示），「重新扫描光影包」显示扫描统计；空目录给明确提示。
struct ShaderPackListView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var showImporter = false
    @State private var feedback = ""
    @State private var scanSummary = ""

    private var packs: [ShaderPack] { container.shaderPackStore.list() }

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
                            if let features = pack.shaderFeatures, !features.isEmpty {
                                Text("特性：\(features.joined(separator: " / "))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            if !pack.compatibilityNote.isEmpty {
                                Text(pack.compatibilityNote)
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }
                        }
                        Spacer()
                        Button("切换") { try? container.shaderPackStore.toggle(identifier: pack.identifier) }
                            .font(.caption)
                    }
                }
                .onDelete { indexSet in
                    let ids = indexSet.map { packs[$0].identifier }
                    for id in ids { try? container.shaderPackStore.remove(identifier: id) }
                }
            } header: {
                Text("光影（\(packs.count)）")
            }
            Section {
                Button("重新扫描光影包") {
                    scanPacks()
                }
                if !scanSummary.isEmpty {
                    Text(scanSummary)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Button("导入光影 zip") { showImporter = true }
            } header: {
                Text("目录扫描")
            }
            Section {
                Text("光影实际渲染依赖运行时（Batch E 之后）；此处仅管理文件、识别包结构与展示兼容提示。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if !feedback.isEmpty {
                Section { Text(feedback).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("光影")
        .onAppear {
            container.shaderPackStore.scan()
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.zip]) { result in
            switch result {
            case .success(let url):
                let accessed = url.startAccessingSecurityScopedResource()
                do {
                    let target = Paths.shaderPacksRoot.appendingPathComponent(url.lastPathComponent)
                    try AtomicFile.write(try Data(contentsOf: url), to: target)
                    container.shaderPackStore.scan()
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

    private func detailLine(_ pack: ShaderPack) -> String {
        var parts: [String] = ["\(pack.fileSize / 1024) KB"]
        if let isDirectory = pack.isDirectory {
            parts.append(isDirectory ? "目录" : "zip")
        }
        if let profile = pack.profileName, !profile.isEmpty {
            parts.append("profile：\(profile)")
        }
        parts.append(pack.sourceTag.isEmpty ? "本地" : pack.sourceTag)
        return parts.joined(separator: " · ")
    }

    /// 重新扫描光影包目录并展示统计（失败明确反馈，不静默）。
    private func scanPacks() {
        switch container.shaderPackStore.scanDirectory() {
        case .failure(let error):
            scanSummary = ""
            feedback = "扫描失败：\(error.reason)"
            Logging.error("光影包目录扫描失败：\(error.reason)")
        case .success(let report):
            if report.emptyDirectory {
                scanSummary = "光影目录为空（\(report.rootPath)）：暂无可扫描的目录或 zip"
            } else {
                scanSummary = "已扫描 \(report.scannedCount) 项（目录 \(report.directoryCount) / zip \(report.zipCount)）：有效光影 \(report.validShaderCount)；新增 \(report.addedCount)，更新 \(report.updatedCount)，保留索引 \(report.keptCount)"
            }
            feedback = ""
            Logging.structured("光影包目录扫描完成", fields: [
                "scanned": "\(report.scannedCount)",
                "validShaders": "\(report.validShaderCount)",
                "keptIndex": "\(report.keptCount)"
            ])
        }
    }
}

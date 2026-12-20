import SwiftUI
import UniformTypeIdentifiers

/// 光影包管理（SH-01~SH-03）：扫描、启停、导入、删除、兼容提示。
struct ShaderPackListView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var showImporter = false
    @State private var feedback = ""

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
                            Text("\(pack.fileSize / 1024) KB")
                                .font(.caption)
                                .foregroundStyle(.secondary)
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
                Button("扫描光影目录") {
                    container.shaderPackStore.scan()
                    feedback = "扫描完成"
                }
                Button("导入光影 zip") { showImporter = true }
            }
            Section {
                Text("光影实际渲染依赖运行时（Batch E 之后）；此处仅管理文件与选择。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if !feedback.isEmpty {
                Section { Text(feedback).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("光影")
        .onAppear { container.shaderPackStore.scan() }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.zip]) { result in
            switch result {
            case .success(let url):
                let accessed = url.startAccessingSecurityScopedResource()
                do {
                    let target = Paths.shaderPacksRoot.appendingPathComponent(url.lastPathComponent)
                    try AtomicFile.write(try Data(contentsOf: url), to: target)
                    container.shaderPackStore.scan()
                    feedback = "已导入：\(url.lastPathComponent)"
                } catch {
                    feedback = "导入失败：\(error.localizedDescription)"
                }
                if accessed { url.stopAccessingSecurityScopedResource() }
            case .failure(let error):
                feedback = "选择失败：\(error.localizedDescription)"
            }
        }
    }
}

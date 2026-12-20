import SwiftUI

/// 沙盒文件浏览 + 隐藏目录（S-21/S-22）：浏览 Application Support/FCL-CE 目录树。
struct FileBrowserView: View {
    @State private var currentURL: URL = Paths.applicationSupportRoot
    @State private var entries: [URL] = []
    @State private var showHidden = false

    var body: some View {
        List {
            Section("当前目录") {
                Text(currentURL.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Section("条目（\(entries.count)）") {
                ForEach(entries, id: \.self) { url in
                    Button(action: { open(url) }) {
                        HStack {
                            Image(systemName: isDirectory(url) ? "folder" : "doc")
                            Text(url.lastPathComponent)
                                .font(.footnote)
                        }
                    }
                }
            }
            Section {
                Toggle("显示隐藏文件", isOn: $showHidden)
            }
        }
        .navigationTitle("文件浏览")
        .onAppear(perform: reload)
    }

    private func reload() {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: currentURL,
            includingPropertiesForKeys: [.isDirectoryKey]
        ) else {
            entries = []
            return
        }
        entries = files
            .filter { showHidden || !$0.lastPathComponent.hasPrefix(".") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func open(_ url: URL) {
        if isDirectory(url) {
            currentURL = url
            reload()
        }
    }

    private func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
    }
}

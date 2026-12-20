import SwiftUI

/// 版本安装器（V-03~V-06）：选版本 + 加载器 + 进度展示。
struct VersionInstallView: View {
    @EnvironmentObject private var container: AppContainer
    @Environment(\.presentationMode) private var presentationMode

    @State private var versionId = "1.20.1"
    @State private var loader: LauncherProfile.LoaderFlavor = .plain
    @State private var messages: [String] = []
    @State private var isInstalling = false

    private let installService = VersionInstallService()

    var body: some View {
        NavigationView {
            Form {
                Section("版本") {
                    TextField("版本号（如 1.20.1）", text: $versionId)
                        .textFieldStyle(.roundedBorder)
                }
                Section("加载器") {
                    Picker("加载器", selection: $loader) {
                        ForEach(LauncherProfile.LoaderFlavor.allCases, id: \.self) { flavor in
                            Text(flavor.displayName).tag(flavor)
                        }
                    }
                }
                Section {
                    Button(action: startInstall) {
                        if isInstalling {
                            ProgressView()
                        } else {
                            Text("开始安装")
                        }
                    }
                    .disabled(isInstalling || versionId.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if !messages.isEmpty {
                    Section("进度") {
                        ForEach(messages, id: \.self) { message in
                            Text(message).font(.footnote)
                        }
                    }
                }
                Section {
                    Text("安装会拉取公开清单与依赖库，经 SHA1 校验后原子落盘。运行时执行仍为「仅启动器模式」。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("安装版本")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { presentationMode.wrappedValue.dismiss() }
                }
            }
        }
    }

    private func startInstall() {
        isInstalling = true
        messages = ["开始安装 \(versionId)…"]
        let stream = AsyncStream<VersionInstallService.InstallProgress> { continuation in
            Task {
                let result = await installService.install(
                    manifestId: versionId.trimmingCharacters(in: .whitespaces),
                    loader: loader,
                    progress: continuation
                )
                await MainActor.run {
                    switch result {
                    case .success(let profile):
                        try? container.profileStore.save(profile)
                        messages.append("安装完成：\(profile.title)")
                    case .failure(let error):
                        messages.append("失败：\(error.reason)")
                    }
                    isInstalling = false
                }
            }
        }
        Task {
            for await progress in stream {
                await MainActor.run {
                    append(progress)
                }
            }
        }
    }

    private func append(_ progress: VersionInstallService.InstallProgress) {
        switch progress {
        case .fetchingManifest(let id): messages.append("拉取清单：\(id)")
        case .applyingLoader(let name): messages.append("应用加载器：\(name)")
        case .downloading(let id, let value): messages.append(String(format: "下载 %@：%.0f%%", id, value * 100))
        case .verified(let id): messages.append("校验通过：\(id)")
        case .registering(let id): messages.append("注册实例：\(id)")
        case .finished(let id): messages.append("完成：\(id)")
        case .failed(let id, let error): messages.append("失败 \(id)：\(error.reason)")
        }
    }
}

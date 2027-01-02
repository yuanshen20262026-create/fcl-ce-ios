import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 本地皮肤编辑（AUTH-07 / 主理人 Q-09 提前到 P0）：
/// 选本地 PNG → 落 `skins/<账户标识>.png` → 切 Steve / Alex → 实时预览 → 可重置。
/// 说明：只操作本机文件，不上传微软皮肤服务（远端皮肤见 P1）。
struct SkinEditorView: View {
    @EnvironmentObject private var container: AppContainer
    @Environment(\.presentationMode) private var presentationMode

    /// 目标账户（进入时传入）。
    let account: Account

    @State private var current: Account?
    @State private var model: String = "steve"
    @State private var previewImage: UIImage?
    @State private var hasLocalSkin: Bool = false
    @State private var feedback: String = ""
    @State private var feedbackIsError: Bool = false
    @State private var showImporter: Bool = false

    private var working: Account { current ?? account }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                headerCard
                previewCard
                modelSection
                fileSection
                if !feedback.isEmpty {
                    Text(feedback)
                        .font(.caption)
                        .foregroundStyle(feedbackIsError ? Color.orange : Color.secondary)
                }
            }
            .padding()
        }
        .navigationTitle("皮肤编辑")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { syncFromStore() }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.png]) { result in
            handleSelection(result)
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(working.playerName).font(.headline)
            Text("本地皮肤仅存本机 skins 目录，不上传；未选择时显示占位角色。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var previewCard: some View {
        SkinPreviewView(
            account: working,
            previewImage: previewImage,
            modelOverride: model
        )
        .frame(height: 280)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var modelSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("模型").font(.subheadline.bold())
            Picker("模型", selection: $model) {
                Text("Steve（宽臂）").tag("steve")
                Text("Alex（窄臂）").tag("alex")
            }
            .pickerStyle(.segmented)
            .onChange(of: model) { newValue in
                saveModel(newValue)
            }
            Text("模型会写入账户配置，并作为启动参数与预览一起使用。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var fileSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("皮肤文件").font(.subheadline.bold())
            HStack(spacing: 10) {
                Button {
                    showImporter = true
                } label: {
                    Label("选择本地 PNG", systemImage: "photo")
                }
                .buttonStyle(.borderedProminent)
                Button {
                    resetSkin()
                } label: {
                    Label("重置", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.bordered)
                .disabled(!hasLocalSkin)
            }
            Text(hasLocalSkin ? "当前已使用本地皮肤：\(working.skinFile ?? "本地文件")" : "当前无本地皮肤（预览为占位角色）")
                .font(.caption2)
                .foregroundStyle(hasLocalSkin ? Color.secondary : Color.orange)
            Text("建议使用 64×64（现代）或 64×32（旧版）的 Minecraft 皮肤 PNG。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 状态同步

    private func syncFromStore() {
        if let stored = container.accountStore.account(for: account.identifier) {
            current = stored
            model = stored.skinModel
        } else {
            current = account
            model = account.skinModel
        }
        previewImage = container.skinPreviewService.loadLocalSkin(for: account.identifier)
        hasLocalSkin = working.skinFile != nil || previewImage != nil
    }

    // MARK: - 操作

    private func handleSelection(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            if (error as NSError).code == NSUserCancelledError { return }
            setFeedback("选择失败：\(error.localizedDescription)", isError: true)
        case .success(let url):
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else {
                setFeedback("无法读取所选文件", isError: true)
                return
            }
            switch container.skinPreviewService.saveLocalSkin(data: data, for: account.identifier) {
            case .failure(let error):
                setFeedback(error.reason, isError: true)
            case .success(let fileName):
                previewImage = UIImage(data: data)
                hasLocalSkin = true
                // 按纹理尺寸/像素启发式建议模型，但用户可再手动切换覆盖。
                if let image = previewImage {
                    let detected = container.skinPreviewService.detectModel(from: image)
                    model = detected
                }
                var updated = working
                updated.skinFile = fileName
                updated.skinModel = model
                current = updated
                do {
                    try container.accountStore.upsert(updated)
                    setFeedback("皮肤已保存：\(fileName)（模型：\(model)）", isError: false)
                } catch {
                    setFeedback("皮肤已保存但账户写入失败：\(error.localizedDescription)", isError: true)
                }
            }
        }
    }

    private func saveModel(_ newValue: String) {
        var updated = working
        updated.skinModel = newValue
        current = updated
        do {
            try container.accountStore.upsert(updated)
            setFeedback("模型已切换为 \(newValue)", isError: false)
        } catch {
            setFeedback("模型保存失败：\(error.localizedDescription)", isError: true)
        }
    }

    private func resetSkin() {
        _ = container.skinPreviewService.deleteLocalSkin(for: account.identifier)
        previewImage = nil
        hasLocalSkin = false
        var updated = working
        updated.skinFile = nil
        current = updated
        do {
            try container.accountStore.upsert(updated)
            setFeedback("已重置为占位角色", isError: false)
        } catch {
            setFeedback("重置失败：\(error.localizedDescription)", isError: true)
        }
    }

    private func setFeedback(_ text: String, isError: Bool) {
        feedback = text
        feedbackIsError = isError
    }
}

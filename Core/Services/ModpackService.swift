import Foundation

/// 整合包安装 / 导出 / 更新指纹 / MultiMC 导入（P-03~P-06）。
final class ModpackService {
    static let shared = ModpackService()

    /// 安装整合包：解析清单 → 注册实例 → 登记索引（依赖下载交 DownloadService）。
    func install(manifestData: Data, displayName: String) -> Result<ModpackManifest, FclError> {
        do {
            var manifest = try ManifestParser.parseModpack(manifestData)
            if !displayName.isEmpty { manifest.displayName = displayName }
            let profile = LauncherProfile(
                identifier: UUID().uuidString,
                title: manifest.displayName,
                minecraftVersion: manifest.minecraftVersion.isEmpty ? "1.20.1" : manifest.minecraftVersion,
                loader: .forge,
                directoryName: UUID().uuidString,
                createdAt: Date(),
                remark: "整合包：\(manifest.displayName)"
            )
            try VersionRepository.shared.register(profile: profile)
            manifest.installedProfileIdentifier = profile.identifier
            return .success(manifest)
        } catch let error as FclError {
            return .failure(error)
        } catch {
            return .failure(FclError.make("MODPACK_INSTALL_FAILED", "整合包安装失败", underlying: error))
        }
    }

    /// 导出整合包清单为可分享 JSON（P-04）。
    func export(manifest: ModpackManifest, mods: [ModInfo]) -> Result<URL, FclError> {
        let payload: [String: Any] = [
            "name": manifest.displayName,
            "minecraftVersion": manifest.minecraftVersion,
            "manifestType": manifest.format.rawValue,
            "modLoaders": [["id": manifest.loaderLabel]],
            "files": mods.map { ["identifier": $0.identifier, "version": $0.versionLabel] },
            "fingerprint": manifest.fingerprint
        ]
        guard JSONSerialization.isValidJSONObject(payload),
              let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted]) else {
            return .failure(FclError.make("MODPACK_EXPORT_FAILED", "整合包清单序列化失败"))
        }
        let target = Paths.modpacksRoot.appendingPathComponent("\(manifest.displayName).json")
        do {
            try AtomicFile.write(data, to: target)
            return .success(target)
        } catch {
            return .failure(FclError.make("MODPACK_EXPORT_FAILED", "整合包导出落盘失败", underlying: error))
        }
    }

    /// 计算清单指纹（P-05）。
    func fingerprint(of manifestData: Data) -> String {
        Hashing.sha1Hex(of: manifestData)
    }

    /// 指纹变化时提示确认更新（P-05）。
    func hasUpdate(manifest: ModpackManifest, newFingerprint: String) -> Bool {
        !manifest.fingerprint.isEmpty && manifest.fingerprint != newFingerprint
    }

    /// MultiMC 格式导入（P-06）。
    func importMultiMC(from url: URL) -> Result<ModpackManifest, FclError> {
        guard let data = try? Data(contentsOf: url) else {
            return .failure(FclError.make("MULTIMC_READ_FAILED", "无法读取 MultiMC 整合包"))
        }
        var manifest = (try? ManifestParser.parseModpack(data)) ?? ModpackManifest(
            identifier: UUID().uuidString,
            displayName: url.deletingPathExtension().lastPathComponent
        )
        manifest.format = .multiMC
        manifest.sourceLocation = url.path
        return .success(manifest)
    }
}

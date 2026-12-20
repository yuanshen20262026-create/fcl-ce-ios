import Foundation

/// 版本清单与模组元数据解析器（Batch B：新增 libraryEntries / 整合包清单解析）。
enum ManifestParser {
    private struct VersionDraft: Decodable {
        let id: String
        let type: String?
        let time: String?
        let libraries: [LibraryDraft]?
        let mainClass: String?
        let assetIndex: AssetIndexDraft?
        let inheritsFrom: String?
        let downloads: DownloadsDraft?
    }

    private struct LibraryDraft: Decodable {
        let name: String?
        let downloads: LibraryDownloadsDraft?
    }

    private struct LibraryDownloadsDraft: Decodable {
        let artifact: ArtifactDraft?
    }

    private struct ArtifactDraft: Decodable {
        let path: String?
        let url: String?
        let sha1: String?
        let size: Int64?
    }

    private struct AssetIndexDraft: Decodable {
        let id: String?
        let url: String?
    }

    private struct DownloadsDraft: Decodable {
        let client: ArtifactDraft?
    }

    static func parseVersion(_ data: Data) throws -> GameVersionMeta {
        let draft: VersionDraft
        do {
            draft = try JSONDecoder().decode(VersionDraft.self, from: data)
        } catch {
            throw FclError.make("MANIFEST_BAD_JSON", "版本清单不是合法 JSON", underlying: error)
        }
        let entries: [LibraryEntry] = (draft.libraries ?? []).compactMap { lib in
            guard let name = lib.name, !name.isEmpty else { return nil }
            let artifact = lib.downloads?.artifact
            return LibraryEntry(
                coordinate: name,
                relativePath: artifact?.path ?? coordinateToPath(name),
                downloadURL: artifact?.url,
                sha1: artifact?.sha1,
                size: artifact?.size
            )
        }
        return GameVersionMeta(
            identifier: draft.id,
            releaseChannel: draft.type ?? "release",
            publishedAt: parseDate(draft.time) ?? Date(),
            libraryKeys: entries.map { $0.coordinate },
            entryClassName: draft.mainClass ?? "",
            assetIndexId: draft.assetIndex?.id ?? "",
            parentVersionId: draft.inheritsFrom,
            jarChecksum: draft.downloads?.client?.sha1,
            libraryEntries: entries,
            assetIndexUrl: draft.assetIndex?.url,
            clientDownloadURL: draft.downloads?.client?.url
        )
    }

    static func parseModMetadata(_ data: Data) throws -> ModInfo {
        struct Draft: Decodable {
            let id: String?
            let name: String?
            let version: String?
            let gameVersion: String?
            let depends: [String]?
            let conflicts: [String]?
        }
        let decoded: Draft
        do {
            decoded = try JSONDecoder().decode(Draft.self, from: data)
        } catch {
            throw FclError.make("MOD_META_BAD_JSON", "模组元数据解析失败", underlying: error)
        }
        return ModInfo(
            identifier: decoded.id ?? UUID().uuidString,
            fileName: "\(decoded.id ?? "mod").jar",
            displayName: decoded.name ?? "未命名模组",
            versionLabel: decoded.version ?? "未知",
            targetMinecraft: decoded.gameVersion ?? "未知",
            loader: .plain,
            requiredBy: decoded.depends ?? [],
            conflictingWith: decoded.conflicts ?? [],
            isActive: true
        )
    }

    /// 解析整合包清单（P-01/P-02），支持 CF / Modrinth / MultiMC 三种公开字段布局。
    static func parseModpack(_ data: Data) throws -> ModpackManifest {
        struct Draft: Decodable {
            let name: String?
            let minecraftVersion: String?
            let modLoaders: [LoaderDraft]?
            let files: [FileDraft]?
            let manifestType: String?
        }
        struct LoaderDraft: Decodable { let id: String? }
        struct FileDraft: Decodable { let projectID: Int?; let fileID: Int? }
        let decoded: Draft
        do {
            decoded = try JSONDecoder().decode(Draft.self, from: data)
        } catch {
            throw FclError.make("MODPACK_BAD_JSON", "整合包清单解析失败", underlying: error)
        }
        let loaderRaw = decoded.modLoaders?.first?.id ?? ""
        let format: ModpackFormat = (decoded.manifestType ?? "").lowercased().contains("multimc")
            ? .multiMC
            : (loaderRaw.isEmpty ? .unknown : .curseForge)
        return ModpackManifest(
            identifier: UUID().uuidString,
            displayName: decoded.name ?? "未命名整合包",
            format: format,
            minecraftVersion: decoded.minecraftVersion ?? "未知",
            loaderLabel: loaderRaw,
            fileCount: decoded.files?.count ?? 0
        )
    }

    private static func coordinateToPath(_ coordinate: String) -> String {
        let parts = coordinate.split(separator: ":", maxSplits: 2).map(String.init)
        guard parts.count >= 2 else { return coordinate }
        let group = parts[0].replacingOccurrences(of: ".", with: "/")
        let artifact = parts[1]
        let version = parts.count > 2 ? parts[2] : "unknown"
        return "\(group)/\(artifact)/\(version)/\(artifact)-\(version).jar"
    }

    private static func parseDate(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
    }
}

import Foundation

/// 版本清单与模组元数据解析器（自研，字段语义参考公开格式）。
enum ManifestParser {
    private struct VersionDraft: Decodable {
        let id: String
        let type: String?
        let time: String?
        let libraries: [LibraryDraft]?
        let mainClass: String?
        let assetIndex: AssetIndexDraft?
        let inheritsFrom: String?
    }

    private struct LibraryDraft: Decodable {
        let name: String?
    }

    private struct AssetIndexDraft: Decodable {
        let id: String?
    }

    static func parseVersion(_ data: Data) throws -> GameVersionMeta {
        let draft: VersionDraft
        do {
            draft = try JSONDecoder().decode(VersionDraft.self, from: data)
        } catch {
            throw FclError.make("MANIFEST_BAD_JSON", "版本清单不是合法 JSON", underlying: error)
        }
        return GameVersionMeta(
            identifier: draft.id,
            releaseChannel: draft.type ?? "release",
            publishedAt: parseDate(draft.time) ?? Date(),
            libraryKeys: draft.libraries?.compactMap { $0.name }.filter { !$0.isEmpty } ?? [],
            entryClassName: draft.mainClass ?? "",
            assetIndexId: draft.assetIndex?.id ?? "",
            parentVersionId: draft.inheritsFrom,
            jarChecksum: nil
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

    private static func parseDate(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
    }
}

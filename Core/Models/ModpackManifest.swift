import Foundation

/// 整合包格式标签（独立设计）。
enum ModpackFormat: String, Codable, CaseIterable, Hashable {
    case curseForge
    case modrinth
    case multiMC
    case unknown
}

/// 整合包清单与指纹（P-01~P-06）。
struct ModpackManifest: Codable, Identifiable, Hashable {
    var identifier: String
    var displayName: String
    var format: ModpackFormat = .unknown
    var minecraftVersion: String = ""
    var loaderLabel: String = ""
    var fileCount: Int = 0
    var fingerprint: String = ""
    var installedProfileIdentifier: String? = nil
    var sourceLocation: String = ""

    var id: String { identifier }
}

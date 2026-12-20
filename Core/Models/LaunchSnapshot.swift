import Foundation

/// 稳定配置快照（L-08/M-08 还原点）。
struct LaunchSnapshot: Codable, Identifiable, Hashable {
    var identifier: String
    var profileIdentifier: String
    var capturedAt: Date = Date()
    var configurationBlob: Data = Data()
    var rendererTag: String = ""
    var note: String = ""

    var id: String { identifier }
}

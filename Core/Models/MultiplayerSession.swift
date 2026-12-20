import Foundation

/// 联机会话模式（独立设计）。
enum SessionMode: String, Codable, CaseIterable, Hashable {
    case lan
    case relay
}

/// 联机会话状态。
enum SessionState: String, Codable, CaseIterable, Hashable {
    case idle
    case hosting
    case joined
    case failed
}

/// 联机会话（N-02/N-05/N-10）。
struct MultiplayerSession: Codable, Identifiable, Hashable {
    var identifier: String
    var mode: SessionMode = .lan
    var serverAddress: String = ""
    var accountIdentifier: String? = nil
    var state: SessionState = .idle
    var createdAt: Date = Date()
    var note: String = ""

    var id: String { identifier }
}

import Foundation

/// 诊断规则类别（独立设计）。
enum RuleCategory: String, Codable, CaseIterable, Hashable {
    case crash
    case world
    case multiplayer
    case renderer
}

/// 诊断规则（L-06/W-07/N-06/SH-05）。
struct DiagnosisRule: Codable, Identifiable, Hashable {
    var identifier: String
    var pattern: String
    var conclusion: String
    var remedy: String
    var category: RuleCategory = .crash

    var id: String { identifier }
}

import Foundation
import os.log

/// 启动器日志：分为启动器自身与游戏两路，均落盘到 Logs 目录。
/// Batch A：增加结构化字段与脱敏钩子（凭据不落盘）。
enum Logging {
    private static let launcherLogger = OSLog(subsystem: "com.fclce.ios", category: "launcher")
    private static let gameLogger = OSLog(subsystem: "com.fclce.ios", category: "game")

    enum Channel: String {
        case launcher
        case game
    }

    static func note(
        _ message: String,
        channel: Channel = .launcher,
        file: String = #fileID,
        line: Int = #line
    ) {
        let fileName = (file as NSString).lastPathComponent
        let safe = Redaction.sanitize(message)
        let text = "[\(timestamp())] [\(channel.rawValue)] \(safe) (\(fileName):\(line))"
        let log = channel == .launcher ? launcherLogger : gameLogger
        os_log("%{public}@", log: log, type: .info, text)
        appendToDisk(text, channel: channel)
    }

    static func error(_ message: String, channel: Channel = .launcher) {
        note("ERROR \(message)", channel: channel)
    }

    /// 结构化日志：附加一组键值字段（值同样经过脱敏）。
    static func structured(
        _ message: String,
        fields: [String: String],
        channel: Channel = .launcher
    ) {
        let rendered = fields.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
        note("\(message) {\(rendered)}", channel: channel)
    }

    private static func timestamp() -> String {
        ISO8601DateFormatter().string(from: Date())
    }

    private static func appendToDisk(_ line: String, channel: Channel) {
        let fileName = channel == .launcher ? "launcher.log" : "game.log"
        let url = Paths.logsRoot.appendingPathComponent(fileName)
        guard let payload = (line + "\n").data(using: .utf8) else { return }
        try? AtomicFile.append(payload, to: url)
    }
}

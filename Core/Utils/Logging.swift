import Foundation
import os.log

/// 启动器日志：分为启动器自身与游戏两路，均落盘到 Logs 目录。
/// T04 接入游戏运行时后，游戏日志由 DiagnosticsService 统一转发到 game 通道。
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
        let text = "[\(timestamp())] [\(channel.rawValue)] \(message) (\(fileName):\(line))"
        let log = channel == .launcher ? launcherLogger : gameLogger
        os_log("%{public}@", log: log, type: .info, text)
        appendToDisk(text, channel: channel)
    }

    static func error(_ message: String, channel: Channel = .launcher) {
        note("ERROR \(message)", channel: channel)
    }

    private static func timestamp() -> String {
        ISO8601DateFormatter().string(from: Date())
    }

    private static func appendToDisk(_ line: String, channel: Channel) {
        let fileName = channel == .launcher ? "launcher.log" : "game.log"
        let url = Paths.logsRoot.appendingPathComponent(fileName)
        var existing = ""
        if let data = AtomicFile.readIfExists(from: url) {
            existing = String(data: data, encoding: .utf8) ?? ""
        }
        let updated = existing + line + "\n"
        try? AtomicFile.write(Data(updated.utf8), to: url)
    }
}

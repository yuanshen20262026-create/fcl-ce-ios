import Foundation

/// 红石公网地址解析 + 失败人话化诊断（纯函数，无网络/无 IO）。
/// 对齐安卓 `HongshiRelay.parseEndpoint / isLocal` 与 `HongshiKernel.diagnoseFailure`（N-05/N-06）。
enum HongshiDiagnostics {
    /// 去掉 ANSI 颜色转义（对齐安卓 `replaceAll("\u001B\\[[;\d]*m", "")`）。
    static func stripANSI(_ line: String) -> String {
        guard line.contains("\u{001B}") else { return line }
        return line.replacingOccurrences(
            of: "\u{001B}\\[[;\\d]*m",
            with: "",
            options: [.regularExpression]
        )
    }

    /// 匹配 `IPv4:端口` 或 `域名:端口`（与安卓 `ENDPOINT_PATTERN` 同源）。
    private static let endpointPattern =
        "(?:(?:\\d{1,3}\\.){3}\\d{1,3}|[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?(?:\\.[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?)+):\\d{1,5}"

    /// 从一行日志里提取公网地址（先剥 ANSI，允许前后有中文/标点/scheme）；
    /// 跳过回环与内网地址、跳过端口等于本地游戏端口的匹配；找不到返回 nil。
    static func parseEndpoint(line: String, gamePort: Int) -> String? {
        let clean = stripANSI(line)
        guard let regex = try? NSRegularExpression(pattern: endpointPattern, options: []) else { return nil }
        let range = NSRange(clean.startIndex..., in: clean)
        for match in regex.matches(in: clean, options: [], range: range) {
            guard let swiftRange = Range(match.range, in: clean) else { continue }
            let candidate = String(clean[swiftRange])
            guard let colon = candidate.lastIndex(of: ":") else { continue }
            let host = String(candidate[..<colon])
            guard let port = Int(candidate[candidate.index(after: colon)...]) else { continue }
            if port == gamePort { continue }
            if isLocal(host) { continue }
            return candidate
        }
        return nil
    }

    /// 是否为本地/内网地址（对齐安卓 `isLocal`：localhost / 127.* / 10.* / 192.168.* /
    /// 169.254.* / 172.16–31.* / 0.0.0.0 / ::1）。
    static func isLocal(_ host: String) -> Bool {
        let h = host.lowercased()
        if h == "localhost" || h == "127.0.0.1" || h == "0.0.0.0" || h == "[::1]" || h == "::1" {
            return true
        }
        if h.hasPrefix("127.") || h.hasPrefix("10.") || h.hasPrefix("192.168.") || h.hasPrefix("169.254.") {
            return true
        }
        if h.hasPrefix("172.") {
            let parts = h.split(separator: ".")
            if parts.count >= 2, let second = Int(parts[1]), (16...31).contains(second) {
                return true
            }
        }
        return false
    }

    /// 把内核失败日志归类成人话提示（对齐安卓 `diagnoseFailure`：7 条规则 + 首行截断 80 字 + 空日志兜底）。
    static func diagnoseFailure(log: String) -> String {
        let trimmed = log.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "隧道连接失败：内核无输出，请检查节点地址或更换节点后重试"
        }
        let lower = log.lowercased()
        // v0.3.3.1 主机侧隧道协议失败人话化（先于通用 7 条规则，避免 "refused" 等误归类）。
        if lower.contains("create_tunnel rejected") {
            return "中继服务器拒绝创建隧道（create_tunnel rejected）：可能是节点/中继限制或服务异常，请更换节点后重试"
        }
        if lower.contains("malformed create_tunnel response") {
            return "中继服务器返回的建隧道响应不完整或格式异常（malformed create_tunnel response），请更换节点或稍后重试"
        }
        if lower.contains("relay refused the data pipe") {
            return "中继服务器拒绝建立数据通道（relay refused the data pipe），请稍后重试或更换节点"
        }
        if lower.contains("data handshake failed") {
            return "数据通道握手失败（data handshake failed）：中继可能已断开该连接，请重试"
        }
        if lower.contains("control connection closed") {
            return "与中继服务器的控制连接已断开（control connection closed），隧道已停止，请检查网络后重试"
        }
        if lower.contains("connection refused") || lower.contains("refused") {
            return "节点拒绝连接（端口未开放或服务未启动），请更换节点或稍后重试"
        }
        if lower.contains("timeout") || lower.contains("timed out") || lower.contains("i/o timeout") {
            return "连接节点超时，可能是网络不通或节点负载过高，请更换节点重试"
        }
        if lower.contains("no such host") || lower.contains("dns") || lower.contains("resolve") {
            return "无法解析节点域名，请检查网络 DNS 或改用 IP / 自定义节点"
        }
        if lower.contains("permission") || lower.contains("permission denied") {
            return "内核执行权限不足，请重启启动器后重试"
        }
        if lower.contains("address already in use") || lower.contains("bind") {
            return "本地端口被占用，请关闭其他联机程序或改用其他游戏端口"
        }
        if lower.contains("unauthorized") || lower.contains("auth") || lower.contains("token") {
            return "节点鉴权失败，该节点可能已失效，请更换官方或自定义节点"
        }
        // 兜底：只保留精简首行（≤80 字），避免整段堆栈塞进状态栏。
        var firstLine = trimmed.components(separatedBy: .newlines).first ?? trimmed
        firstLine = firstLine.trimmingCharacters(in: .whitespaces)
        if firstLine.count > 80 {
            firstLine = String(firstLine.prefix(80)) + "…"
        }
        return "隧道连接失败：\(firstLine)"
    }
}

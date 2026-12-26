import Foundation

/// 红石中继主机侧线协议（纯 Foundation，原创实现，不依赖 Network / SwiftUI / Combine）。
///
/// 协议事实（经本地模拟中继逐帧实测确认）：
/// - 控制连接：TCP 到 `relayHost:8080`，每条消息 = UTF-8 JSON + 单字节 `0x00` 终止（流式，可能粘包/拆包）；
/// - 建隧道：发送 `{"event":"create_tunnel","mode":"frp:tcp"}`，响应 JSON 形如
///   `{"state":200,"port":25599,"uuid":"..."}`（`state` 为整数，`state != 200` 视为拒绝）；
/// - 控制事件：`heartbeat`（忽略）、`new_joiner`（新玩家连上公网端口，需建数据管道）；
/// - 数据连接：TCP 到 `relayHost:8000`，先发一行 ASCII `"<隧道 uuid> <join_id>\n"`，
///   应答行去 `\r\n` 后为 `"200"` 表示管道建立成功；
/// - 数据管道建立后先读 joiner 首段数据：HTTP/HTTPS 扫描探测直接丢弃，否则连本机游戏端口转发。
enum HongshiWireError: Error, Equatable, CustomStringConvertible {
    case invalidJSON
    case missingField(String)
    case invalidField(String)
    case notUTF8

    var description: String {
        switch self {
        case .invalidJSON:
            return "invalid JSON"
        case .missingField(let field):
            return "missing field \(field)"
        case .invalidField(let field):
            return "invalid field \(field)"
        case .notUTF8:
            return "invalid UTF-8"
        }
    }
}

/// `create_tunnel` 响应解析结果。
/// - `state == 200` 时 `port` / `uuid` 必然存在且合法；
/// - `state != 200` 时 `port` / `uuid` 为 nil，`errorMessage` 若服务端提供则保留，供日志/诊断使用。
struct HongshiTunnelResponse: Equatable {
    let state: Int
    let port: Int?
    let uuid: String?
    let errorMessage: String?

    var isAccepted: Bool {
        state == 200 && port != nil && uuid != nil
    }
}

/// 建隧道成功后控制连接上可能下发的事件。
enum HongshiControlEvent: Equatable {
    case newJoiner(joinId: String, address: String?)
    case heartbeat
    case unknown(event: String?)
}

enum HongshiWireProtocol {
    /// 控制端口（建隧道/事件下发）默认值。
    static let defaultControlPort = 8080
    /// 数据端口（每个 joiner 一条数据连接）默认值。
    static let defaultDataPort = 8000
    /// 节点测速探测端口（仅测速，不用于建隧道）。
    static let probePort = 4396
    /// 帧终止符。
    static let frameDelimiter: UInt8 = 0x00

    // MARK: - 编码

    /// 控制消息编码：UTF-8 JSON + 单字节 `0x00`。
    static func encodeControlMessage(_ json: String) -> Data {
        var data = Data(json.utf8)
        data.append(frameDelimiter)
        return data
    }

    /// 数据连接握手行：`"<隧道 uuid> <join_id>\n"`。
    static func dataHandshake(uuid: String, joinId: String) -> Data {
        Data("\(uuid) \(joinId)\n".utf8)
    }

    /// 解析数据管道应答行（去掉 `\r\n` 后必须严格等于 `"200"`）。
    static func parsePipeReply(line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: CharacterSet(charactersIn: "\r\n"))
        return trimmed == "200"
    }

    // MARK: - 解析

    /// 解析 `create_tunnel` 响应帧（不含终止符）。
    static func parseTunnelResponse(_ frame: Data) -> Result<HongshiTunnelResponse, HongshiWireError> {
        guard let object = try? JSONSerialization.jsonObject(with: frame, options: []),
              let dict = object as? [String: Any] else {
            return .failure(.invalidJSON)
        }
        guard let stateValue = dict["state"] else {
            return .failure(.missingField("state"))
        }
        guard let stateNumber = stateValue as? NSNumber else {
            return .failure(.invalidField("state"))
        }
        let state = stateNumber.intValue
        if state != 200 {
            let message = (dict["error"] as? String) ?? (dict["message"] as? String)
            return .success(HongshiTunnelResponse(state: state, port: nil, uuid: nil, errorMessage: message))
        }
        guard let portValue = dict["port"] else {
            return .failure(.missingField("port"))
        }
        guard let portNumber = portValue as? NSNumber else {
            return .failure(.invalidField("port"))
        }
        let port = portNumber.intValue
        guard (1...65535).contains(port) else {
            return .failure(.invalidField("port"))
        }
        guard let uuidValue = dict["uuid"] else {
            return .failure(.missingField("uuid"))
        }
        guard let uuid = uuidValue as? String,
              !uuid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(.invalidField("uuid"))
        }
        return .success(HongshiTunnelResponse(state: state, port: port, uuid: uuid, errorMessage: nil))
    }

    /// 解析控制事件帧（不含终止符）；未知或残缺事件返回 `.unknown`，由调用方记日志忽略。
    static func parseControlEvent(_ frame: Data) -> HongshiControlEvent {
        guard let object = try? JSONSerialization.jsonObject(with: frame, options: []),
              let dict = object as? [String: Any],
              let event = dict["event"] as? String else {
            return .unknown(event: nil)
        }
        switch event {
        case "new_joiner":
            guard let joinId = dict["join_id"] as? String, !joinId.isEmpty else {
                return .unknown(event: event)
            }
            let address = dict["address"] as? String
            return .newJoiner(joinId: joinId, address: address)
        case "heartbeat":
            return .heartbeat
        default:
            return .unknown(event: event)
        }
    }

    // MARK: - 首包扫描探测识别

    private static let probePrefixes: [Data] = [
        "GET ", "POST ", "HEAD ", "PUT ", "DELETE ", "OPTIONS ", "CONNECT ",
        "TRACE ", "PATCH ", "HTTP/", "PRI * HTTP/2.0"
    ].map { Data($0.utf8) }

    /// joiner 首段数据是否像 HTTP/HTTPS 扫描探测（HTTP 方法/协议前缀或 TLS ClientHello `0x16 0x03`）。
    /// 不含 `0x00` 判断，正常游戏首包即使含 `0x00` 也不会误判。
    static func looksLikeScanProbe(_ data: Data) -> Bool {
        guard !data.isEmpty else { return false }
        for prefix in probePrefixes where data.starts(with: prefix) {
            return true
        }
        if data.count >= 2 {
            let first = data[data.startIndex]
            let second = data[data.index(after: data.startIndex)]
            if first == 0x16 && second == 0x03 {
                return true
            }
        }
        return false
    }

    // MARK: - 日志格式

    /// 建隧道成功后的统一日志行（含公网地址与隧道 uuid）。
    static func formatTunnelCreatedLog(endpoint: String, port: Int, uuid: String) -> String {
        "红石隧道已建立：公网地址 \(endpoint):\(port)（uuid \(uuid)）"
    }
}

/// 流式帧分帧器：按单字节 `0x00` 切帧，处理粘包/拆包，跳过连续空帧。
struct HongshiFrameParser {
    private var buffer = Data()

    /// 追加新收到的字节，返回本次切出的完整帧（不含终止符）。
    mutating func append(_ data: Data) -> [Data] {
        buffer.append(data)
        var frames: [Data] = []
        while let delimiter = buffer.firstIndex(of: HongshiWireProtocol.frameDelimiter) {
            let frame = Data(buffer[buffer.startIndex..<delimiter])
            buffer.removeSubrange(buffer.startIndex...delimiter)
            if !frame.isEmpty {
                frames.append(frame)
            }
        }
        return frames
    }

    /// 清空内部缓冲。
    mutating func reset() {
        buffer.removeAll()
    }

    /// 当前未成帧字节数（测试/诊断用）。
    var bufferedByteCount: Int {
        buffer.count
    }
}

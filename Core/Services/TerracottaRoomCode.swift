import Foundation

/// iOS 特供陶瓦兼容模式邀请码（纯 Foundation，自带 CRC32，不使用 GzipCodec）。
///
/// 格式：`FCLI1-<base64url(无填充) 的 "host:port" UTF-8>-<4 位大写十六进制校验>`
/// 校验 = `CRC32("FCLI1-" + payload)` 取低 16 位（`%04X`）；其中 payload 为 base64url(无填充) 的 `"host:port"`，前缀 `FCLI1-` 参与校验。
/// 注意：这是 FCL-CE iOS 特供房间码（红石中继承载），**不是**官方 Terracotta / EasyTier 邀请码，
/// 官方陶瓦网络与本格式不互通。
enum TerracottaCodeError: Error, Equatable {
    case empty
    case invalidFormat
    case checksumMismatch
    case unsupportedOfficialCode
    case invalidAddress

    /// 人话错误说明（UI 与日志共用）。
    var message: String {
        switch self {
        case .empty:
            return "请输入邀请码"
        case .invalidFormat:
            return "邀请码格式不合法：应为 iOS 特供邀请码（FCLI1-…）或直接粘贴 主机:端口"
        case .checksumMismatch:
            return "邀请码校验失败（可能复制不完整或被修改），请向房主重新获取"
        case .unsupportedOfficialCode:
            return "这是官方陶瓦邀请码，iOS 特供版无法接入，请房主改用 iOS 特供邀请码"
        case .invalidAddress:
            return "邀请码内的地址不合法（需为 主机:端口，端口 1~65535）"
        }
    }
}

enum TerracottaRoomCode {
    static let prefix = "FCLI1-"
    static let maxLength = 512

    // MARK: - CRC32（标准反射多项式 0xEDB88320）

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                if crc & 1 == 1 {
                    crc = (crc >> 1) ^ 0xEDB88320
                } else {
                    crc >>= 1
                }
            }
        }
        return crc ^ 0xFFFFFFFF
    }

    /// 计算 payload 对应的 4 位大写十六进制校验（低 16 位）。
    static func checksum(payload: String) -> String {
        let value = crc32(Data((prefix + payload).utf8)) & 0xFFFF
        return String(format: "%04X", value)
    }

    // MARK: - 地址拆分与校验

    /// 拆分 `host:port`：host 非空、不含空白/控制字符/冒号/斜杠；端口为 1...65535 的整数。
    static func splitEndpoint(_ raw: String) -> (host: String, port: Int)? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 255 else { return nil }
        guard let colon = text.lastIndex(of: ":") else { return nil }
        let host = String(text[..<colon])
        let portText = String(text[text.index(after: colon)...])
        guard !host.isEmpty, !host.contains(":"), !host.contains("/") else { return nil }
        guard !host.contains(where: { $0.isWhitespace || $0.isNewline }) else { return nil }
        guard !portText.isEmpty, portText.allSatisfy({ $0.isNumber }), let port = Int(portText) else { return nil }
        guard (1...65535).contains(port) else { return nil }
        return (host, port)
    }

    // MARK: - 编码 / 解码

    /// 编码 `host:port` 为 iOS 特供邀请码；地址非法返回 nil。
    static func encode(endpoint: String) -> String? {
        let trimmed = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = splitEndpoint(trimmed) else { return nil }
        let normalized = "\(parts.host):\(parts.port)"
        let payload = base64URLEncode(Data(normalized.utf8))
        guard !payload.isEmpty else { return nil }
        return "\(prefix)\(payload)-\(checksum(payload: payload))"
    }

    /// 解码邀请码：支持 `FCLI1-...` 与直接粘贴 `host:port`；返回规范化的 `host:port`。
    static func decode(_ raw: String) -> Result<String, TerracottaCodeError> {
        let trimmed = sanitize(raw)
        guard !trimmed.isEmpty else { return .failure(.empty) }
        guard trimmed.count <= maxLength else { return .failure(.invalidFormat) }

        if trimmed.uppercased().hasPrefix(prefix) {
            let rest = String(trimmed.dropFirst(prefix.count))
            guard let lastDash = rest.lastIndex(of: "-") else {
                return .failure(.invalidFormat)
            }
            let payload = String(rest[..<lastDash])
            let checkPart = String(rest[rest.index(after: lastDash)...])
            guard !payload.isEmpty,
                  payload.allSatisfy({ isBase64URLCharacter($0) }) else {
                return .failure(.invalidFormat)
            }
            guard checkPart.count == 4, checkPart.allSatisfy({ $0.isHexDigit }) else {
                return .failure(.invalidFormat)
            }
            let expected = checksum(payload: payload)
            guard checkPart.uppercased() == expected else {
                return .failure(.checksumMismatch)
            }
            guard let payloadData = base64URLDecode(payload),
                  let endpoint = String(data: payloadData, encoding: .utf8),
                  let parts = splitEndpoint(endpoint) else {
                return .failure(.invalidAddress)
            }
            return .success("\(parts.host):\(parts.port)")
        }

        // 含 `/` 的邀请码（如官方陶瓦 `U/...`、PCL2CE 等）明确提示不互通。
        if trimmed.contains("/") {
            return .failure(.unsupportedOfficialCode)
        }

        if let parts = splitEndpoint(trimmed) {
            return .success("\(parts.host):\(parts.port)")
        }

        // 形如 `FCLI1` 开头但结构残缺，仍归为格式非法。
        if trimmed.uppercased().hasPrefix("FCLI") {
            return .failure(.invalidFormat)
        }
        return .failure(.invalidFormat)
    }

    /// 去除首尾空白与换行。
    static func sanitize(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - base64url

    private static func isBase64URLCharacter(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber || character == "-" || character == "_")
    }

    static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func base64URLDecode(_ text: String) -> Data? {
        var base64 = text
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder == 1 { return nil }
        if remainder > 0 {
            base64 += String(repeating: "=", count: 4 - remainder)
        }
        return Data(base64Encoded: base64)
    }
}

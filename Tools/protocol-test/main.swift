import Foundation

// FCL-CE iOS 协议回环自测（CI 用，不进入 App target）：
// 1) HongshiWireProtocol / TerracottaRoomCode 纯函数断言；
// 2) 用 HongshiTunnelEngine 对本地模拟中继（mock_relay.py）做真实端到端测试。
//
// 编译：swiftc -O -o build/protocol-test \
//   Core/Services/HongshiWireProtocol.swift \
//   Core/Services/HongshiTunnelEngine.swift \
//   Core/Services/TerracottaRoomCode.swift \
//   Core/Models/VersionCatalog.swift \
//   Core/Services/AuthProtocol.swift \
//   Core/Models/ShellModels.swift \
//   Tools/protocol-test/parity-selftest.swift \
//   Tools/protocol-test/main.swift
// 运行：./build/protocol-test Tools/protocol-test/mock_relay.py

var failures = 0
var checks = 0

func expect(_ name: String, _ condition: Bool, _ detail: String = "") {
    checks += 1
    if condition {
        print("PASS  \(name)\(detail.isEmpty ? "" : " — \(detail)")")
    } else {
        failures += 1
        print("FAIL  \(name)\(detail.isEmpty ? "" : " — \(detail)")")
    }
}

func readJSONObject(_ path: String) -> [String: Any]? {
    guard let data = FileManager.default.contents(atPath: path),
          let object = try? JSONSerialization.jsonObject(with: data, options: []),
          let dict = object as? [String: Any] else { return nil }
    return dict
}

func intValue(_ any: Any?) -> Int? {
    if let number = any as? NSNumber { return number.intValue }
    if let value = any as? Int { return value }
    return nil
}

func waitUntil(_ timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        Thread.sleep(forTimeInterval: 0.05)
    }
    return condition()
}

func decodedAddress(_ raw: String) -> String? {
    if case .success(let address) = TerracottaRoomCode.decode(raw) { return address }
    return nil
}

func decodeError(_ raw: String) -> TerracottaCodeError? {
    if case .failure(let error) = TerracottaRoomCode.decode(raw) { return error }
    return nil
}

// MARK: - 1. 红石线协议纯函数断言

let controlJSON = "{\"event\":\"create_tunnel\",\"mode\":\"frp:tcp\"}"
let controlFrame = HongshiWireProtocol.encodeControlMessage(controlJSON)
expect(
    "控制帧编码：UTF-8 JSON + 0x00 终止符",
    controlFrame.last == 0x00
        && String(data: Data(controlFrame.dropLast()), encoding: .utf8) == controlJSON,
    "\(controlFrame.count) 字节"
)

let frameA = HongshiWireProtocol.encodeControlMessage("{\"event\":\"heartbeat\"}")
let frameB = HongshiWireProtocol.encodeControlMessage("{\"event\":\"new_joiner\"}")
var stickyParser = HongshiFrameParser()
let stickyFrames = stickyParser.append(frameA + frameB)
expect(
    "分帧器：粘包两帧拆分且无残留",
    stickyFrames.count == 2
        && stickyFrames[0] == Data(frameA.dropLast())
        && stickyFrames[1] == Data(frameB.dropLast())
        && stickyParser.bufferedByteCount == 0,
    "\(stickyFrames.count) 帧"
)
var splitParser = HongshiFrameParser()
let splitPart1 = splitParser.append(Data(frameA.prefix(4)))
let splitPart2 = splitParser.append(Data(frameA.dropFirst(4)) + frameB + Data([0x00]))
expect(
    "分帧器：拆包重装并跳过空帧",
    splitPart1.isEmpty
        && splitPart2.count == 2
        && splitPart2[0] == Data(frameA.dropLast())
        && splitPart2[1] == Data(frameB.dropLast())
        && splitParser.bufferedByteCount == 0,
    "首段 \(splitPart1.count) / 次段 \(splitPart2.count)"
)

switch HongshiWireProtocol.parseTunnelResponse(
    Data("{\"state\":200,\"port\":25599,\"uuid\":\"11111111-1111-1111-1111-111111111111\"}".utf8)
) {
case .success(let response):
    expect(
        "create_tunnel 响应成功解析 port/uuid",
        response.state == 200 && response.port == 25599
            && response.uuid == "11111111-1111-1111-1111-111111111111"
            && response.isAccepted,
        "\(response.port ?? -1)"
    )
case .failure(let error):
    expect("create_tunnel 响应成功解析 port/uuid", false, "\(error)")
}
switch HongshiWireProtocol.parseTunnelResponse(Data("{\"state\":403}".utf8)) {
case .success(let response):
    expect(
        "create_tunnel 非 200 视为拒绝",
        response.state == 403 && response.port == nil && response.uuid == nil && !response.isAccepted
    )
case .failure(let error):
    expect("create_tunnel 非 200 视为拒绝", false, "\(error)")
}
func isMissingField(_ result: Result<HongshiTunnelResponse, HongshiWireError>, _ field: String) -> Bool {
    if case .failure(let error) = result, error == .missingField(field) { return true }
    return false
}
expect(
    "create_tunnel 响应缺字段明确报错",
    isMissingField(HongshiWireProtocol.parseTunnelResponse(Data("{\"state\":200,\"uuid\":\"u\"}".utf8)), "port")
        && isMissingField(HongshiWireProtocol.parseTunnelResponse(Data("{\"state\":200,\"port\":25599}".utf8)), "uuid")
)

let joiner = HongshiWireProtocol.parseControlEvent(
    Data("{\"event\":\"new_joiner\",\"join_id\":\"j-1\",\"address\":\"198.51.100.7:45678\"}".utf8)
)
expect(
    "控制事件：new_joiner 解析",
    joiner == .newJoiner(joinId: "j-1", address: "198.51.100.7:45678")
)
expect(
    "控制事件：heartbeat / unknown / 非法 JSON",
    HongshiWireProtocol.parseControlEvent(Data("{\"event\":\"heartbeat\"}".utf8)) == .heartbeat
        && HongshiWireProtocol.parseControlEvent(Data("{\"event\":\"x\"}".utf8)) == .unknown(event: "x")
        && HongshiWireProtocol.parseControlEvent(Data("bad".utf8)) == .unknown(event: nil)
)
expect(
    "数据握手行格式",
    HongshiWireProtocol.dataHandshake(uuid: "u-1", joinId: "j-2") == Data("u-1 j-2\n".utf8)
)
expect(
    "数据管道应答行 200/其它",
    HongshiWireProtocol.parsePipeReply(line: "200\r\n")
        && HongshiWireProtocol.parsePipeReply(line: "200\n")
        && !HongshiWireProtocol.parsePipeReply(line: "403\r\n")
        && !HongshiWireProtocol.parsePipeReply(line: "")
)
expect(
    "扫描探测识别：HTTP/TLS 命中",
    ["GET / HTTP/1.1", "POST /", "HEAD /", "PRI * HTTP/2.0", "HTTP/1.1 200"]
        .allSatisfy { HongshiWireProtocol.looksLikeScanProbe(Data($0.utf8)) }
        && HongshiWireProtocol.looksLikeScanProbe(Data([0x16, 0x03, 0x01, 0x00]))
)
expect(
    "扫描探测识别：正常含 0x00 首包不误判",
    !HongshiWireProtocol.looksLikeScanProbe(Data([0x10, 0x00, 0x04, 0x47]))
        && !HongshiWireProtocol.looksLikeScanProbe(Data())
)

// MARK: - 2. 房间码纯函数断言

expect(
    "CRC32 标准向量 123456789 == 0xCBF43926",
    TerracottaRoomCode.crc32(Data("123456789".utf8)) == 0xCBF43926
)
if let code = TerracottaRoomCode.encode(endpoint: "relay.example.com:25599") {
    expect("房间码前缀与往返解码", code.hasPrefix("FCLI1-") && decodedAddress(code) == "relay.example.com:25599", code)
    var tampered = code
    let last = tampered.removeLast()
    tampered.append(last == "0" ? "1" : "0")
    expect("房间码篡改校验失败", decodeError(tampered) == .checksumMismatch, tampered)
} else {
    expect("房间码编码", false, "编码失败")
    expect("房间码篡改校验失败", false, "编码失败")
}
expect(
    "官方陶瓦邀请码识别为不互通",
    decodeError("U/ABCD-EFGH-IJKL-MNOP") == .unsupportedOfficialCode
        && TerracottaCodeError.unsupportedOfficialCode.message.contains("官方陶瓦邀请码")
)
expect(
    "裸 host:port 与非法输入",
    decodedAddress(" 103.45.67.89:25599 ") == "103.45.67.89:25599"
        && decodeError("") == .empty
        && decodeError("FCLI1-@@@-0000") == .invalidFormat
        && TerracottaRoomCode.encode(endpoint: "host:0") == nil
        && TerracottaRoomCode.encode(endpoint: "host:70000") == nil
)
let dashedPayload = TerracottaRoomCode.base64URLEncode(Data("relay>.test:4396".utf8))
expect(
    "base64url 含 '-' 的邀请码按最后一个 '-' 切分",
    dashedPayload.contains("-")
        && TerracottaRoomCode.encode(endpoint: "relay>.test:4396").flatMap { decodedAddress($0) } == "relay>.test:4396",
    dashedPayload
)

// MARK: - 3. 真实端到端：HongshiTunnelEngine ↔ 本地模拟中继

let mockPath = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "Tools/protocol-test/mock_relay.py"
let workDir = NSTemporaryDirectory() + "fclce-protocol-test-\(ProcessInfo.processInfo.processIdentifier)"
try? FileManager.default.createDirectory(atPath: workDir, withIntermediateDirectories: true)
let resultPath = workDir + "/result.json"
let portsPath = workDir + "/ports.json"
try? FileManager.default.removeItem(atPath: resultPath)
try? FileManager.default.removeItem(atPath: portsPath)

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
process.arguments = [
    "python3", mockPath,
    "--result", resultPath,
    "--ports", portsPath,
    "--timeout", "20"
]
do {
    try process.run()
} catch {
    print("FAIL  无法启动模拟中继：\(error)")
    exit(1)
}

var portsDict: [String: Any]?
_ = waitUntil(5.0) {
    portsDict = readJSONObject(portsPath)
    return portsDict != nil
}
guard let ports = portsDict,
      let controlPort = intValue(ports["control"]),
      let dataPort = intValue(ports["data"]),
      let gamePort = intValue(ports["game"]) else {
    print("FAIL  读取模拟中继端口失败：\(portsDict ?? [:])")
    process.terminate()
    exit(1)
}
print("INFO  模拟中继端口：control=\(controlPort) data=\(dataPort) game=\(gamePort)")

let configuration = HongshiTunnelEngine.Configuration(
    relayHost: "127.0.0.1",
    gamePort: gamePort,
    controlPort: controlPort,
    dataPort: dataPort,
    gameHost: "127.0.0.1",
    firstByteTimeout: 10.0,
    logTunnelHandshake: true
)
let engine = HongshiTunnelEngine(configuration: configuration)
let eventLock = NSLock()
var eventLines: [String] = []
var runningEndpoint: String?
var failedReason: String?
let runningSignal = DispatchSemaphore(value: 0)

engine.onEvent = { event in
    eventLock.lock()
    switch event {
    case .running(let endpoint):
        eventLines.append("running \(endpoint)")
        runningEndpoint = endpoint
        eventLock.unlock()
        runningSignal.signal()
        return
    case .log(let line):
        eventLines.append("log \(line)")
    case .failed(let reason):
        eventLines.append("failed \(reason)")
        failedReason = reason
        eventLock.unlock()
        runningSignal.signal()
        return
    case .stopped:
        eventLines.append("stopped")
    }
    eventLock.unlock()
}

engine.start()
let signalResult = runningSignal.wait(timeout: .now() + 8.0)
eventLock.lock()
let endpointSnapshot = runningEndpoint
let failedSnapshot = failedReason
eventLock.unlock()
expect(
    "隧道进入运行态且公网地址 == 127.0.0.1:25599",
    signalResult == .success && endpointSnapshot == "127.0.0.1:25599" && failedSnapshot == nil,
    "endpoint=\(endpointSnapshot ?? "nil") failed=\(failedSnapshot ?? "nil")"
)

var resultDict: [String: Any]?
let gotOK = waitUntil(15.0) {
    guard let dict = readJSONObject(resultPath) else { return false }
    resultDict = dict
    return (dict["ok"] as? Bool) == true
}
let mockChecks = resultDict?["checks"] as? [String: Any] ?? [:]
let mockOK = gotOK
    && (mockChecks["create_tunnel_event"] as? Bool) == true
    && (mockChecks["handshake"] as? Bool) == true
    && (mockChecks["game_received_payload"] as? Bool) == true
    && (mockChecks["echo_roundtrip"] as? Bool) == true
// 拿到端到端结果后立刻主动 stop()，验证停止清理（mock 进程会留 2 秒退出窗口）。
engine.stop()
expect(
    "模拟中继端到端：创建事件 + 数据握手 + 本地游戏端口 + 回程转发",
    mockOK,
    "result=\(resultDict ?? [:])"
)

Thread.sleep(forTimeInterval: 0.3)
if process.isRunning {
    process.terminate()
}
process.waitUntilExit()

eventLock.lock()
let finalEvents = eventLines
let finalFailed = failedReason
let sawStopped = finalEvents.contains("stopped")
eventLock.unlock()
expect(
    "端到端期间无失败事件且 stop() 触发 stopped",
    finalFailed == nil && sawStopped,
    finalEvents.suffix(6).joined(separator: " | ")
)
print("INFO  事件摘要：\(finalEvents.suffix(8).joined(separator: " | "))")

try? FileManager.default.removeItem(atPath: workDir)

// v0.4.0「全量对齐安卓版」：追加版本清单 / 认证协议 / 壳层模型三块纯函数断言。
let parity = ParitySelfTest.run()
checks += parity.checks
failures += parity.failures

print("SUMMARY  断言 \(checks) 项，失败 \(failures) 项")
if failures > 0 {
    exit(1)
}
print("PROTOCOL TEST OK")
exit(0)

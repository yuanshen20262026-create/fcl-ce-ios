import Foundation
import Network

/// 一次性门闩：保证 continuation / 回调只被消费一次（跨线程安全）。
final class OneShotGate {
    private let lock = NSLock()
    private var done = false

    /// 首次调用返回 true，其后返回 false。
    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}

/// 本地游戏端口探测（对齐安卓 `HongshiKernel.detectOpenGamePorts`，N-05）。
/// 并发探测 `127.0.0.1` 的候选端口：每端口 150ms 超时，避免 62 次串行拖慢。
enum LocalPortProbe {
    /// 每端口探测超时（秒）。
    static let perPortTimeoutSeconds: Double = 0.15

    /// 候选端口（纯函数）：`25565` + `25560...25570` + `50000...50050`，
    /// 去重并保持首次出现顺序，与安卓候选集合一致（共 62 个）。
    static func candidatePorts() -> [Int] {
        var seen = Set<Int>()
        var ordered: [Int] = []
        func append(_ port: Int) {
            if seen.insert(port).inserted { ordered.append(port) }
        }
        append(25565)
        for port in 25560...25570 { append(port) }
        for port in 50000...50050 { append(port) }
        return ordered
    }

    /// 探测单个端口是否可连通（TCP 立即可连接即视为开放）。
    static func isPortOpen(
        host: String = "127.0.0.1",
        port: Int,
        timeoutSeconds: Double = perPortTimeoutSeconds
    ) async -> Bool {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else { return false }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        let gate = OneShotGate()
        let opened: Bool = await withCheckedContinuation { continuation in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if gate.claim() { continuation.resume(returning: true) }
                case .failed, .cancelled, .waiting:
                    if gate.claim() { continuation.resume(returning: false) }
                default:
                    break
                }
            }
            connection.start(queue: DispatchQueue.global(qos: .utility))
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeoutSeconds) {
                if gate.claim() { continuation.resume(returning: false) }
            }
        }
        connection.cancel()
        return opened
    }

    /// 并发探测候选端口，按候选顺序返回开放端口列表（去重有序）。
    static func probeOpenPorts(
        candidates: [Int]? = nil,
        host: String = "127.0.0.1",
        timeoutSeconds: Double = perPortTimeoutSeconds
    ) async -> [Int] {
        let ports = candidates ?? candidatePorts()
        guard !ports.isEmpty else { return [] }
        let openedIndices: [Int] = await withTaskGroup(of: (Int, Bool).self) { group in
            for (index, port) in ports.enumerated() {
                group.addTask {
                    let isOpen = await isPortOpen(host: host, port: port, timeoutSeconds: timeoutSeconds)
                    return (index, isOpen)
                }
            }
            var results: [Int] = []
            for await pair in group {
                if pair.1, pair.0 >= 0, pair.0 < ports.count {
                    results.append(pair.0)
                }
            }
            return results.sorted()
        }
        return openedIndices.map { ports[$0] }
    }
}

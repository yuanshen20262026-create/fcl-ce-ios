import Foundation
import Network

/// 红石中继主机侧隧道引擎（纯 Swift 原创实现，不依赖 Combine / SwiftUI / UIKit 或 App 内其它类型）。
///
/// 职责（与本地模拟中继逐帧实测行为一致）：
/// 1. 连接 `relayHost:controlPort`（默认 8080），发送 `create_tunnel`（`frp:tcp`），解析响应得到公网端口与 uuid；
/// 2. 保持控制连接，处理 `heartbeat`（忽略）与 `new_joiner`；
/// 3. 每个 `new_joiner` 新建数据连接到 `relayHost:dataPort`（默认 8000），发送 `"<uuid> <join_id>\n"`，
///    应答行 `"200"` 才建立管道；
/// 4. 读取 joiner 首段数据：HTTP/HTTPS 扫描探测直接丢弃（不连接本地游戏端口）；
///    否则连接 `gameHost:gamePort`，写入首段并双向透传，任一方关闭则一起关闭；
/// 5. 控制连接出错/关闭 → 失败并清理全部会话；`stop()` 取消全部连接回到空闲。
///
/// 所有内部状态都在同一条串行队列上访问，`onEvent` 回调也在该队列触发。
final class HongshiTunnelEngine {
    struct Configuration {
        var relayHost: String
        var controlPort: Int
        var dataPort: Int
        var gameHost: String
        var gamePort: Int
        var firstByteTimeout: TimeInterval
        var logTunnelHandshake: Bool

        init(
            relayHost: String,
            gamePort: Int,
            controlPort: Int = HongshiWireProtocol.defaultControlPort,
            dataPort: Int = HongshiWireProtocol.defaultDataPort,
            gameHost: String = "127.0.0.1",
            firstByteTimeout: TimeInterval = 10.0,
            logTunnelHandshake: Bool = false
        ) {
            self.relayHost = relayHost
            self.controlPort = controlPort
            self.dataPort = dataPort
            self.gameHost = gameHost
            self.gamePort = gamePort
            self.firstByteTimeout = firstByteTimeout
            self.logTunnelHandshake = logTunnelHandshake
        }
    }

    enum Event: Equatable {
        case running(endpoint: String)
        case log(line: String)
        case failed(reason: String)
        case stopped
    }

    private final class Session {
        let joinId: String
        let address: String?
        var dataConnection: NWConnection?
        var gameConnection: NWConnection?
        var handshakeBuffer = Data()
        var handshakeDone = false
        var awaitingFirstByte = false
        var firstChunk: Data?
        var gameReady = false
        var piping = false
        var closed = false
        var dataTimeout: DispatchWorkItem?
        var firstByteTimeout: DispatchWorkItem?
        var gameTimeout: DispatchWorkItem?

        init(joinId: String, address: String?) {
            self.joinId = joinId
            self.address = address
        }
    }

    private let configuration: Configuration
    private let queue = DispatchQueue(label: "com.fclce.hongshi.tunnel.engine")

    private var handler: ((Event) -> Void)?
    var onEvent: ((Event) -> Void)? {
        get { queue.sync { handler } }
        set { queue.sync { handler = newValue } }
    }

    private var running = false
    private var generation: UInt64 = 0
    private var controlConnection: NWConnection?
    private var controlTimeout: DispatchWorkItem?
    private var frameParser = HongshiFrameParser()
    private var tunnelUUID: String?
    private var publishedRunning = false
    private var sessions: [ObjectIdentifier: Session] = [:]

    init(configuration: Configuration, onEvent: ((Event) -> Void)? = nil) {
        self.configuration = configuration
        self.handler = onEvent
    }

    deinit {
        controlConnection?.stateUpdateHandler = nil
        controlConnection?.cancel()
        for session in sessions.values {
            session.dataConnection?.stateUpdateHandler = nil
            session.dataConnection?.cancel()
            session.gameConnection?.stateUpdateHandler = nil
            session.gameConnection?.cancel()
        }
    }

    // MARK: - 启停

    /// 开始建隧道（异步；结果通过 `onEvent` 回调）。
    func start() {
        queue.async { [weak self] in
            guard let self = self else { return }
            guard !self.running else { return }
            guard !self.configuration.relayHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  (1...65535).contains(self.configuration.controlPort),
                  (1...65535).contains(self.configuration.dataPort),
                  (1...65535).contains(self.configuration.gamePort) else {
                self.emit(.failed(reason: "malformed create_tunnel response: invalid tunnel configuration"))
                return
            }
            self.running = true
            self.generation &+= 1
            self.publishedRunning = false
            self.tunnelUUID = nil
            self.frameParser = HongshiFrameParser()
            self.sessions.removeAll()
            let gen = self.generation
            self.connectControl(generation: gen)
        }
    }

    /// 停止隧道并清理全部连接（之后不再触发业务事件；仅回调一次 `.stopped`）。
    func stop() {
        queue.async { [self] in
            let wasActive = running
            running = false
            generation &+= 1
            cleanupAll()
            if wasActive {
                emit(.stopped)
            }
        }
    }

    // MARK: - 控制连接

    private func connectControl(generation gen: UInt64) {
        guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: configuration.controlPort)) else {
            failTunnel("control connection closed: invalid control port \(configuration.controlPort)", generation: gen)
            return
        }
        let host = configuration.relayHost
        let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp)
        controlConnection = connection
        if configuration.logTunnelHandshake {
            emitLog("控制连接：正在连接 \(host):\(configuration.controlPort)")
        }
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self = self, self.isCurrent(generation: gen), let connection = connection else { return }
            guard self.controlConnection === connection else { return }
            switch state {
            case .ready:
                self.controlTimeout?.cancel()
                self.controlTimeout = nil
                if self.configuration.logTunnelHandshake {
                    self.emitLog("控制连接已建立，发送 create_tunnel")
                }
                self.sendCreateTunnel(generation: gen)
            case .failed(let error):
                self.failTunnel("control connection closed: \(error.localizedDescription)", generation: gen)
            default:
                break
            }
        }
        connection.start(queue: queue)
        let timeout = DispatchWorkItem { [weak self, weak connection] in
            guard let self = self, self.isCurrent(generation: gen), let connection = connection else { return }
            guard self.controlConnection === connection, !self.publishedRunning else { return }
            self.failTunnel("control connection closed: control connect timeout", generation: gen)
        }
        controlTimeout = timeout
        queue.asyncAfter(deadline: .now() + 8.0, execute: timeout)
    }

    private func sendCreateTunnel(generation gen: UInt64) {
        guard let connection = controlConnection else { return }
        let message = HongshiWireProtocol.encodeControlMessage(
            "{\"event\":\"create_tunnel\",\"mode\":\"frp:tcp\"}"
        )
        connection.send(content: message, completion: .contentProcessed { [weak self] error in
            guard let self = self, self.isCurrent(generation: gen) else { return }
            if let error = error {
                self.failTunnel("control connection closed: send failed: \(error.localizedDescription)", generation: gen)
                return
            }
            self.receiveControl(generation: gen)
        })
    }

    private func receiveControl(generation gen: UInt64) {
        guard isCurrent(generation: gen), let connection = controlConnection else { return }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self = self, self.isCurrent(generation: gen) else { return }
            if let data = data, !data.isEmpty {
                let frames = self.frameParser.append(data)
                for frame in frames {
                    guard self.isCurrent(generation: gen) else { return }
                    self.handleControlFrame(frame, generation: gen)
                    if !self.running { return }
                }
                self.receiveControl(generation: gen)
                return
            }
            if isComplete || error != nil {
                let detail = error?.localizedDescription ?? "EOF"
                self.failTunnel("control connection closed: \(detail)", generation: gen)
            } else {
                self.failTunnel("control connection closed: empty read", generation: gen)
            }
        }
    }

    private func handleControlFrame(_ frame: Data, generation gen: UInt64) {
        guard isCurrent(generation: gen) else { return }
        if tunnelUUID == nil {
            switch HongshiWireProtocol.parseTunnelResponse(frame) {
            case .failure(let error):
                failTunnel("malformed create_tunnel response: \(error.description)", generation: gen)
            case .success(let response):
                guard response.state == 200 else {
                    let suffix = response.errorMessage.map { " \($0)" } ?? ""
                    failTunnel("create_tunnel rejected: \(response.state)\(suffix)", generation: gen)
                    return
                }
                guard let port = response.port, let uuid = response.uuid else {
                    failTunnel("malformed create_tunnel response: missing port or uuid", generation: gen)
                    return
                }
                tunnelUUID = uuid
                publishedRunning = true
                controlTimeout?.cancel()
                controlTimeout = nil
                let endpoint = "\(configuration.relayHost):\(port)"
                emit(.running(endpoint: endpoint))
                emit(.log(HongshiWireProtocol.formatTunnelCreatedLog(
                    endpoint: configuration.relayHost,
                    port: port,
                    uuid: uuid
                )))
                if configuration.logTunnelHandshake {
                    emitLog("create_tunnel 响应：state=\(response.state) port=\(port) uuid=\(uuid)")
                }
            }
            return
        }

        switch HongshiWireProtocol.parseControlEvent(frame) {
        case .newJoiner(let joinId, let address):
            if configuration.logTunnelHandshake {
                emitLog("控制事件 new_joiner：\(joinId)\(address.map { "（\($0)）" } ?? "")")
            }
            startSession(joinId: joinId, address: address)
        case .heartbeat:
            if configuration.logTunnelHandshake {
                emitLog("控制事件 heartbeat（忽略）")
            }
        case .unknown(let event):
            emitLog("忽略未知控制事件：\(event ?? "<无法解析>")")
        }
    }

    // MARK: - 数据会话

    private func startSession(joinId: String, address: String?) {
        guard running, let uuid = tunnelUUID, let dataPort = NWEndpoint.Port(rawValue: UInt16(clamping: configuration.dataPort)) else {
            return
        }
        let session = Session(joinId: joinId, address: address)
        let key = ObjectIdentifier(session)
        sessions[key] = session
        let gen = generation
        let connection = NWConnection(host: NWEndpoint.Host(configuration.relayHost), port: dataPort, using: .tcp)
        session.dataConnection = connection
        connection.stateUpdateHandler = { [weak self, weak session] state in
            guard let self = self, let session = session,
                  self.isCurrent(generation: gen),
                  self.sessions[ObjectIdentifier(session)] === session,
                  !session.closed else { return }
            switch state {
            case .ready:
                if self.configuration.logTunnelHandshake {
                    self.emitLog("数据连接已建立：\(session.joinId)")
                }
                let handshake = HongshiWireProtocol.dataHandshake(uuid: uuid, joinId: session.joinId)
                connection.send(content: handshake, completion: .contentProcessed { [weak self] error in
                    guard let self = self, let session = session,
                          self.isCurrent(generation: gen),
                          self.sessions[ObjectIdentifier(session)] === session,
                          !session.closed else { return }
                    if let error = error {
                        self.emitLog("data handshake failed for \(session.joinId): \(error.localizedDescription)")
                        self.closeSession(session, reason: "handshake send failed")
                        return
                    }
                    self.receivePipeReply(session, generation: gen)
                })
            case .failed(let error):
                self.emitLog("data handshake failed for \(session.joinId): \(error.localizedDescription)")
                self.closeSession(session, reason: "data connect failed")
            default:
                break
            }
        }
        connection.start(queue: queue)
        let timeout = DispatchWorkItem { [weak self, weak session] in
            guard let self = self, let session = session,
                  self.isCurrent(generation: gen),
                  self.sessions[ObjectIdentifier(session)] === session,
                  !session.closed, !session.handshakeDone else { return }
            self.emitLog("data handshake failed for \(session.joinId): connect timeout")
            self.closeSession(session, reason: "data connect timeout")
        }
        session.dataTimeout = timeout
        queue.asyncAfter(deadline: .now() + 8.0, execute: timeout)
    }

    private func receivePipeReply(_ session: Session, generation gen: UInt64) {
        guard isCurrent(generation: gen), !session.closed, let connection = session.dataConnection else { return }
        let key = ObjectIdentifier(session)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self, weak session] data, _, isComplete, error in
            guard let self = self, let session = session,
                  self.isCurrent(generation: gen),
                  self.sessions[key] === session, !session.closed else { return }
            guard let data = data, !data.isEmpty else {
                if !session.handshakeDone {
                    let detail = error?.localizedDescription ?? (isComplete ? "EOF" : "empty read")
                    self.emitLog("data handshake failed for \(session.joinId): \(detail)")
                    self.closeSession(session, reason: "handshake eof")
                }
                return
            }
            session.handshakeBuffer.append(data)
            if let newline = session.handshakeBuffer.firstIndex(of: 0x0A) {
                let lineData = Data(session.handshakeBuffer[session.handshakeBuffer.startIndex..<newline])
                let rest = Data(session.handshakeBuffer[session.handshakeBuffer.index(after: newline)...])
                session.handshakeBuffer = Data()
                session.handshakeDone = true
                session.dataTimeout?.cancel()
                session.dataTimeout = nil
                let line = String(decoding: lineData, as: UTF8.self)
                if HongshiWireProtocol.parsePipeReply(line: line) {
                    if self.configuration.logTunnelHandshake {
                        self.emitLog("数据管道已建立：\(session.joinId)")
                    }
                    if !rest.isEmpty {
                        self.handleFirstChunk(rest, session: session, generation: gen)
                    } else {
                        self.beginWaitingFirstByte(session, generation: gen)
                    }
                } else {
                    let reply = line.trimmingCharacters(in: CharacterSet(charactersIn: "\r\n"))
                    self.emitLog("relay refused the data pipe \(session.joinId): reply=\(reply)")
                    self.closeSession(session, reason: "pipe refused")
                }
                return
            }
            if session.handshakeBuffer.count > 4096 {
                self.emitLog("data handshake failed for \(session.joinId): reply line too long")
                self.closeSession(session, reason: "pipe reply too long")
                return
            }
            self.receivePipeReply(session, generation: gen)
        }
    }

    private func beginWaitingFirstByte(_ session: Session, generation gen: UInt64) {
        guard isCurrent(generation: gen), !session.closed, let connection = session.dataConnection else { return }
        session.awaitingFirstByte = true
        let key = ObjectIdentifier(session)
        let timeout = DispatchWorkItem { [weak self, weak session] in
            guard let self = self, let session = session,
                  self.isCurrent(generation: gen),
                  self.sessions[key] === session, !session.closed,
                  session.awaitingFirstByte else { return }
            self.emitLog("first byte timeout for \(session.joinId): dropping session")
            self.closeSession(session, reason: "first byte timeout")
        }
        session.firstByteTimeout = timeout
        queue.asyncAfter(deadline: .now() + configuration.firstByteTimeout, execute: timeout)

        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self, weak session] data, _, isComplete, error in
            guard let self = self, let session = session,
                  self.isCurrent(generation: gen),
                  self.sessions[key] === session, !session.closed else { return }
            if let data = data, !data.isEmpty {
                session.awaitingFirstByte = false
                session.firstByteTimeout?.cancel()
                session.firstByteTimeout = nil
                self.handleFirstChunk(data, session: session, generation: gen)
                return
            }
            if isComplete || error != nil {
                let detail = error?.localizedDescription ?? "EOF"
                self.emitLog("data connection closed before first payload for \(session.joinId): \(detail)")
                self.closeSession(session, reason: "eof before first payload")
            } else {
                self.closeSession(session, reason: "empty first payload read")
            }
        }
    }

    private func handleFirstChunk(_ chunk: Data, session: Session, generation gen: UInt64) {
        guard isCurrent(generation: gen), !session.closed else { return }
        if HongshiWireProtocol.looksLikeScanProbe(chunk) {
            emitLog("检测到 HTTP/TLS 扫描探测，丢弃会话：\(session.joinId)")
            closeSession(session, reason: "scan probe dropped")
            return
        }
        session.firstChunk = chunk
        connectGame(session, firstChunk: chunk, generation: gen)
    }

    private func connectGame(_ session: Session, firstChunk: Data, generation gen: UInt64) {
        guard isCurrent(generation: gen), !session.closed else { return }
        guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: configuration.gamePort)) else {
            emitLog("invalid local game port \(configuration.gamePort); session dropped")
            closeSession(session, reason: "invalid game port")
            return
        }
        let key = ObjectIdentifier(session)
        let connection = NWConnection(host: NWEndpoint.Host(configuration.gameHost), port: port, using: .tcp)
        session.gameConnection = connection
        connection.stateUpdateHandler = { [weak self, weak session] state in
            guard let self = self, let session = session,
                  self.isCurrent(generation: gen),
                  self.sessions[key] === session, !session.closed else { return }
            switch state {
            case .ready:
                session.gameReady = true
                session.gameTimeout?.cancel()
                session.gameTimeout = nil
                connection.send(content: firstChunk, completion: .contentProcessed { [weak self] error in
                    guard let self = self, let session = session,
                          self.isCurrent(generation: gen),
                          self.sessions[key] === session, !session.closed else { return }
                    if let error = error {
                        self.emitLog("local game write failed for \(session.joinId): \(error.localizedDescription)")
                        self.closeSession(session, reason: "game send failed")
                        return
                    }
                    self.startPiping(session, generation: gen)
                })
            case .failed(let error):
                self.emitLog("local game connection failed for \(session.joinId): \(error.localizedDescription); session dropped")
                self.closeSession(session, reason: "game connect failed")
            default:
                break
            }
        }
        connection.start(queue: queue)
        let timeout = DispatchWorkItem { [weak self, weak session] in
            guard let self = self, let session = session,
                  self.isCurrent(generation: gen),
                  self.sessions[key] === session, !session.closed,
                  !session.gameReady else { return }
            self.emitLog("local game connection timed out for \(session.joinId); session dropped")
            self.closeSession(session, reason: "game connect timeout")
        }
        session.gameTimeout = timeout
        queue.asyncAfter(deadline: .now() + 6.0, execute: timeout)
    }

    // MARK: - 双向透传

    private func startPiping(_ session: Session, generation gen: UInt64) {
        guard isCurrent(generation: gen), !session.closed, !session.piping else { return }
        session.piping = true
        receiveFromData(session, generation: gen)
        receiveFromGame(session, generation: gen)
    }

    private func receiveFromData(_ session: Session, generation gen: UInt64) {
        guard isCurrent(generation: gen), !session.closed, let connection = session.dataConnection else { return }
        let key = ObjectIdentifier(session)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self, weak session] data, _, isComplete, error in
            guard let self = self, let session = session,
                  self.isCurrent(generation: gen),
                  self.sessions[key] === session, !session.closed else { return }
            if let data = data, !data.isEmpty {
                guard let game = session.gameConnection else {
                    self.closeSession(session, reason: "game connection missing")
                    return
                }
                game.send(content: data, completion: .contentProcessed { [weak self] sendError in
                    guard let self = self, let session = session,
                          self.isCurrent(generation: gen),
                          self.sessions[key] === session, !session.closed else { return }
                    if let sendError = sendError {
                        self.emitLog("forward to game failed for \(session.joinId): \(sendError.localizedDescription)")
                        self.closeSession(session, reason: "game send failed")
                        return
                    }
                    self.receiveFromData(session, generation: gen)
                })
                return
            }
            if isComplete || error != nil {
                self.closeSession(session, reason: "data closed")
            } else {
                self.closeSession(session, reason: "data empty read")
            }
        }
    }

    private func receiveFromGame(_ session: Session, generation gen: UInt64) {
        guard isCurrent(generation: gen), !session.closed, let connection = session.gameConnection else { return }
        let key = ObjectIdentifier(session)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self, weak session] data, _, isComplete, error in
            guard let self = self, let session = session,
                  self.isCurrent(generation: gen),
                  self.sessions[key] === session, !session.closed else { return }
            if let data = data, !data.isEmpty {
                guard let tunnel = session.dataConnection else {
                    self.closeSession(session, reason: "data connection missing")
                    return
                }
                tunnel.send(content: data, completion: .contentProcessed { [weak self] sendError in
                    guard let self = self, let session = session,
                          self.isCurrent(generation: gen),
                          self.sessions[key] === session, !session.closed else { return }
                    if let sendError = sendError {
                        self.emitLog("forward to relay failed for \(session.joinId): \(sendError.localizedDescription)")
                        self.closeSession(session, reason: "relay send failed")
                        return
                    }
                    self.receiveFromGame(session, generation: gen)
                })
                return
            }
            if isComplete || error != nil {
                self.closeSession(session, reason: "game closed")
            } else {
                self.closeSession(session, reason: "game empty read")
            }
        }
    }

    // MARK: - 清理与失败

    private func closeSession(_ session: Session, reason: String) {
        let key = ObjectIdentifier(session)
        guard let stored = sessions.removeValue(forKey: key) else { return }
        teardown(stored)
        if configuration.logTunnelHandshake && running {
            emitLog("会话已关闭：\(stored.joinId)（\(reason)）")
        }
    }

    private func teardown(_ session: Session) {
        session.closed = true
        session.dataTimeout?.cancel()
        session.dataTimeout = nil
        session.firstByteTimeout?.cancel()
        session.firstByteTimeout = nil
        session.gameTimeout?.cancel()
        session.gameTimeout = nil
        session.dataConnection?.stateUpdateHandler = nil
        session.gameConnection?.stateUpdateHandler = nil
        session.dataConnection?.cancel()
        session.gameConnection?.cancel()
        session.dataConnection = nil
        session.gameConnection = nil
    }

    private func cleanupAll() {
        controlTimeout?.cancel()
        controlTimeout = nil
        controlConnection?.stateUpdateHandler = nil
        controlConnection?.cancel()
        controlConnection = nil
        for session in sessions.values {
            teardown(session)
        }
        sessions.removeAll()
        frameParser = HongshiFrameParser()
        tunnelUUID = nil
        publishedRunning = false
    }

    private func failTunnel(_ reason: String, generation gen: UInt64) {
        guard isCurrent(generation: gen) else { return }
        running = false
        generation &+= 1
        cleanupAll()
        emit(.log(reason))
        emit(.failed(reason: reason))
    }

    private func isCurrent(generation gen: UInt64) -> Bool {
        running && generation == gen
    }

    private func emit(_ event: Event) {
        handler?(event)
    }

    private func emitLog(_ line: String) {
        emit(.log(line))
    }
}

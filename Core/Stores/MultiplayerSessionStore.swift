import Foundation
import Combine

/// 会话状态持久化（N-02/N-10）。
final class MultiplayerSessionStore: JSONStore<MultiplayerSession> {
    init() {
        super.init(location: Paths.sessionsIndex)
    }

    func list() -> [MultiplayerSession] { items }

    func upsert(_ session: MultiplayerSession) throws {
        if let index = items.firstIndex(where: { $0.identifier == session.identifier }) {
            items[index] = session
        } else {
            items.append(session)
        }
        try persist()
    }

    func updateState(identifier: String, state: SessionState) throws {
        guard let index = items.firstIndex(where: { $0.identifier == identifier }) else { return }
        items[index].state = state
        try persist()
    }

    func remove(identifier: String) throws {
        items.removeAll { $0.identifier == identifier }
        try persist()
    }
}

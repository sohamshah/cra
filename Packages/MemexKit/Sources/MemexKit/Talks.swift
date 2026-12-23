import Foundation

public struct TalkRecord: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let at: Date
}

public struct TalkMessage: Sendable, Equatable {
    public let role: AssistantMessage.Role
    public let text: String
    public let at: Date
    public init(role: AssistantMessage.Role, text: String, at: Date) { (self.role, self.text, self.at) = (role, text, at) }
}

extension MemexStore {
    public func add(_ message: TalkMessage, to talk: String, title: String, page: String = "") throws {
        try db.transaction {
            try db.run("INSERT INTO talks(id, title, at, page_key) VALUES (?,?,?,?) ON CONFLICT(id) DO UPDATE SET at = excluded.at", talk, String(title.prefix(200)), message.at, page)
            try db.run("INSERT INTO messages(talk, role, text, at) VALUES (?,?,?,?)", talk, message.role.rawValue, message.text, message.at)
        }
    }
    public func forget(talk: String) throws { try db.run("DELETE FROM talks WHERE id = ?", talk) }
}

extension MemexReader {
    public func talks(limit: Int = 60) throws -> [TalkRecord] {
        try db.rows("SELECT id, title, at FROM talks ORDER BY at DESC LIMIT ?", limit).map { TalkRecord(id: $0.text("id"), title: $0.text("title"), at: $0.date("at") ?? .distantPast) }
    }
    public func messages(talk: String) throws -> [TalkMessage] {
        try db.rows("SELECT role, text, at FROM messages WHERE talk = ? ORDER BY id", talk).map {
            TalkMessage(role: AssistantMessage.Role(rawValue: $0.text("role")) ?? .user, text: $0.text("text"), at: $0.date("at") ?? .distantPast)
        }
    }
}

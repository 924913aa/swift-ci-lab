import Foundation
import SQLite3

/// 会话权限与消息权限快照的持久化（docs: conversations.permission_mode / messages.permission_mode_snapshot）。
/// SQLite 是唯一事实来源；ChatStore 的 JSON 只用于会话内容快速恢复。
final class PermissionStore {
    static let shared = PermissionStore()

    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "com.mtagent.permissionstore")
    private(set) var lastError: String?

    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private init() {
        let fm = FileManager.default
        guard let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            lastError = "无法定位 Application Support 目录"
            return
        }
        let dir = base.appendingPathComponent("MTA", isDirectory: true)
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            lastError = "创建数据库目录失败：\(error.localizedDescription)"
            return
        }
        let path = dir.appendingPathComponent("permissions.sqlite").path
        guard sqlite3_open(path, &db) == SQLITE_OK else {
            lastError = db.map { String(cString: sqlite3_errmsg($0)) } ?? "sqlite3_open 失败"
            if let db { sqlite3_close(db) }
            db = nil
            return
        }
        _ = exec("PRAGMA journal_mode=WAL;")
        _ = exec("CREATE TABLE IF NOT EXISTS conversations(id TEXT PRIMARY KEY, permission_mode TEXT NOT NULL DEFAULT 'restricted');")
        _ = exec("CREATE TABLE IF NOT EXISTS messages(id TEXT PRIMARY KEY, conversation_id TEXT NOT NULL, permission_mode_snapshot TEXT, created_at REAL);")
    }

    func setConversation(id: UUID, mode: SessionPermissionMode) {
        queue.async { [weak self] in
            _ = self?.run(
                "INSERT INTO conversations(id, permission_mode) VALUES(?, ?) ON CONFLICT(id) DO UPDATE SET permission_mode = excluded.permission_mode;",
                [id.uuidString, mode.rawValue]
            )
        }
    }

    func record(message: ChatMessage, conversationID: UUID, mode: SessionPermissionMode) {
        let createdAt = String(message.createdAt.timeIntervalSince1970)
        queue.async { [weak self] in
            _ = self?.run(
                "INSERT OR REPLACE INTO messages(id, conversation_id, permission_mode_snapshot, created_at) VALUES(?, ?, ?, ?);",
                [message.id.uuidString, conversationID.uuidString, mode.rawValue, createdAt]
            )
        }
    }

    // MARK: - SQLite helpers

    @discardableResult
    private func exec(_ sql: String) -> Bool {
        guard let db else { return false }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            lastError = String(cString: sqlite3_errmsg(db))
            return false
        }
        defer { sqlite3_finalize(stmt) }
        let rc = sqlite3_step(stmt)
        if rc != SQLITE_DONE && rc != SQLITE_ROW {
            lastError = String(cString: sqlite3_errmsg(db))
            return false
        }
        return true
    }

    @discardableResult
    private func run(_ sql: String, _ values: [String]) -> Bool {
        guard let db else { return false }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            lastError = String(cString: sqlite3_errmsg(db))
            return false
        }
        defer { sqlite3_finalize(stmt) }
        for (index, value) in values.enumerated() {
            sqlite3_bind_text(stmt, Int32(index + 1), value, -1, transient)
        }
        let rc = sqlite3_step(stmt)
        if rc != SQLITE_DONE {
            lastError = String(cString: sqlite3_errmsg(db))
            return false
        }
        return true
    }
}

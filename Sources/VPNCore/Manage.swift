import Foundation
import MCP

/// What the add mode of the login program reported, or what became of the program.
enum AddOutcome: Equatable, Sendable {
    case added(String), existing(String), cancelled, timedOut, pending, limit, busy, unavailable
}

/// What became of the text the person submitted in the add dialog.
package enum AddResult: Equatable, Sendable {
    case added(String), existing(String), invalid, limit
}

package enum AddEntry {
    /// The decision of the add dialog, without a window. Only an accepted address is stored.
    package static func submit(_ text: String, store: Store) throws -> AddResult {
        do {
            let (entry, new) = try store.insert(text.trimmingCharacters(in: .whitespacesAndNewlines))
            return new ? .added(entry.id) : .existing(entry.id)
        } catch VPNError.invalidURL {
            return .invalid
        } catch VPNError.invalidArguments {
            return .limit
        }
    }

    /// Held by the add dialog for as long as it is open, so only one is on screen. Nil when another holds it.
    package static func lock(_ store: Store) throws -> Lease? {
        _ = try store.read()
        do {
            return try Lease(store.directory.appendingPathComponent("add.lock"), wait: false)
        } catch VPNError.busy { return nil }
    }
}

/// Runs the login program in its add mode and waits a limited time for it.
struct AddLauncher: Sendable {
    let executable: URL
    var wait: Duration = .seconds(45)

    func run() async -> AddOutcome {
        let process = Process()
        let output = Pipe()
        process.executableURL = executable
        process.arguments = ["--add"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let names = ["HOME", "TMPDIR", "LANG", "LOGNAME", "USER", "__CF_USER_TEXT_ENCODING"]
        process.environment = ProcessInfo.processInfo.environment.filter { names.contains($0.key) }
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        do { try process.run() } catch { return .unavailable }
        let end = ContinuousClock.now.advanced(by: wait)
        while process.isRunning {
            // A caller that stopped waiting is answered at once. The dialog stays with the person.
            if ContinuousClock.now >= end || Task.isCancelled { return .pending }
            try? await Task.sleep(for: .milliseconds(40))
        }
        // A signal number is not an exit status: 2, 3 and 4 would read as outcomes of the dialog.
        guard process.terminationReason == .exit else { return .unavailable }
        switch process.terminationStatus {
        case 0, 3:
            let data = (try? output.fileHandleForReading.readToEnd()) ?? Data()
            let id = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            guard id.wholeMatch(of: /vpn_[a-f0-9]{16}/) != nil else { return .unavailable }
            return process.terminationStatus == 0 ? .added(id) : .existing(id)
        case 2: return .cancelled
        case 4: return .timedOut
        case 5: return .limit
        case 6: return .busy
        default: return .unavailable
        }
    }
}

extension API {
    func add() async throws -> Reply {
        switch await addEntry() {
        case .added(let id):
            guard let status = try? store.status(id) else { return Self.addUnavailable }
            return Reply("added", "已新增連線。帳密請由本人用 vpn_keychain_setup 儲存，或直接用 vpn_connect 連線。", [status])
        case .existing(let id):
            guard let status = try? store.status(id) else { return Self.addUnavailable }
            return Reply("already_configured", "這個入口已經設定過，沒有新增。", [status])
        case .cancelled: return Reply("add_cancelled", "本人取消了新增，設定沒有變動。")
        case .timedOut:
            return Reply("add_timeout", "輸入視窗逾時關閉，設定沒有變動。請本人準備好網址後再要求一次。", error: true)
        case .pending:
            return Reply("add_pending", "輸入視窗還開著，請本人在視窗裡貼上網址。完成後用 vpn_list 查看結果，請勿再呼叫 vpn_add。")
        case .limit: return Reply("add_limit", "已達 64 組連線的上限，請先移除不用的連線。", error: true)
        case .busy: return Reply("busy", "已有一個新增連線的視窗開著，請本人先完成或關閉它。", error: true)
        case .unavailable: return Self.addUnavailable
        }
    }

    private static var addUnavailable: Reply {
        Reply("unavailable", "無法開啟新增連線的視窗，設定沒有變動。請確認 Che VPN 已完整安裝。", error: true)
    }

    /// The five actions on a configured connection. Each keeps the order the terminal command has always used.
    func manage(_ op: Operation, id: String, mode: VPNProtocol?) throws -> Reply {
        guard let entry = try store.read().endpoints.first(where: { $0.id == id }) else { throw VPNError.notFound }
        switch op {
        case .preference:
            let value = entry.askOnFirstLogin ? "ask" : (entry.rememberLogin ? "remember" : "private")
            return Reply("preference", "登入偏好：\(value)。", [try store.status(id)], preference: value)
        case .remember:
            try store.remember(id, enabled: true)
            return Reply(
                "remember_enabled", "這組連線已啟用記住登入，實際期限依登入網站規定。", [try store.status(id)],
                preference: "remember")
        case .forget:
            try forgetLogin(entry)
            try store.remember(id, enabled: false)
            return Reply("forgotten", "這組連線已停用記住登入。", [try store.status(id)], preference: "private")
        case .remove:
            try forgetLogin(entry)
            if entry.rememberLogin { try store.remember(id, enabled: false) }
            try store.remove(id)
            return Reply("removed", "已移除連線設定。")
        case .protocolMode:
            guard let mode else {
                return Reply(
                    "protocol", "通道協定：\(entry.transport.rawValue)。", [try store.status(id)],
                    protocolMode: entry.transport.rawValue)
            }
            try store.setProtocol(id, to: mode)
            return Reply(
                "protocol_set", "通道協定已設為 \(mode.rawValue)。", [try store.status(id)], protocolMode: mode.rawValue)
        default: throw VPNError.invalidArguments
        }
    }

    /// Website data is cleared only for a connection that remembers its sign-in, and only when it is not in use.
    private func forgetLogin(_ entry: Endpoint) throws {
        guard entry.rememberLogin else { return }
        _ = try store.forgetIdentifier(entry.id)
        try clear(entry.id)
    }
}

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

/// The exit status of the login program in its add mode, for the program and for the one that started it.
package enum AddExit: Int32 {
    case added = 0, failed = 1, cancelled = 2, existing = 3, timedOut = 4, limit = 5, busy = 6
}

extension AddResult {
    /// Nil when the dialog asks again.
    package var exit: AddExit? {
        switch self {
        case .added: .added
        case .existing: .existing
        case .limit: .limit
        case .invalid: nil
        }
    }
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
        // CFFIXED_USER_HOME decides where the settings are: without it the dialog could write to other settings
        // than the ones this process reads.
        let names = ["HOME", "CFFIXED_USER_HOME", "TMPDIR", "LANG", "LOGNAME", "USER", "__CF_USER_TEXT_ENCODING"]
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
        let status = AddExit(rawValue: process.terminationStatus)
        switch status {
        case .added, .existing:
            // What the program printed is in the pipe by now. Waiting for the end of the stream could last longer
            // than the program, when a child of it still holds the stream open.
            let descriptor = output.fileHandleForReading.fileDescriptor
            _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
            var buffer = [UInt8](repeating: 0, count: 256)
            let count = max(0, read(descriptor, &buffer, buffer.count))
            let id = String(decoding: buffer[..<count], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            guard id.wholeMatch(of: /vpn_[a-f0-9]{16}/) != nil else { return .unavailable }
            return status == .added ? .added(id) : .existing(id)
        case .cancelled: return .cancelled
        case .timedOut: return .timedOut
        case .limit: return .limit
        case .busy: return .busy
        case .failed, nil: return .unavailable
        }
    }
}

/// Clears the website data of a connection. The lock is the one that keeps connections from starting.
typealias Clear = @Sendable (String, Lease) throws -> Void

/// The program that clears ends itself as well: the process that started it can be gone, and it holds the lock.
package enum AlarmedClearing {
    static let seconds = 40
    /// For the first moment of the program. A signal ends it also when it is stuck, and the time does not follow the
    /// clock of the computer.
    package static func begin() {
        keepToItself(STDIN_FILENO)
        signal(SIGALRM, SIG_DFL)
        // A program can be started with the signal held back. Then the alarm would never end this one.
        var alarms = sigset_t()
        sigemptyset(&alarms)
        sigaddset(&alarms, SIGALRM)
        sigprocmask(SIG_UNBLOCK, &alarms, nil)
        alarm(UInt32(seconds))
    }

    /// The lock is the standard input of the program. Nothing the program starts gets it: the lock is free when this
    /// program has ended, whatever it started.
    package static func keepToItself(_ descriptor: Int32) {
        let flags = fcntl(descriptor, F_GETFD)
        if flags >= 0 { _ = fcntl(descriptor, F_SETFD, flags | FD_CLOEXEC) }
    }
}

/// Runs the login program to clear the website data of one connection, for a limited time.
struct Clearer: Sendable {
    let executable: URL
    /// The whole time until the caller has its answer. Longer than the 30 seconds the program gives the clearing, and
    /// below the 60 seconds a client waits by default.
    var limit: Duration = .seconds(AlarmedClearing.seconds)
    /// How long a program that was asked to end may take before it is ended by force, and how long the end by force
    /// may take.
    var grace: Duration = .seconds(1)
    /// When the program is asked to end, and when it is ended by force. Both lie inside the limit.
    var askAfter: Duration { limit - grace * 2 }
    var forceAfter: Duration { limit - grace }

    /// Returns when the data is cleared. Nothing is known about the data when it throws.
    func run(_ id: String, holding lock: Lease) throws {
        let process = Process()
        process.executableURL = executable
        process.arguments = ["--forget", id]
        // The program holds the lock as well. Should this process be ended now, no connection starts before the
        // clearing is over.
        process.standardInput = lock.handOver()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }
        do { try process.run() } catch {
            lock.takeBack()
            throw VPNError.unavailable
        }
        func ends(within time: Duration) -> Bool {
            guard ended.wait(timeout: .now() + time / .seconds(1)) == .success else { return false }
            lock.takeBack()
            return true
        }
        if !ends(within: askAfter) {
            process.terminate()
            if !ends(within: grace) {
                // Only a program that still runs: the number of one that has ended can belong to another program.
                // Between this look and the signal a moment is left in which the program can end, which Foundation
                // gives no way to close.
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                _ = ends(within: grace)
            }
            throw VPNError.unavailable
        }
        guard process.terminationReason == .exit, process.terminationStatus == 0 else { throw VPNError.unavailable }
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
        Reply("unavailable", "新增連線的視窗無法開啟，或沒有正常結束。請用 vpn_list 確認目前的連線，並確認 Che VPN 已完整安裝。", error: true)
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
                "remember_enabled", "這組連線已啟用記住登入，實際期限依登入網站規定。", current(id),
                preference: "remember")
        case .forget:
            try afterClearing(id) { try store.remember(id, enabled: false) }
            return Reply("forgotten", "這組連線已停用記住登入。", current(id), preference: "private")
        case .remove:
            try afterClearing(id) { try store.remove(id, cleared: true) }
            return Reply("removed", "已移除連線設定。")
        case .protocolMode:
            guard let mode else {
                return Reply(
                    "protocol", "通道協定：\(entry.transport.rawValue)。", [try store.status(id)],
                    protocolMode: entry.transport.rawValue)
            }
            try store.setProtocol(id, to: mode)
            return Reply(
                "protocol_set", "通道協定已設為 \(mode.rawValue)。", current(id), protocolMode: mode.rawValue)
        default: throw VPNError.invalidArguments
        }
    }

    /// Clears the website data when the connection remembers its sign-in, then writes the change, all while no
    /// connection can start. The preference is read once the lock is held: a value read before could be out of
    /// date, and the website data would stay behind. The change is one write: with two, another program could
    /// switch remembering on in between and make the second one fail.
    private func afterClearing(_ id: String, write: () throws -> Void) throws {
        try store.whileIdle(id) { entry, lock in
            if entry.rememberLogin { try clear(id, lock) }
            try write()
        }
    }

    /// The status for a reply after a change was written. The change stands even when the connection is gone by now.
    private func current(_ id: String) -> [Status] { (try? store.status(id)).map { [$0] } ?? [] }
}

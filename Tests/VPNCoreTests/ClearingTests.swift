import Foundation
import MCP
import Testing

@testable import VPNCore

private let products = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent(".build/debug")

private func code(_ result: CallTool.Result) -> String? {
    if case .string(let value)? = result.structuredContent?.objectValue?["code"] { return value }
    return nil
}

/// A temporary home directory, and the settings in it as the programs of Che VPN find them.
private final class Home: Sendable {
    let url: URL
    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-clearing-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: url.appendingPathComponent("Library/Application Support"), withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: url) }
    var settings: URL { url.appendingPathComponent("Library/Application Support/che-vpn") }
    var store: Store { Store(directory: settings) }
    var environment: [String: String] { ["HOME": url.path, "CFFIXED_USER_HOME": url.path, "PATH": "/usr/bin:/bin"] }

    func script(_ name: String, _ body: String) throws -> URL {
        let file = url.appendingPathComponent(name)
        try Data("#!/bin/sh\n\(body)\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        return file
    }
    /// The lock that keeps connections from starting is free, at the latest after a moment: for a program that ends by
    /// itself.
    func settled(_ id: String) async -> Bool { await wait { (try? store.reserveCheck(id)) != nil } }
    func has(_ name: String) -> Bool { FileManager.default.fileExists(atPath: url.appendingPathComponent(name).path) }
    func wait(_ limit: Duration = .seconds(60), until done: () -> Bool) async -> Bool {
        let end = ContinuousClock.now.advanced(by: limit)
        while !done() {
            if ContinuousClock.now >= end { return false }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }
}

// spec-example: mcp-tools / the server ends while website data is being cleared
@Test(arguments: ["forget", "remove"]) func theClearingProgramKeepsTheLockWhenTheServerIsKilled(command: String) async throws {
    let home = try Home()
    let store = home.store
    let item = try store.add("https://vpn.example.org/portal")
    let other = try store.add("https://other.example.org/")
    try store.remember(item.id, enabled: true)
    try store.setProtocol(other.id, to: .pulse)
    // The real program, with a stand-in beside it for the one that clears.
    let program = home.url.appendingPathComponent("che-vpn")
    try FileManager.default.copyItem(at: products.appendingPathComponent("che-vpn").resolvingSymlinksInPath(), to: program)
    _ = try home.script(
        "che-vpn-login", "echo \"$*\" >\"$HOME/asked\"; touch \"$HOME/started\"; n=0; while [ ! -e \"$HOME/go\" ] && [ $n -lt 2400 ]; do sleep 0.05; n=$((n+1)); done")
    let process = Process()
    process.executableURL = program
    process.arguments = [command, item.id]
    process.environment = home.environment
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    defer { FileManager.default.createFile(atPath: home.url.appendingPathComponent("go").path, contents: nil) }
    #expect(await home.wait { home.has("started") })
    kill(process.processIdentifier, SIGKILL)
    process.waitUntilExit()
    #expect(try String(contentsOf: home.url.appendingPathComponent("asked"), encoding: .utf8) == "--forget \(item.id)\n")
    // Nobody is there to write the change. Nothing starts as long as the data is being cleared.
    #expect(throws: VPNError.busy) { try store.request(.connect, id: other.id) }
    let check = API(store: store, launch: { _ in }, preflight: { _, _ in })
    #expect(code(await check.call("vpn_check", ["profile_id": .string(other.id)])) == "busy")
    FileManager.default.createFile(atPath: home.url.appendingPathComponent("go").path, contents: nil)
    #expect(await home.settled(other.id))
    // The settings tell that the change was not made, and the same request completes it.
    #expect(try store.read().endpoints.first { $0.id == item.id }?.rememberLogin == true)
    // The same command again, with the same programs. The stand-in ends at once now.
    let again = Process()
    again.executableURL = program
    again.arguments = [command, item.id]
    again.environment = home.environment
    again.standardOutput = FileHandle.nullDevice
    again.standardError = FileHandle.nullDevice
    try again.run()
    again.waitUntilExit()
    #expect(again.terminationReason == .exit && again.terminationStatus == 0)
    let entry = try store.read().endpoints.first { $0.id == item.id }
    #expect(command == "forget" ? entry?.rememberLogin == false && entry?.askOnFirstLogin == false : entry == nil)
}

// spec-example: mcp-tools / the website data is gone
@Test(arguments: ["forget", "remove"], [true, false])
func theRealLoginProgramClearsTheWebsiteData(command: String, stored: Bool) async throws {
    let home = try Home()
    let store = home.store
    let item = try store.add("https://vpn.example.org/portal")
    let other = try store.add("https://other.example.org/")
    for id in [item.id, other.id] { try store.remember(id, enabled: true) }
    // Where WebKit keeps the data of this program, one directory for each connection.
    let data = home.url.appendingPathComponent("Library/WebKit/che-vpn-login/WebsiteDataStore")
    func directory(_ entry: Endpoint) -> URL { data.appendingPathComponent(entry.key.uuidString.lowercased()) }
    for entry in stored ? [item, other] : [other] {
        let cookies = directory(entry).appendingPathComponent("Cookies")
        try FileManager.default.createDirectory(at: cookies, withIntermediateDirectories: true)
        try Data("signed in".utf8).write(to: cookies.appendingPathComponent("Cookies.binarycookies"))
    }
    let process = Process()
    process.executableURL = products.appendingPathComponent("che-vpn")
    process.arguments = [command, item.id]
    process.environment = home.environment
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
    #expect(!FileManager.default.fileExists(atPath: directory(item).path))
    #expect(FileManager.default.fileExists(atPath: directory(other).appendingPathComponent("Cookies/Cookies.binarycookies").path))
    let entry = try store.read().endpoints.first { $0.id == item.id }
    #expect(command == "forget" ? entry?.rememberLogin == false && entry?.askOnFirstLogin == false : entry == nil)
}

// spec-example: mcp-tools / the clearing program does not end
@Test(arguments: ["hangs", "does not stop when asked to", "fails", "is ended by a signal", "is not there"])
func aClearingThatDoesNotSucceedLeavesTheSettings(how: String) async throws {
    let home = try Home()
    let store = home.store
    let item = try store.add("https://vpn.example.org/portal")
    let other = try store.add("https://other.example.org/")
    try store.remember(item.id, enabled: true)
    // What the stand-in starts itself does not get its standard input, which is the lock.
    // Ignoring the request comes first: on a busy computer the request can arrive before anything else was done.
    let pid = (how.contains("not stop") ? "trap '' TERM; " : "") + "echo $$ >'\(home.url.path)/pid'; "
    let program = try home.script(
        "clear",
        pid
            + [
                "hangs": "exec sleep 60",
                "does not stop when asked to": "n=0; while [ $n -lt 1200 ]; do sleep 0.05 </dev/null; n=$((n+1)); done",
                "fails": "exit 1", "is ended by a signal": "kill -KILL $$",
            ][how, default: "exit 0"])
    let clearer = Clearer(
        executable: how == "is not there" ? home.url.appendingPathComponent("absent") : program,
        limit: .seconds(how.contains("not stop") || how == "hangs" ? 12 : 60), grace: .seconds(4))
    // Asked to end after 4 seconds, ended by force after 8, answered within 12. Seconds, not parts of one: the
    // stand-in has to be running before it is asked, also on a busy computer.
    #expect(clearer.limit == .seconds(60) || (clearer.askAfter == .seconds(4) && clearer.forceAfter == .seconds(8)))
    for tool in ["vpn_forget", "vpn_remove"] {
        let api = API(store: store, launch: { _ in }, clear: { try clearer.run($0, holding: $1) })
        let start = ContinuousClock.now
        #expect(code(await api.call(tool, ["profile_id": .string(item.id)])) == "unavailable", "\(tool)")
        let time = ContinuousClock.now - start
        #expect(time < .seconds(30), "\(tool)")
        // What the call itself took. One that ends when asked is answered before the end by force would come; one
        // that ignores the request is answered after the end by force, and inside the limit.
        if how == "hangs" { #expect(time >= .seconds(4) && time < .seconds(8), "\(tool) \(time)") }
        if how.contains("not stop") { #expect(time >= .seconds(8) && time < .seconds(12), "\(tool) \(time)") }
        #expect(try store.read().endpoints.first { $0.id == item.id }?.rememberLogin == true, "\(tool)")
        if how != "is not there" {
            let text = try String(contentsOf: home.url.appendingPathComponent("pid"), encoding: .utf8)
            let child = try #require(Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)))
            let left = kill(child, 0) == 0
            #expect(!left, "\(tool)")
            // A stand-in that is left over does not stay behind.
            if left { kill(child, SIGKILL) }
        }
    }
    // Other connections can be used again.
    #expect(try store.request(.connect, id: other.id).launch != nil)
}

// spec-example: mcp-tools / a clearing nobody waits for
@Test func theRealLoginProgramEndsItselfWhenItIsStuck() async throws {
    let home = try Home()
    let store = home.store
    let item = try store.add("https://vpn.example.org/portal")
    try store.remember(item.id, enabled: true)
    // Something holds the settings, so the program is stuck before it looks at the website data. Nobody ends it.
    let settings = try Lease(home.settings.appendingPathComponent("control.lock"))
    var lock: Lease? = try Lease(home.settings.appendingPathComponent("check.lock"))
    // Started with the alarm signal held back, as a program can be: the alarm still ends it. This process stays, which
    // changes nothing: the program never looks at the one that started it.
    let path = products.appendingPathComponent("che-vpn-login").path
    var actions: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&actions)
    defer { posix_spawn_file_actions_destroy(&actions) }
    posix_spawn_file_actions_adddup2(&actions, try #require(lock).descriptor, STDIN_FILENO)
    for descriptor in [STDOUT_FILENO, STDERR_FILENO] {
        posix_spawn_file_actions_addopen(&actions, descriptor, "/dev/null", O_WRONLY, 0)
    }
    var attributes: posix_spawnattr_t?
    posix_spawnattr_init(&attributes)
    defer { posix_spawnattr_destroy(&attributes) }
    var held = sigset_t()
    sigemptyset(&held)
    sigaddset(&held, SIGALRM)
    posix_spawnattr_setsigmask(&attributes, &held)
    posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_CLOEXEC_DEFAULT))
    let arguments = [path, "--forget", item.id].map { strdup($0) } + [nil]
    let environment = home.environment.map { strdup($0.key + "=" + $0.value) } + [nil]
    defer { (arguments + environment).forEach { free($0) } }
    var pid: pid_t = 0
    let start = ContinuousClock.now
    // Without a program there is nothing to wait for, and no number to send a signal to.
    try #require(posix_spawn(&pid, path, &actions, &attributes, arguments, environment) == 0)
    try #require(pid > 0)
    _ = lock?.handOver()
    lock = nil
    // spec-example: mcp-tools / the lock stays with the program that clears
    // The running program has marked its standard input, which carries the lock: read from outside.
    #expect(await home.wait(.seconds(30)) { marked(pid, STDIN_FILENO) == true }, "the mark on the standard input")
    var status: Int32 = 0
    let ended = await home.wait(.seconds(50)) { waitpid(pid, &status, WNOHANG) == pid }
    let time = ContinuousClock.now - start
    if !ended {
        kill(pid, SIGKILL)
        waitpid(pid, &status, 0)
    }
    // Ended by a signal, and the signal is the alarm.
    #expect(ended && status & 0x7f == SIGALRM, "\(status)")
    #expect(time > .seconds(38) && time < .seconds(50), "\(time)")
    settings.release()
    #expect(await home.settled(item.id))
}

// spec-example: mcp-tools / a signal for the program that clears
@Test func noSignalIsSentToAProgramThatWasCollected() throws {
    let input = open("/dev/null", O_RDONLY)
    defer { close(input) }
    let running = try #require(Child(URL(fileURLWithPath: "/bin/sleep"), ["30"], input: input))
    #expect(running.end(by: .now) == nil)
    #expect(running.signal(SIGTERM))
    #expect(running.end() == .signalled(SIGTERM))
    #expect(!running.signal(SIGKILL))
    let done = try #require(Child(URL(fileURLWithPath: "/usr/bin/true"), [], input: input))
    #expect(done.end() == .exited(0))
    #expect(!done.signal(SIGTERM))
    #expect(Child(URL(fileURLWithPath: "/nowhere/absent"), [], input: input) == nil)
}

/// Whether an open file of another program of this user is marked as not passed on. Nil when it cannot be read.
private func marked(_ pid: pid_t, _ descriptor: Int32) -> Bool? {
    var info = vnode_fdinfo()
    let size = Int32(MemoryLayout<vnode_fdinfo>.size)
    guard proc_pidfdinfo(pid, descriptor, PROC_PIDFDVNODEINFO, &info, size) == size else { return nil }
    return info.pfi.fi_status & UInt32(PROC_FP_CLEXEC) != 0
}

// spec-example: mcp-tools / fixed limit of the clearing
@Test func theClearingHasFortySeconds() {
    let clearer = Clearer(executable: URL(fileURLWithPath: "/usr/bin/true"))
    #expect(clearer.askAfter == .seconds(38))
    #expect(clearer.forceAfter == .seconds(39))
    #expect(clearer.limit == .seconds(40))
    #expect(AlarmedClearing.seconds == 40)
}

// spec-example: mcp-tools / the lock stays with the program that clears
@Test func whatTheClearingProgramStartsDoesNotGetTheLock() throws {
    var ends: [Int32] = [0, 0]
    #expect(pipe(&ends) == 0)
    defer { ends.forEach { close($0) } }
    #expect(fcntl(ends[0], F_GETFD) & FD_CLOEXEC == 0)
    AlarmedClearing.keepToItself(ends[0])
    #expect(fcntl(ends[0], F_GETFD) & FD_CLOEXEC != 0)
    #expect(fcntl(ends[1], F_GETFD) & FD_CLOEXEC == 0)
}

// spec-example: mcp-tools / remembering is switched on again and again during a removal
@Test func rememberingSwitchedOnAtAnyMomentDoesNotStopARemoval() async throws {
    let home = try Home()
    let store = home.store
    let current = Current()
    let switching = Task.detached {
        let other = home.store
        while !Task.isCancelled {
            if let id = current.id, (try? other.remember(id, enabled: true)) != nil { current.count(id) }
        }
    }
    defer { switching.cancel() }
    // The clearing waits until remembering was switched on once more for this connection: in every round the other
    // program is writing while the removal runs. A removal in two writes is caught by chance, not in every round:
    // nothing of this test lies between the two writes.
    let api = API(
        store: store, launch: { _ in },
        clear: { id, _ in
            let before = current.written(id)
            let end = ContinuousClock.now.advanced(by: .seconds(20))
            while current.written(id) == before, ContinuousClock.now < end { usleep(200) }
            if current.written(id) == before { throw VPNError.unavailable }
        })
    for round in 1...60 {
        let item = try store.add("https://vpn.example.org/portal")
        try store.remember(item.id, enabled: true)
        current.id = item.id
        #expect(code(await api.call("vpn_remove", ["profile_id": .string(item.id)])) == "removed", "round \(round)")
        #expect(try store.read().endpoints.isEmpty, "round \(round)")
    }
}
private final class Current: @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?
    private var writes: [String: Int] = [:]
    var id: String? {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
    func written(_ id: String) -> Int { lock.withLock { writes[id, default: 0] } }
    func count(_ id: String) { lock.withLock { writes[id, default: 0] += 1 } }
}

// spec-example: mcp-tools / a management tool while a connection checks the version
@Test func aVersionCheckOfVpnConnectConcernsOnlyItsOwnConnection() async throws {
    let home = try Home()
    let store = home.store
    let connecting = try store.add("https://vpn.example.org/portal")
    let other = try store.add("https://other.example.org/")
    try store.setProtocol(connecting.id, to: .pulse)
    // The check of vpn_connect itself, held open until the other calls are answered.
    let check = Gate()
    let api = API(
        store: store, launch: { _ in },
        preflight: { _, _ in
            check.enter()
            while !check.isOpen { try await Task.sleep(for: .milliseconds(10)) }
        },
        clear: { _, _ in })
    let connect = Task { await api.call("vpn_connect", ["profile_id": .string(connecting.id)]) }
    defer { check.open() }
    #expect(await home.wait { check.entered })
    #expect(try store.read().session?.phase == .checkingPulse)
    for tool in ["vpn_forget", "vpn_remove"] {
        #expect(code(await api.call(tool, ["profile_id": .string(connecting.id)])) == "busy", "\(tool)")
    }
    try store.remember(other.id, enabled: true)
    #expect(code(await api.call("vpn_forget", ["profile_id": .string(other.id)])) == "forgotten")
    try store.remember(other.id, enabled: true)
    #expect(code(await api.call("vpn_remove", ["profile_id": .string(other.id)])) == "removed")
    // The check was running all that time, and the connection goes on after it.
    #expect(try store.read().session?.phase == .checkingPulse)
    check.open()
    #expect((await connect.value).isError != true)
}
private final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var inside = false
    private var opened = false
    var entered: Bool { lock.withLock { inside } }
    var isOpen: Bool { lock.withLock { opened } }
    func enter() { lock.withLock { inside = true } }
    func open() { lock.withLock { opened = true } }
}

// spec-example: mcp-tools / the login program before its dialog opens
@Test(arguments: [(true, AddOutcome.busy, AddExit.busy), (false, .unavailable, .failed)])
func theLoginProgramReportsBeforeItOpensADialog(open: Bool, outcome: AddOutcome, exit: AddExit) async throws {
    let home = try Home()
    let login = products.appendingPathComponent("che-vpn-login").resolvingSymlinksInPath().path
    // Both reasons are there before the program starts, so it opens no window here. It is ended if it does anyway.
    let program = try home.script(
        "add", "export HOME='\(home.url.path)' CFFIXED_USER_HOME='\(home.url.path)'; '\(login)' \"$@\" & p=$!\n"
            + "(sleep 30; kill -KILL $p) >/dev/null 2>&1 & g=$!\nwait $p; s=$?; kill $g; echo $s >'\(home.url.path)/status'; exit $s")
    let lease = open ? try AddEntry.lock(home.store) : nil
    if open {
        #expect(lease != nil)
    } else {
        // Settings that others can read are not used.
        try FileManager.default.createDirectory(at: home.settings, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home.settings.path)
    }
    #expect(await AddLauncher(executable: program, wait: .seconds(40)).run() == outcome)
    withExtendedLifetime(lease) {}
    // Its own exit status: a crash, or the end by force of a program that shows a window, is unavailable too.
    let status = try String(contentsOf: home.url.appendingPathComponent("status"), encoding: .utf8)
    #expect(status.trimmingCharacters(in: .whitespacesAndNewlines) == String(exit.rawValue))
}

// spec-example: mcp-tools / outcome of a submitted address
@Test func theDialogAndTheServerAgreeOnTheExitStatus() async throws {
    let home = try Home()
    let id = "vpn_0123456789abcdef"
    let rows: [(AddResult, AddOutcome)] = [(.added(id), .added(id)), (.existing(id), .existing(id)), (.limit, .limit)]
    for (result, outcome) in rows {
        let status = try #require(result.exit)
        let program = try home.script("add-\(status.rawValue)", "echo \(id); exit \(status.rawValue)")
        #expect(await AddLauncher(executable: program, wait: .seconds(40)).run() == outcome)
    }
    #expect(AddResult.invalid.exit == nil)
}

// spec-example: mcp-tools / reasons an address is not accepted
@Test func theReasonsInTheDialogAreTheRulesOfTheValidation() {
    let long = "https://vpn.example.org/" + String(repeating: "a", count: 2048)
    /// A host name of this length, in parts of at most fifty characters.
    func name(_ length: Int) -> String {
        let end = ".example.org"
        var parts: [String] = []
        var left = length - end.count
        while left > 50 { parts.append(String(repeating: "a", count: 49)); left -= 50 }
        return (parts + [String(repeating: "b", count: left)]).joined(separator: ".") + end
    }
    #expect(name(253).utf8.count == 253 && name(254).utf8.count == 254)
    // One rule names the account, the parameters and the fragment. It is compared whole.
    let last = "不能含有帳號、密碼、問號之後的參數或 # 之後的片段。"
    let rows: [(reason: String, refused: [String], accepted: String)] = [
        ("網址要以 https:// 開頭", ["http://vpn.example.org/", "vpn.example.org", ""], "https://vpn.example.org/"),
        ("最長 2048 個字元", [long], String(long.prefix(2048))),
        ("主機要寫完整名稱", ["https://vpn/"], "https://vpn.example.org/"),
        ("全長最多 253 個字元", ["https://\(name(254))/"], "https://\(name(253))/"),
        ("每一段最多 63 個", ["https://\(String(repeating: "a", count: 64)).example.org/"], "https://\(String(repeating: "a", count: 63)).example.org/"),
        ("不能是空的", ["https://vpn..example.org/", "https://vpn.example.org./", "https://.example.org/"], "https://vpn.example.org/"),
        ("最後一段不能以數字開頭", ["https://vpn.example.1a/", "https://vpn.example.123/"], "https://vpn.1a.example/"),
        (
            "只能有英文字母、數字、點與連字號", ["https://vpn_a.example.org/", "https://入口.example.org/"],
            "https://vpn-a1.example.org/"
        ),
        ("也不能以連字號開頭或結尾", ["https://-vpn.example.org/", "https://vpn-.example.org/"], "https://v-p-n.example.org/"),
        ("也可以用 IPv4 位址", ["https://10.0.0.300/", "https://10.0.1/", "https://[::1]/"], "https://10.0.0.1/"),
        ("要在 1 到 65535 之間", ["https://vpn.example.org:0/", "https://vpn.example.org:65536/"], "https://vpn.example.org:65535/"),
        ("前面不能補 0", ["https://vpn.example.org:0443/"], "https://vpn.example.org:443/"),
        ("路徑只能有英文字母、數字與 . _ ~ - /", ["https://vpn.example.org/a%20b", "https://vpn.example.org/入口"], "https://vpn.example.org/a1._~-/b"),
        ("不能有連續的 /", ["https://vpn.example.org/a//b"], "https://vpn.example.org/a/b"),
        ("也不能有 . 與 .. 這種段落", ["https://vpn.example.org/a/../b", "https://vpn.example.org/./a"], "https://vpn.example.org/a..b"),
        (last, ["https://user:secret@vpn.example.org/", "https://user@vpn.example.org/"], "https://vpn.example.org/user"),
        (last, ["https://vpn.example.org/?next=1"], "https://vpn.example.org/next"),
        (last, ["https://vpn.example.org/#top"], "https://vpn.example.org/top"),
    ]
    // The whole text, so that nothing added to it takes a rule back.
    #expect(
        Endpoint.rules
            == "網址要以 https:// 開頭，最長 2048 個字元。主機要寫完整名稱（例如 vpn.example.org），只能有英文字母、數字、點與連字號，全長最多 253 個字元；"
            + "每一段最多 63 個，不能是空的，也不能以連字號開頭或結尾，最後一段不能以數字開頭。也可以用 IPv4 位址。有連接埠時要在 1 到 65535 之間，前面不能補 0。"
            + "路徑只能有英文字母、數字與 . _ ~ - /，不能有連續的 /，也不能有 . 與 .. 這種段落。不能含有帳號、密碼、問號之後的參數或 # 之後的片段。")
    for row in rows {
        #expect(Endpoint.rules.contains(row.reason), "\(row.reason)")
        for address in row.refused { #expect(throws: VPNError.invalidURL, "\(address)") { try Endpoint(address) } }
        #expect(throws: Never.self, "\(row.accepted)") { try Endpoint(row.accepted) }
    }
}

// spec-example: mcp-tools / a lock after its holder is done
@Test func aLockIsFreeWhenItsHolderIsDone() async throws {
    let home = try Home()
    _ = try home.store.read()
    let file = home.settings.appendingPathComponent("check.lock")
    /// A program has a copy of every open file for an instant while it is started: the same open file, as here.
    func copy(of lease: Lease) -> Int32 { dup(lease.descriptor) }
    func free() -> Bool { (try? Lease(file, wait: false)) != nil }

    var lease: Lease? = try Lease(file, wait: false)
    var other = copy(of: lease!)
    #expect(other >= 0 && !free())
    lease = nil
    #expect(free(), "done, and a program is being started")
    close(other)

    lease = try Lease(file, wait: false)
    other = copy(of: lease!)
    _ = lease!.handOver()
    lease!.release()
    #expect(!free(), "giving it back by hand leaves a lock that was handed over")
    lease = nil
    #expect(!free(), "handed to a program that may still run")
    close(other)
    // Nothing unlocks this one. A program another test is starting has a copy for an instant.
    #expect(await home.wait { free() }, "that program has ended")

    lease = try Lease(file, wait: false)
    other = copy(of: lease!)
    _ = lease!.handOver()
    lease!.takeBack()
    lease = nil
    #expect(free(), "the program it was handed to is known to have ended")
    close(other)
}

// spec-example: mcp-tools / a lock after its holder is done
@Test(arguments: ["exit 0", "exit 1", nil])
func theLockIsTakenBackAfterARealClearing(script: String?) throws {
    let home = try Home()
    let store = home.store
    let item = try store.add("https://vpn.example.org/portal")
    let file = home.settings.appendingPathComponent("check.lock")
    func free() -> Bool { (try? Lease(file, wait: false)) != nil }
    // Without a program, the start itself fails.
    let program = home.url.appendingPathComponent("clear")
    if let script {
        try Data("#!/bin/sh\n\(script)\n".utf8).write(to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: program.path)
    }
    var other: Int32 = -1
    defer { close(other) }
    try store.whileIdle(item.id) { entry, lock in
        other = dup(lock.descriptor)
        #expect((try? Clearer(executable: program).run(entry.id, holding: lock)) != nil || script != "exit 0")
        // The settings are written now: no connection may start before that.
        #expect(!free(), "before the change is written")
    }
    #expect(free(), "done, although a program is being started")
}

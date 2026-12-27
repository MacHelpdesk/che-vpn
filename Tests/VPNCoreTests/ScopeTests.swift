import CheMCPKit
import Foundation
import Testing

@testable import VPNCore

private let products = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent(".build/debug")

private func scratch() -> (Store, URL) {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-scope-\(UUID().uuidString)")
    return (Store(directory: folder), folder)
}

/// What the state file holds, as it is written there.
private func scopes(_ store: Store, _ index: Int = 0) throws -> [String]? {
    let file = try Data(contentsOf: store.directory.appendingPathComponent("state.json"))
    let whole = try #require(JSONSerialization.jsonObject(with: file) as? [String: Any])
    let entry = try #require((whole["endpoints"] as? [[String: Any]])?[index])
    return try entry["scope"].map { try #require($0 as? [String]) }
}

// spectra-scenario: connection-scope / Texts are offered as a scope
// spectra-scenario: connection-scope / Texts are offered as a scope / texts offered as a scope
@Test func textsOfferedAsAScopeAreStoredOrRefused() throws {
    let many = (1...33).map { "192.0.2.\($0)" }
    // The offered texts and the stored ones (nil: refused).
    let rows: [([String], [String]?)] = [
        (["192.0.2.10"], ["192.0.2.10"]),
        (["192.0.2.10/32"], ["192.0.2.10"]),
        (["198.51.100.0/24", "192.0.2.10"], ["198.51.100.0/24", "192.0.2.10"]),
        (["192.0.2.10", "192.0.2.10/32"], ["192.0.2.10"]),
        (Array(many.prefix(32)), Array(many.prefix(32))),
        (many, nil), ([], nil), (["192.0.2.10/24"], nil), (["0.0.0.0/0"], nil), (["64.0.0.0/7"], nil),
        (["192.0.2.0/33"], nil), (["192.0.2.0/024"], nil), (["192.0.2.010"], nil), (["192.0.2"], nil),
        (["127.0.0.1"], nil), (["224.0.0.1"], nil), (["2001:db8::1"], nil), (["host.example.org"], nil),
        (["global", "192.0.2.10"], nil), (["192.0.2.10", "host.example.org"], nil),
        // Shapes a person can type by accident.
        ([""], nil), (["192.0.2.10/"], nil), (["/24"], nil), (["192.0.2.0/24/24"], nil), (["192.0.2.10 "], nil),
        (["192.0.2.0/-1"], nil), (["192.0.2.0/+24"], nil), (["192.0.2.256"], nil), (["0.0.0.1"], nil),
        (["１９２.0.2.10"], nil), (["192.0.2.0/99999999999999999999"], nil),
    ]
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let id = try store.add("https://vpn.example.org/").id
    for (offered, stored) in rows {
        try store.setScope(id, to: ["203.0.113.7"])
        if let stored {
            try store.setScope(id, to: offered)
            #expect(try scopes(store) == stored, "\(offered)")
        } else {
            #expect(throws: VPNError.invalidScope, "\(offered)") { try store.setScope(id, to: offered) }
            #expect(try scopes(store) == ["203.0.113.7"], "\(offered)")
        }
    }
    try store.setScope(id, to: nil)
    #expect(try store.read().endpoints[0].scope == nil)
    #expect(throws: VPNError.notFound) { try store.setScope("vpn_0000000000000000", to: nil) }
}

@Test func anEntryCoversItsAddresses() throws {
    let scope = try Scope(["192.0.2.10", "198.51.100.0/24", "64.0.0.0/8"])
    #expect(scope.ranges == [0xc000_020a...0xc000_020a, 0xc633_6400...0xc633_64ff, 0x4000_0000...0x40ff_ffff])
}

// spectra-scenario: connection-scope / The state file is read
// spectra-scenario: connection-scope / The state file is read / stored scopes
@Test func aStoredScopeThatCannotBeReadIsReportedAndKept() throws {
    let rows: [(String?, String?)] = [
        (nil, nil), (#"["192.0.2.10"]"#, "limited"), ("[]", "unreadable"), ("null", "unreadable"),
        (#""192.0.2.10""#, "unreadable"), (#"["host.example.org"]"#, "unreadable"),
        (#"["192.0.2.10",7]"#, "unreadable"), (#"{"later":["192.0.2.10"]}"#, "unreadable"),
    ]
    for (stored, shown) in rows {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try store.read()
        let file = folder.appendingPathComponent("state.json")
        let part = stored.map { #","scope":"# + $0 } ?? ""
        let text = #"{"endpoints":[{"key":"\#(UUID().uuidString)","url":"https:\/\/vpn.example.org\/"\#(part)}]}"#
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        func kept() throws -> String? {
            let whole = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
            let entry = try #require((whole["endpoints"] as? [[String: Any]])?.first)
            return try entry["scope"].map {
                String(
                    decoding: try JSONSerialization.data(withJSONObject: $0, options: [.fragmentsAllowed]), as: UTF8.self)
            }
        }
        let status = try #require(store.snapshot(store.read()).first)
        #expect(status.scope?.rawValue == shown, "\(stored ?? "no key")")
        _ = try store.named(status.id, "Lab")
        #expect(try store.snapshot(store.read()).first?.scope?.rawValue == shown, "\(stored ?? "no key")")
        #expect(try kept() == stored, "\(stored ?? "no key")")
        try store.setScope(status.id, to: ["192.0.2.11"])
        #expect(try kept() == #"["192.0.2.11"]"#)
        try store.setScope(status.id, to: nil)
        #expect(try kept() == nil)
    }
}

// spectra-scenario: connection-scope / A scope is set in each state
// spectra-scenario: connection-scope / A scope is set in each state / setting a scope in each state
@Test func aScopeIsSetOnlyWhileTheConnectionIsNotInUse() throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let id = try store.add("https://vpn.example.org/").id
    func enter(_ state: VPNState) throws {
        try store.update { value in
            value.endpoints[0].scope = nil
            value.session = state == .disconnected
                ? nil
                : Session(
                    id: id, run: UUID(), created: Date(), state: state, failure: state == .failed ? .timeout : nil)
        }
    }
    for state in [VPNState.disconnected, .failed] {
        try enter(state)
        try store.setScope(id, to: ["192.0.2.10"])
        #expect(try store.status(id).state == .disconnected)
        #expect(try scopes(store) == ["192.0.2.10"])
    }
    // Nothing changes: the failure is still there to be read.
    try enter(.failed)
    try store.setScope(id, to: nil)
    #expect(try store.status(id).failure == .timeout)
    for state in [VPNState.connecting, .authenticationRequired, .connected, .reconnecting, .disconnecting] {
        try enter(state)
        #expect(throws: VPNError.busy, "\(state)") { try store.setScope(id, to: ["192.0.2.10"]) }
        #expect(throws: VPNError.busy, "\(state)") { try store.setScope(id, to: nil) }
        // Also for a text that would be refused: what the person has to do first is to disconnect.
        #expect(throws: VPNError.busy, "\(state)") { try store.setScope(id, to: ["host.example.org"]) }
        #expect(try scopes(store) == nil)
    }
}

@Test func aScopeSurvivesOtherWrites() throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let id = try store.add("https://vpn.example.org/").id
    try store.setScope(id, to: ["192.0.2.10"])
    _ = try store.named(id, "Lab")
    try store.setProtocol(id, to: .pulse)
    try store.remember(id, enabled: true)
    _ = try store.add("https://other.example.org/")
    _ = try store.request(.connect, id: id)
    #expect(try scopes(store) == ["192.0.2.10"])
}

// spectra-scenario: connection-scope / A client lists the connections and reads the guidance
// spectra-scenario: connection-scope / A client lists the connections and reads the guidance / scope in the replies
@Test func aReplySaysThatAScopeIsLimitedAndNotToWhat() async throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let api = API(store: store, launch: { _ in })
    _ = try store.add("https://vpn.example.org/")
    let limited = try store.add("https://other.example.org/").id
    try store.setScope(limited, to: ["192.0.2.10"])
    for (tool, arguments) in [("vpn_list", [:]), ("vpn_status", ["profile_id": .string(limited)])] as [(String, [String: Value])] {
        let reply = await api.call(tool, arguments)
        guard case .text(let text, _, _)? = reply.content.first else {
            Issue.record("no text")
            continue
        }
        #expect(text.contains(limited))
        // The whole reply: every content item and the structured content.
        let whole = "\(reply)" + String(decoding: try JSONEncoder().encode(reply.structuredContent), as: UTF8.self)
        #expect(whole.contains(limited) && !whole.contains("192.0.2"))
        guard case .array(let items)? = reply.structuredContent?.objectValue?["profiles"] else {
            Issue.record("no profiles")
            continue
        }
        let shown = items.map { $0.objectValue?["scope"] }
        #expect(shown == (tool == "vpn_list" ? [nil, .string("limited")] : [.string("limited")]))
    }
    #expect(!Operation.allCases.contains { "\($0.tool.inputSchema)".contains("scope") })
    let guidance = Command.instructions
    for part in ["scope", "limited", "unreadable", "che-vpn scope", "只有本人"] {
        #expect(guidance.contains(part), "\(part)")
    }
}

@Test func theFailureOfAScopeSaysWhereToChangeIt() {
    let failure = Failure.scopeUnavailable
    #expect(NextAction.forStatus(.failed, phase: .unknown, failure: failure) == .review)
    #expect(failure.message.contains("che-vpn scope"))
}

// spectra-scenario: connection-scope / The command is run on a temporary profile
// spectra-scenario: connection-scope / The command is run on a temporary profile / terminal output of scope
@Test func theTerminalCommandScopeShowsAndChangesTheScope() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-scope-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: home) }
    let store = Store(directory: home.appendingPathComponent("Library/Application Support/che-vpn"))
    try FileManager.default.createDirectory(
        at: home.appendingPathComponent("Library/Application Support"), withIntermediateDirectories: true)
    let id = try store.add("https://vpn.example.org/").id
    func run(_ arguments: [String]) throws -> (out: String, err: String, status: Int32) {
        let process = Process()
        // Files and not pipes: a program that hangs is met by the time limit, not by a read that never ends.
        let files = ["out", "err"].map { home.appendingPathComponent($0) }
        for file in files { try Data().write(to: file) }
        let handles = try files.map { try FileHandle(forWritingTo: $0) }
        process.executableURL = products.appendingPathComponent("che-vpn")
        process.arguments = arguments
        process.environment = ["HOME": home.path, "CFFIXED_USER_HOME": home.path, "PATH": "/usr/bin:/bin"]
        process.standardOutput = handles[0]
        process.standardError = handles[1]
        process.standardInput = FileHandle.nullDevice
        try process.run()
        process.waitForEnd()
        let said = try files.map { String(decoding: try Data(contentsOf: $0), as: UTF8.self) }
        return (said[0], said[1], process.terminationStatus)
    }
    // The program must have found the connection of the temporary home before anything is changed.
    try #require(try run(["list"]).out.contains(id))
    let both = "198.51.100.0/24\n192.0.2.10\n"
    let rows: [([String], String, Int32)] = [
        ([id], "global\n", 0),
        ([id, "198.51.100.0/24", "192.0.2.10/32"], both, 0),
        ([id], both, 0),
        ([id, "host.example.org"], "", 1),
        ([id], both, 0),
        ([id, "global"], "global\n", 0),
        ([id], "global\n", 0),
        ([], "", 1),
        (["vpn_0000000000000000"], "", 1),
    ]
    for (arguments, printed, status) in rows {
        let result = try run(["scope"] + arguments)
        #expect(result.out == printed, "\(arguments)")
        #expect(result.status == status, "\(arguments)")
        #expect(result.err.isEmpty == (status == 0), "\(arguments)")
        #expect(!result.err.contains("host.example.org"))
        if arguments.contains("host.example.org") { #expect(result.err.contains(Scope.rules)) }
    }
    // What cannot be read is not called global.
    try store.update { $0.endpoints[0].scope = Scope(stored: .array([])) }
    let unread = try run(["scope", id])
    #expect(unread.out.isEmpty && unread.status == 1 && unread.err.contains("讀不出來"))
}

// spectra-scenario: connection-scope / The same addresses are set again
// spectra-scenario: connection-scope / The same addresses are set again / scopes that cover the same addresses
@Test func theSameAddressesAreTheSameScope() throws {
    // What the file holds, what is set, and what is shown.
    let rows: [([String], [String], String)] = [
        (["192.0.2.10/32", "192.0.2.10"], ["192.0.2.10"], "192.0.2.10"),
        (["192.0.2.10", "198.51.100.0/24"], ["198.51.100.0/24", "192.0.2.10"], "192.0.2.10\n198.51.100.0/24"),
        (["198.51.100.0/24"], ["198.51.100.0/25", "198.51.100.128/25"], "198.51.100.0/24"),
        (["198.51.100.0/24"], ["198.51.100.0/24", "198.51.100.7"], "198.51.100.0/24"),
    ]
    for (held, offered, shown) in rows {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = try store.add("https://vpn.example.org/").id
        try store.update { value in
            value.endpoints[0].scope = Scope(stored: .array(held.map { .string($0) }))
            value.session = Session(id: id, run: UUID(), created: Date(), state: .failed, failure: .timeout)
        }
        // With a space at the end, a file that is written again is seen.
        let file = folder.appendingPathComponent("state.json")
        try Data((String(decoding: try Data(contentsOf: file), as: UTF8.self) + " ").utf8).write(to: file)
        let before = try Data(contentsOf: file)
        #expect(try store.setScope(id, to: offered) == shown)
        #expect(try Data(contentsOf: file) == before, "\(offered)")
        #expect(try store.status(id).failure == .timeout)
        #expect(try store.scopeText(id) == shown)
        // One address less is another scope.
        try store.setScope(id, to: ["198.51.100.0/25"])
        #expect(try store.status(id).state == .disconnected)
    }
}

@Test func settingAScopeAnswersWithWhatWasSet() throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let id = try store.add("https://vpn.example.org/").id
    #expect(try store.setScope(id, to: ["198.51.100.0/24", "192.0.2.10/32"]) == "198.51.100.0/24\n192.0.2.10")
    #expect(try store.setScope(id, to: nil) == "global")
}

/// Fills the state file with a scope that cannot be read, up to `room` bytes below `limit`.
private func fill(_ store: Store, to limit: Int, room: Int = 0) throws {
    let file = store.directory.appendingPathComponent("state.json")
    func write(_ count: Int) throws {
        let whole = try #require(
            JSONSerialization.jsonObject(with: Data(contentsOf: file), options: [.mutableContainers]) as? NSMutableDictionary)
        let entry = try #require((whole["endpoints"] as? [NSMutableDictionary])?.first)
        entry["scope"] = String(repeating: "x", count: count)
        try JSONSerialization.data(withJSONObject: whole).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
    try write(0)
    try write(limit - room - (try Data(contentsOf: file)).count)
    try #require(try Data(contentsOf: file).count == limit - room)
}

// spectra-scenario: connection-scope / A write would make the file too large
// spectra-scenario: connection-scope / A write would make the file too large / size of the state file
@Test func settingsThatGrowTooLargeAreRefused() throws {
    for (room, fits) in [(300, true), (0, false)] {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = try store.add("https://vpn.example.org/").id
        let second = try store.add("https://other.example.org/").id
        _ = try store.named(first, "Laboratory")
        try fill(store, to: Store.settings, room: room)
        let file = folder.appendingPathComponent("state.json")
        let before = try Data(contentsOf: file)
        if fits {
            try store.setScope(second, to: ["192.0.2.10"])
            #expect(try scopes(store, 1) == ["192.0.2.10"])
        } else {
            #expect(throws: VPNError.storageFull) { try store.setScope(second, to: ["192.0.2.10"]) }
            #expect(try Data(contentsOf: file) == before)
            // What makes the settings smaller is always done.
            _ = try store.named(first, "Lab")
            #expect(try store.status(first).name == "Lab")
        }
        #expect(try store.read().endpoints.count == 2)
    }
}

// spectra-scenario: connection-scope / A connection is ended while the file is full
// spectra-scenario: connection-scope / A connection is ended while the file is full / a session in a full file
@Test func aFullFileDoesNotKeepAConnectionUp() throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    _ = try store.add("https://vpn.example.org/")
    let id = try store.add("https://other.example.org/").id
    try fill(store, to: Store.settings)
    let worker = try store.attach(try #require(try store.request(.connect, id: id).launch))
    #expect(try worker.change(.connected))
    #expect(try store.status(id).state == .connected)
    #expect(try store.request(.disconnect, id: id).status.state == .disconnecting)
    #expect(try worker.shouldStop())
    #expect(try worker.change(.failed, failure: .networkCleanup, gatewayErrorType: 4_294_967_295, endedBy: .sessionReplaced))
    #expect(try store.status(id).state == .failed)
    #expect(try store.status(id).failure == .networkCleanup)
}

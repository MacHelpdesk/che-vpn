import CheMCPKit
import Foundation
import Testing

@testable import VPNCore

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

/// Writes a state file as another program could: `scope` is put in as it is, for the first connection.
private func plant(_ store: Store, scope: String, name: String? = nil, failure: String? = nil) throws -> [String] {
    let ids = try ["https://vpn.example.org/", "https://other.example.org/"].map { try store.add($0).id }
    try store.update { value in
        value.endpoints[0].scope = Scope(stored: .string("PLACE"))
        value.endpoints[1].name = name
        if let failure {
            value.session = Session(id: ids[1], run: UUID(), created: Date(), state: .failed, failure: .timeout)
            value.session?.failureCode = failure
        }
    }
    let file = store.directory.appendingPathComponent("state.json")
    let text = String(decoding: try Data(contentsOf: file), as: UTF8.self)
    try Data(text.replacingOccurrences(of: "\"PLACE\"", with: scope).utf8).write(to: file)
    return ids
}

private func size(_ store: Store) throws -> Int {
    try Data(contentsOf: store.directory.appendingPathComponent("state.json")).count
}

/// A state file with less than 100 bytes left, filled up with `unit` in the scope of the first connection.
private func full(_ store: Store, _ open: String, _ unit: String, _ close: String, failure: String? = nil) throws -> [String] {
    let ids = try plant(store, scope: open + unit + close, name: " \u{1}Lab", failure: failure)
    let file = store.directory.appendingPathComponent("state.json")
    let text = String(decoding: try Data(contentsOf: file), as: UTF8.self)
    let more = (Store.largest - text.utf8.count) / unit.utf8.count
    try Data(
        text.replacingOccurrences(of: open + unit + close, with: open + String(repeating: unit, count: more + 1) + close).utf8
    ).write(to: file)
    try #require((Store.largest - 100...Store.largest).contains(try size(store)))
    return ids
}

// spectra-scenario: connection-scope / A write would make the file too large
// spectra-scenario: connection-scope / A write would make the file too large / what a full file holds
@Test func aWriteThatDoesNotFitLeavesOutWhatCannotBeRead() throws {
    // How the file is filled, and the scope after a write that needs more room.
    for (open, unit, close, kept) in [
        ("\"", "/", "\"", nil), ("[", "1e15,", "1]", nil), ("[", "\"192.0.2.10/32\",", "\"192.0.2.10\"]", ["192.0.2.10/32"]),
    ] as [(String, String, String, [String]?)] {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let ids = try full(store, open, unit, close, failure: "codeFromANewerVersion")
        let state = kept == nil ? ScopeState.unreadable : .limited
        #expect(try store.status(ids[0]).scope == state)
        #expect(try store.status(ids[1]).failure == .unrecognized)
        // More than what is left of the file, by what the rules accept. A name leaves the session as it is.
        let name = String(repeating: "名", count: 40)
        _ = try store.named(ids[1], name)
        #expect(try store.status(ids[1]).failure == .unrecognized)
        let texts = (1...32).map { "192.0.2.\($0)" }
        try store.setScope(ids[1], to: texts)
        // From the file, not from what this process knows.
        #expect(try size(store) < 5000)
        #expect(try store.read().endpoints.map(\.name) == [nil, name])
        #expect(try scopes(store, 1) == texts)
        #expect(try store.status(ids[0]).scope == state)
        if let kept { #expect(try scopes(store) == kept) }
    }
}

// spectra-scenario: connection-scope / A write would make the file too large
/// The code of another version is what fills the file.
@Test func aFailureCodeOfAnyLengthDoesNotKeepTheFileFull() throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let ids = try plant(store, scope: "[\"192.0.2.10/32\"]", name: "Lab", failure: "codeFromANewerVersion")
    let file = store.directory.appendingPathComponent("state.json")
    let text = String(decoding: try Data(contentsOf: file), as: UTF8.self)
    let long = String(repeating: "x", count: Store.largest - text.utf8.count)
    try Data(text.replacingOccurrences(of: "\"codeFromANewerVersion\"", with: "\"\(long)\"").utf8).write(to: file)
    #expect(try store.status(ids[1]).failure == .unrecognized)
    for n in 1...3 { _ = try store.add("https://more\(n).example.org/portal") }
    #expect(try size(store) < 5000 && store.read().endpoints.count == ids.count + 3)
    #expect(try store.status(ids[1]).failure == .unrecognized)
}

/// A write that fits changes nothing about how the file is written.
@Test func aWriteThatFitsKeepsTheFormOfTheFile() throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let id = try store.add("https://vpn.example.org/").id
    _ = try store.named(id, "Lab")
    let text = String(decoding: try Data(contentsOf: folder.appendingPathComponent("state.json")), as: UTF8.self)
    #expect(text.contains("https:\\/\\/vpn.example.org\\/"))
}

/// Of the reasons a clean-up failed after the end of a session, only those that are shown are kept without room.
@Test func anEndedCodeThatIsNotShownIsKeptWhileThereIsRoom() throws {
    for (code, room, after) in [
        ("codeFromANewerVersion", true, "codeFromANewerVersion"), ("codeFromANewerVersion", false, nil),
        ("sessionReplaced", false, "sessionReplaced"),
    ] as [(String, Bool, String?)] {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let ids = try plant(store, scope: "[]", failure: "networkCleanup")
        try store.update { value in
            value.session?.endedCode = code
            value.endpoints[0].scope = Scope(stored: .string(String(repeating: "x", count: room ? 10 : Store.largest)))
        }
        _ = try store.named(ids[1], "Lab")
        #expect(try store.read().session?.endedCode == after)
        #expect(try store.status(ids[1]).failure == .networkCleanup)
    }
}

/// The reply about a refused start is about that start, whatever happens to the connection right after it.
@Test func aRefusedStartIsReportedAsItWasWritten() throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let id = try plant(store, scope: "[]")[0]
    let run = try #require(try store.request(.connect, id: id).launch)
    let refused = try #require(try store.refuseUnreadable(run))
    try store.setScope(id, to: nil)
    #expect(refused.id == id && refused.state == .failed && refused.failure == .scopeUnavailable)
    #expect(refused.scope == .unreadable)

    // The same for a gateway that refused the negotiation.
    try store.setProtocol(id, to: .pulse)
    let other = try #require(try store.request(.connect, id: id).launch)
    let failed = try #require(try store.completeCheck(other, failure: .pulseNegotiation))
    try store.setScope(id, to: ["192.0.2.10"])
    #expect(failed.state == .failed && failed.failure == .pulseNegotiation)
    #expect(try store.status(id).failure == nil)

    // A start that was cancelled, and whose connection is gone, was not refused: the caller says it was cancelled.
    let next = try #require(try store.request(.connect, id: id).launch)
    #expect(try store.refuseUnreadable(next) == nil)
    #expect(try store.cancelPending(next))
    try store.remove(id)
    #expect(try store.refuseUnreadable(next) == nil)
}

/// Every state of a session is written with a full file, the longest one as well.
@Test func aFullFileDoesNotKeepAConnectionUp() throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let id = try full(store, "\"", "/", "\"")[1]
    #expect(try size(store) == Store.largest)
    let worker = try store.attach(try #require(try store.request(.connect, id: id).launch))
    #expect(try worker.change(.connected))
    #expect(try store.status(id).state == .connected)
    #expect(try store.request(.disconnect, id: id).status.state == .disconnecting)
    #expect(try worker.shouldStop())
    #expect(try worker.change(.failed, failure: .networkCleanup, gatewayErrorType: 4_294_967_295, endedBy: .sessionReplaced))
    #expect(try store.status(id).state == .failed)
    #expect(try store.status(id).failure == .networkCleanup)
    #expect(try store.status(id).endedBy == .sessionReplaced)
}

/// What the rules accept always fits: the largest of everything, for as many connections as there can be.
@Test func theLargestSettingsFit() throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    // 80 code points of four bytes each: letters outside the first plane with a mark outside it.
    let name = String(repeating: "\u{20000}\u{1D165}", count: 40)
    #expect(name.utf8.count == 320 && ProfileName.shown(name) != nil)
    let scope = try Scope((0..<32).map { "223.255.\(200 + $0).128/25" })
    let host = "https://vpn.example.org:65535/"
    let path = String(repeating: "a/", count: (2048 - host.count - 4) / 2)
    try store.update { value in
        for index in 0..<64 {
            var entry = try Endpoint(host + path + String(format: "%04d", index))
            entry.name = name
            entry.scope = scope
            entry.loginPreference = false
            entry.selectedProtocol = .pulse
            value.endpoints.append(entry)
        }
    }
    let id = try #require(try store.read().endpoints.last?.id)
    let run = try #require(try store.request(.connect, id: id, borrowing: true).launch)
    try store.update { $0.session?.loan = Loan(opened: true, ids: (0..<Loan.limit).map { _ in Loan.identifier() }) }
    #expect(try store.completeCheck(run, failure: nil) != nil)
    let worker = try store.attach(run)
    #expect(try worker.change(.failed, failure: .networkCleanup, gatewayErrorType: .max, endedBy: .sessionReplaced))
    #expect(try size(store) <= Store.largest)
    let kept = try store.read()
    #expect(kept.endpoints.count == 64 && kept.endpoints.allSatisfy { $0.scope == scope && $0.name == name })
}

private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9e37_79b9_7f4a_7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        return z ^ (z >> 31)
    }
}

/// Whatever a readable file holds, every write leaves a readable one, and no unreadable scope becomes global.
@Test func everyReadableFileStaysReadable() throws {
    let pieces = ["/", "\\/", "\\u0001", "\\n", "é", "漢", "x", "\\\"", "\u{2028}", "\\ud83d\\ude00"]
    let numbers = ["1e15", "1", "-0", "1.5", "1e300", "0.1", "null", "true", "[]", "{}", "\"/\""]
    for seed in UInt64(1)...30 {
        var random = Seeded(state: seed)
        let room = Int.random(in: 1000...260_000, using: &random)
        var scope = ""
        if Bool.random(using: &random) {
            let piece = [pieces.randomElement(using: &random)!, pieces.randomElement(using: &random)!].joined()
            scope = "\"" + String(repeating: piece, count: room / piece.utf8.count) + "\""
        } else {
            let piece = numbers.randomElement(using: &random)! + "," + numbers.randomElement(using: &random)!
            scope = "[" + Array(repeating: piece, count: room / (piece.utf8.count + 1)).joined(separator: ",") + "]"
        }
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let failure = "code" + String(repeating: "/", count: Int.random(in: 0...500, using: &random))
        let input: Comment = "seed \(seed), scope of \(scope.utf8.count) bytes that starts with \(scope.prefix(24))"
        do {
            let ids = try plant(store, scope: scope, failure: failure)
            #expect(try size(store) <= Store.largest, input)
            #expect(try store.status(ids[0]).scope == .unreadable, input)
            for _ in 0..<2 {
                switch Int.random(in: 0..<4, using: &random) {
                case 0: 
                    let index = Int.random(in: 0...1, using: &random)
                    _ = try store.named(ids[index], "Lab \(index)")
                case 1: try store.setScope(ids[1], to: ["192.0.2.10"])
                case 2: try store.setProtocol(ids[1], to: .pulse)
                default: try store.setScope(ids[1], to: nil)
                }
                #expect(try size(store) <= Store.largest, input)
                #expect(try store.status(ids[0]).scope == .unreadable, input)
            }
        } catch { Issue.record(error, input) }
    }
}

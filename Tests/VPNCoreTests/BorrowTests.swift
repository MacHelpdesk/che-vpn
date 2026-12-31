import Foundation
import CheMCPKit
import Testing

@testable import VPNCore

/// No other VPN client, whatever runs on the computer the tests run on.
private let quiet = Network(read: { Surroundings(services: [], routes: []) }, addresses: { _ in nil })

private struct Bench {
    let store: Store
    let folder: URL
    let api: API
    let id: String
    let other: String

    init(
        launch: @escaping @Sendable (UUID) throws -> Void = { _ in },
        preflight: @escaping API.Preflight = { _, _ in }
    ) throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = Store(directory: folder)
        api = API(store: store, launch: launch, preflight: preflight, network: quiet)
        id = try store.add("https://vpn.example.org/portal").id
        other = try store.add("https://other.example.org/").id
    }

    func remove() { try? FileManager.default.removeItem(at: folder) }

    func call(_ tool: String, _ args: [String: Value]? = nil) async -> [String: Value] {
        await api.call(tool, args ?? ["profile_id": .string(id)]).structuredContent?.objectValue ?? [:]
    }
    func giveBack(_ borrow: Value?) async -> [String: Value] { await call("vpn_return", ["borrow_id": borrow ?? "none"]) }

    /// What the login program does. The worker holds its lock for as long as it is kept.
    func attach() throws -> Worker {
        let run = try #require(try store.read().session?.run)
        return try store.attach(run)
    }

    /// Writes the state file as a version that does not know borrows does: what it does not know is gone.
    func writeAsAnOlderVersion() throws {
        let file = folder.appendingPathComponent("state.json")
        var state = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        var session = try #require(state["session"] as? [String: Any])
        #expect(session.removeValue(forKey: "loan") != nil)
        state["session"] = session
        try JSONSerialization.data(withJSONObject: state).write(to: file)
    }
}

private func status(_ reply: [String: Value]) -> [String: Value] {
    guard case .array(let items)? = reply["profiles"] else { return [:] }
    return items.first?.objectValue ?? [:]
}

// spectra-scenario: stored-state / A session is read
// spectra-scenario: stored-state / A session is read / borrows in the state file
// spec-example: stored-state / borrows in the state file
@Test func borrowsThatCannotBeReadAreNoBorrows() throws {
    let rows: [(String?, Int, Bool)] = [
        (nil, 0, false), (#"{"opened":true,"ids":["bor_0123456789abcdef"]}"#, 1, true),
        (#"{"opened":true,"ids":["https://vpn.example.org"]}"#, 0, false),
        (#"{"opened":true,"ids":7}"#, 0, false), (#"{"opened":"yes","ids":["bor_0123456789abcdef"]}"#, 0, false),
        (#"{"opened":true,"ids":[]}"#, 0, false),
        (#"{"opened":true,"ids":["bor_0123456789abcdef","bor_0123456789abcdef"]}"#, 0, false),
        (#""text""#, 0, false),
    ]
    for (index, row) in rows.enumerated() {
        let bench = try Bench()
        defer { bench.remove() }
        try bench.store.update {
            $0.session = Session(id: bench.id, run: UUID(), created: Date(), state: .connected, phase: .online)
        }
        let file = bench.folder.appendingPathComponent("state.json")
        var text = try String(contentsOf: file, encoding: .utf8)
        if let loan = row.0 {
            text = text.replacingOccurrences(of: #""session":{"#, with: #""session":{"loan":\#(loan),"#)
            #expect(text.contains(loan))
        }
        try Data(text.utf8).write(to: file)
        let session = try #require(try bench.store.read().session, "row \(index + 1)")
        #expect((session.loan?.ids.count ?? 0) == row.1, "row \(index + 1)")
        #expect((session.loan?.opened ?? false) == row.2, "row \(index + 1)")
    }
}

// spectra-scenario: mcp-tools / A client borrows a connection
// spectra-scenario: mcp-tools / A client borrows a connection / borrowing in each state
// spec-example: mcp-tools / borrowing in each state
@Test func borrowingRecordsABorrowOnlyForASessionInUse() async throws {
    struct Row {
        let before: String, code: String
        let count: Int
        let opened: Bool?
    }
    let rows = [
        Row(before: "disconnected", code: "borrow_pending", count: 1, opened: true),
        Row(before: "connected", code: "borrowed", count: 1, opened: false),
        Row(before: "sign-in", code: "borrow_pending", count: 1, opened: false),
        Row(before: "reconnecting", code: "borrow_pending", count: 1, opened: false),
        Row(before: "disconnecting", code: "in_progress", count: 0, opened: nil),
        Row(before: "failed", code: "retry_required", count: 0, opened: nil),
        Row(before: "other", code: "busy", count: 0, opened: nil),
        Row(before: "no window", code: "failed", count: 0, opened: nil),
        Row(before: "full", code: "borrow_limit", count: 64, opened: false),
    ]
    for row in rows {
        let blocked = row.before == "no window"
        let bench = try Bench(launch: { _ in if blocked { throw VPNError.unavailable } })
        defer { bench.remove() }
        var worker: Worker?
        if row.before != "disconnected" && !blocked {
            _ = await bench.call("vpn_connect", ["profile_id": .string(row.before == "other" ? bench.other : bench.id)])
            worker = try bench.attach()
            switch row.before {
            case "connected", "other": try worker?.change(.connected)
            case "reconnecting": try worker?.change(.reconnecting)
            case "disconnecting": try worker?.change(.disconnecting)
            case "failed": try worker?.change(.failed, failure: .timeout)
            case "full":
                try worker?.change(.connected)
                for _ in 0..<64 { _ = await bench.call("vpn_borrow") }
            default: break
            }
        }
        let reply = await bench.call("vpn_borrow")
        #expect(reply["code"] == .string(row.code), "\(row.before)")
        let borrowed = row.code.hasPrefix("borrow") && row.code != "borrow_limit"
        #expect((reply["borrow_id"] != nil) == borrowed, "\(row.before)")
        if borrowed {
            let text = if case .string(let s)? = reply["borrow_id"] { s } else { "" }
            #expect(text.wholeMatch(of: /bor_[a-f0-9]{16}/) != nil, "\(row.before)")
        }
        let shown = status(await bench.call("vpn_status"))["borrows"]
        #expect(shown == (row.count == 0 ? nil : .int(row.count)), "\(row.before)")
        // What the file holds, not only what a status shows: a borrow nobody was told about must not stay.
        #expect((try bench.store.read().session?.loan?.ids.count ?? 0) == row.count, "\(row.before)")
        if let opened = row.opened {
            #expect((try bench.store.read().session?.loan?.opened ?? false) == opened, "\(row.before)")
        }
        withExtendedLifetime(worker) {}
    }
}

// spectra-scenario: mcp-tools / A borrow is returned
// spectra-scenario: mcp-tools / A borrow is returned / returning a borrow
// spec-example: mcp-tools / returning a borrow
@Test func returningDisconnectsOnlyWhatWasOpenedToBeBorrowed() async throws {
    enum Step { case borrow, connect, reconnect, up, end, older, giveBack }
    let rows: [(steps: [Step], returned: Int, code: String, state: String)] = [
        ([.borrow, .up], 0, "returned_disconnecting", "disconnecting"),
        // The window is open and the person has not signed in.
        ([.borrow], 0, "returned_disconnecting", "disconnecting"),
        ([.borrow, .up, .borrow], 0, "returned", "connected"),
        ([.borrow, .up, .borrow, .giveBack], 1, "returned_disconnecting", "disconnecting"),
        ([.connect, .up, .borrow], 0, "returned", "connected"),
        ([.borrow, .up, .connect], 0, "returned", "connected"),
        ([.borrow, .up, .reconnect], 0, "returned", "connected"),
        ([.borrow, .up, .end, .connect, .up], 0, "borrow_gone", "connected"),
        ([.borrow, .up, .older], 0, "borrow_gone", "connected"),
        ([.borrow, .up, .older, .borrow], 1, "returned", "connected"),
        ([.borrow, .up, .end], 0, "returned", "disconnected"),
        ([.borrow, .up, .giveBack, .end, .connect, .up], 0, "borrow_gone", "connected"),
    ]
    for (index, row) in rows.enumerated() {
        let bench = try Bench()
        defer { bench.remove() }
        var worker: Worker?
        var borrows: [Value] = []
        for step in row.steps {
            switch step {
            case .borrow: borrows.append(try #require(await bench.call("vpn_borrow")["borrow_id"], "row \(index + 1)"))
            case .connect: _ = await bench.call("vpn_connect")
            case .reconnect: _ = await bench.call("vpn_reconnect")
            case .up: try worker?.change(.connected)
            case .end:
                try worker?.change(.disconnected)
                worker = nil
            case .older: try bench.writeAsAnOlderVersion()
            case .giveBack: _ = await bench.giveBack(borrows.first)
            }
            if worker == nil, step == .borrow || step == .connect { worker = try bench.attach() }
        }
        let reply = await bench.giveBack(borrows[row.returned])
        #expect(reply["code"] == .string(row.code), "row \(index + 1)")
        #expect(reply["error"] == false, "row \(index + 1)")
        #expect(status(await bench.call("vpn_status"))["state"] == .string(row.state), "row \(index + 1)")
        withExtendedLifetime(worker) {}
    }
}

/// Before the login program has taken over there is no worker: the return ends the request itself.
@Test func returningBeforeTheWindowIsThereEndsTheRequest() async throws {
    let bench = try Bench()
    defer { bench.remove() }
    let borrow = await bench.call("vpn_borrow")["borrow_id"]
    let run = try #require(try bench.store.read().session?.run)
    #expect(await bench.giveBack(borrow)["code"] == "returned_disconnecting")
    #expect(try bench.store.status(bench.id).state == .disconnected)
    #expect(throws: VPNError.self) { try bench.store.attach(run) }
}

// spectra-scenario: mcp-tools / A connection is listed
// spectra-scenario: mcp-tools / A connection is listed / borrows in a status
// spec-example: mcp-tools / borrows in a status
@Test func aStatusShowsTheBorrowsOfASessionInUse() async throws {
    for (byPerson, borrows, ended) in [(true, 0, false), (true, 1, false), (false, 2, false), (false, 1, true)] {
        let bench = try Bench()
        defer { bench.remove() }
        var ids: [Value?] = []
        if byPerson { _ = await bench.call("vpn_connect") } else { ids.append(await bench.call("vpn_borrow")["borrow_id"]) }
        let worker = try bench.attach()
        try worker.change(.connected)
        while ids.count < borrows { ids.append(await bench.call("vpn_borrow")["borrow_id"]) }
        if ended { try worker.change(.disconnected) }
        let reply = await bench.call("vpn_status")
        let shown = borrows > 0 && !ended
        #expect(status(reply)["borrows"] == (shown ? .int(borrows) : nil))
        #expect(status(reply)["closes_on_return"] == (shown ? .bool(!byPerson) : nil))
        #expect(!String(describing: reply).contains("bor_"))
    }
}

// spectra-scenario: mcp-tools / The commands are used in a terminal
// spectra-scenario: mcp-tools / The commands are used in a terminal / terminal use of borrow and return
// spec-example: mcp-tools / terminal use of borrow and return
@Test func theTerminalCommandsBorrowAndReturn() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-borrow-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: home) }
    try FileManager.default.createDirectory(
        at: home.appendingPathComponent("Library/Application Support"), withIntermediateDirectories: true)
    let program = Bundle(for: Marker.self).bundleURL.deletingLastPathComponent().appendingPathComponent("che-vpn")
    // No connection is named here that any settings could hold: nothing can be opened, whichever home is used.
    let rows: [([String], Int32, String?)] = [
        (["borrow"], 1, nil), (["borrow", "vpn_0000000000000000"], 1, "notFound"), (["return"], 1, nil),
        (["return", "bor_0000000000000000"], 0, "borrow_gone"),
        (["return", "vpn_0000000000000000"], 1, "invalidArguments"),
    ]
    for row in rows {
        let process = Process()
        let output = Pipe()
        process.executableURL = program
        process.arguments = row.0
        process.environment = ["HOME": home.path, "CFFIXED_USER_HOME": home.path, "PATH": "/usr/bin:/bin"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let printed = output.fileHandleForReading.readDataToEndOfFile()
        process.waitForEnd()
        #expect(process.terminationStatus == row.1, "\(row.0)")
        let reply = try? JSONSerialization.jsonObject(with: printed) as? [String: Any]
        #expect(reply?["code"] as? String == row.2, "\(row.0)")
    }
    #expect(Command.usage.contains("che-vpn borrow <id>") && Command.usage.contains("che-vpn return <"))
}

private final class Marker {}

private actor Gate {
    private var open = false
    private var arrived = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var watching: [CheckedContinuation<Void, Never>] = []
    func pass() async {
        arrived = true
        watching.forEach { $0.resume() }
        watching = []
        if !open { await withCheckedContinuation { waiting.append($0) } }
    }
    func reached() async { if !arrived { await withCheckedContinuation { watching.append($0) } } }
    func lift() {
        open = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
}

private final class Launches: @unchecked Sendable {
    private let lock = NSLock()
    private var runs: [UUID] = []
    func note(_ run: UUID) { lock.withLock { runs.append(run) } }
    var count: Int { lock.withLock { runs.count } }
}

// spectra-scenario: mcp-tools / The call that started a session is cancelled
// spectra-scenario: mcp-tools / The call that started a session is cancelled / a cancelled borrow
// spec-example: mcp-tools / a cancelled borrow
@Test func aCancelledBorrowTakesTheStartFromNobodyElse() async throws {
    let rows = [
        ("vpn_borrow", "nothing", false), ("vpn_borrow", "vpn_borrow", true), ("vpn_borrow", "vpn_connect", true),
        ("vpn_connect", "nothing", false), ("vpn_connect", "vpn_borrow", true),
    ]
    for (tool, meanwhile, starts) in rows {
        let gate = Gate()
        let launches = Launches()
        let bench = try Bench(launch: { launches.note($0) }, preflight: { _, _ in await gate.pass() })
        defer { bench.remove() }
        try bench.store.setProtocol(bench.id, to: .pulse)
        let first = Task { await bench.call(tool) }
        await gate.reached()
        if meanwhile != "nothing" { _ = await bench.call(meanwhile) }
        first.cancel()
        await gate.lift()
        let reply = await first.value
        #expect(reply["borrow_id"] == nil, "\(tool) \(meanwhile)")
        if tool == "vpn_borrow" || !starts { #expect(reply["code"] == "cancelled", "\(tool) \(meanwhile)") }
        #expect(launches.count == (starts ? 1 : 0), "\(meanwhile)")
        #expect(try bench.store.status(bench.id).state == (starts ? .connecting : .disconnected), "\(meanwhile)")
        let left = try bench.store.read().session?.loan?.ids.count ?? 0
        #expect(left == (meanwhile == "vpn_borrow" ? 1 : 0), "\(meanwhile)")
    }
}

// spectra-scenario: mcp-tools / Another session takes the place of the borrowed one
// spectra-scenario: mcp-tools / Another session takes the place of the borrowed one / waiting with a borrow
// spec-example: mcp-tools / waiting with a borrow
@Test func aSessionOfSomeoneElseIsNotTheBorrowedOne() async throws {
    let bench = try Bench()
    defer { bench.remove() }
    func wait(_ borrow: Value?) async -> [String: Value] {
        await bench.call(
            "vpn_wait", ["profile_id": .string(bench.id), "timeout_seconds": 1, "borrow_id": borrow ?? "none"])
    }
    let first = await bench.call("vpn_borrow")["borrow_id"]
    #expect(await wait(first)["code"] == "timeout")
    _ = await bench.call("vpn_disconnect")
    let second = await bench.call("vpn_borrow")["borrow_id"]
    let worker = try bench.attach()
    try worker.change(.connected)
    #expect(await wait(second)["code"] == "target_reached")
    let gone = await wait(first)
    #expect(gone["code"] == "borrow_gone" && gone["error"] == true)
    // The same when it happens while the call that borrowed is still opening the window.
    let store = bench.store
    let id = bench.id
    let swapped = API(
        store: store,
        launch: { _ in
            _ = try store.request(.disconnect, id: id)
            _ = try store.request(.connect, id: id)
        }, network: quiet)
    try worker.change(.disconnected)
    let reply = await swapped.call("vpn_borrow", ["profile_id": .string(id)]).structuredContent?.objectValue ?? [:]
    #expect(reply["code"] == "cancelled" && reply["borrow_id"] == nil)
}

/// Cancelled when the window is already open: the borrow nobody was told about ends, and the session with it.
@Test func aBorrowCancelledAfterTheWindowOpenedEnds() async throws {
    let gate = Gate()
    let bench = try Bench()
    defer { bench.remove() }
    let api = API(
        store: bench.store, launch: { _ in }, network: quiet)
    let id = bench.id
    let call = Task {
        await gate.pass()
        return await api.call("vpn_borrow", ["profile_id": .string(id)]).structuredContent?.objectValue ?? [:]
    }
    await gate.reached()
    call.cancel()
    await gate.lift()
    #expect(await call.value["borrow_id"] == nil)
    #expect(try bench.store.read().session?.loan == nil)
    #expect(try bench.store.status(id).state == .disconnected)
}

/// A session that ended is not waited for, although no other one has taken its place.
@Test func aWaitForABorrowedSessionThatEndedStops() async throws {
    let bench = try Bench()
    defer { bench.remove() }
    let borrow = await bench.call("vpn_borrow")["borrow_id"] ?? "none"
    let worker = try bench.attach()
    try worker.change(.disconnected)
    var args: [String: Value] = ["profile_id": .string(bench.id), "timeout_seconds": 1, "borrow_id": borrow]
    #expect(await bench.call("vpn_wait", args)["code"] == "borrow_gone")
    args["target"] = "disconnected"
    #expect(await bench.call("vpn_wait", args)["code"] == "target_reached")
    // The same while the call that borrows is still opening the window.
    let store = bench.store
    let api = API(store: store, launch: { try store.attach($0).change(.disconnected) }, network: quiet)
    let reply = await api.call("vpn_borrow", ["profile_id": .string(bench.id)]).structuredContent?.objectValue ?? [:]
    #expect(reply["code"] == "cancelled" && reply["borrow_id"] == nil)
}

/// The window is open and the borrow recorded, but the settings cannot be read for the reply.
@Test func aBorrowOfAnOpenedWindowIsAlwaysReported() async throws {
    let folder = Launches()
    let bench = try Bench()
    defer { bench.remove() }
    let file = bench.folder.appendingPathComponent("state.json").path
    let api = API(
        store: bench.store,
        launch: {
            folder.note($0)
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file)
        }, network: quiet)
    let reply = await api.call("vpn_borrow", ["profile_id": .string(bench.id)]).structuredContent?.objectValue ?? [:]
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file)
    #expect(folder.count == 1 && reply["code"] == "borrow_pending")
    #expect(await bench.giveBack(reply["borrow_id"])["code"] == "returned_disconnecting")
}

/// A server that was started before an update opens the program of the newer version, which writes a state this one does
/// not know. The caller gets the identifier, and a borrow whose identifier nobody gets is not kept.
@Test(arguments: [false, true]) func aBorrowInAStateOfANewerVersionHasAnOwner(launchFails: Bool) async throws {
    let bench = try Bench()
    defer { bench.remove() }
    let file = bench.folder.appendingPathComponent("state.json")
    let api = API(
        store: bench.store,
        launch: { _ in
            var records = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
            var session = try #require(records["session"] as? [String: Any])
            session["state"] = "fromANewerVersion"
            records["session"] = session
            try JSONSerialization.data(withJSONObject: records).write(to: file)
            if launchFails { throw VPNError.unavailable }
        }, network: quiet)
    let reply = await api.call("vpn_borrow", ["profile_id": .string(bench.id)]).structuredContent?.objectValue ?? [:]
    let left = try bench.store.read().session?.loan?.ids ?? []
    if launchFails { #expect(left.isEmpty && reply["borrow_id"] == nil) } else {
        #expect(reply["code"] == "borrow_pending" && left.map { Value.string($0) } == [reply["borrow_id"]])
        #expect(await bench.giveBack(reply["borrow_id"])["code"] == "unavailable")
    }
}

/// A return of a borrow nobody holds writes nothing, not even an empty file of settings.
@Test func aReturnOfAnUnknownBorrowWritesNothing() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let api = API(store: Store(directory: folder), launch: { _ in })
    let reply = await api.call("vpn_return", ["borrow_id": "bor_0000000000000000"]).structuredContent?.objectValue
    #expect(reply?["code"] == "borrow_gone")
    #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("state.json").path))
}

// spectra-scenario: mcp-tools / A client connects and reads about borrowing
// spectra-scenario: mcp-tools / A client connects and reads about borrowing / guidance about borrowing
// spec-example: mcp-tools / guidance about borrowing
@Test func theServerTellsAClientHowToBorrow() {
    for part in ["vpn_borrow", "vpn_return", "成功或失敗都要", "只歸還自己借的"] {
        #expect(Command.instructions.contains(part), "\(part)")
    }
}

// spectra-scenario: claude-code-plugin / The skill is read
// spectra-scenario: claude-code-plugin / The skill is read / parts of the skill
// spec-example: claude-code-plugin / parts of the skill
@Test func theSkillListsWhatAClientDoesAsksAndLeaves() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    let text = try String(
        contentsOf: root.appendingPathComponent("plugin/skills/vpn-borrow/SKILL.md"), encoding: .utf8)
    let front = try #require(text.components(separatedBy: "\n---\n").first)
    #expect(front.hasPrefix("---\n") && front.contains("\nname: vpn-borrow\n") && !front.contains("allowed-tools"))
    for part in ["**直接做**", "**先問**", "**不做**", "封閉列舉"] { #expect(text.contains(part), "\(part)") }
    let named = Set(text.matches(of: /vpn_[a-z_]+/).map { String($0.output) })
    #expect(named.contains("vpn_borrow") && named.contains("vpn_return"))
    #expect(named.isSubset(of: Set(Operation.allCases.map(\.rawValue))))
}

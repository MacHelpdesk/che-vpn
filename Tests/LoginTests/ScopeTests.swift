import AppKit
import CheMCPKit
import Darwin
import Foundation
import LocalChannel
import Testing

@testable import CheVPNLogin
@testable import NativePulse
@testable import VPNCore

/// The tunnel program, as a thread at the other end of the channel: the real receiver and the real lease. Only the
/// commands of the system are written down instead of run.
private final class Helper: @unchecked Sendable {
    private let lock = NSLock()
    private var log = [String]()
    private var asked = 0
    /// Prefixes another interface has.
    private var taken: Set<String>
    var held: Set<String> {
        get { lock.withLock { taken } }
        set { lock.withLock { taken = newValue } }
    }
    init(held: Set<String> = []) { taken = held }
    var events: [String] { lock.withLock { log } }
    var authorizations: Int { lock.withLock { asked } }
    func note(_ event: String) { lock.withLock { log.append(event) } }
    private let done = DispatchSemaphore(value: 0)
    /// Waits for the thread: it writes its last lines after the other end was answered.
    func ended() -> Bool { authorizations == 0 || done.wait(timeout: .now() + 10) == .success }

    private final class Link: LinkBackend {
        let helper: Helper
        init(_ helper: Helper) { self.helper = helper }
        func address(_ plan: TunnelPlan) throws {}
        func add(_ prefix: String) throws -> Bool {
            if helper.held.contains(prefix) { return false }
            helper.note("add " + prefix)
            return true
        }
        func remove(_ prefix: String) { helper.note("remove " + prefix) }
        func setDNS(_ plan: TunnelPlan) throws { helper.note("DNS") }
        func removeDNS() { helper.note("no DNS") }
    }

    /// What asking for the authorization gives: the channel to the tunnel program.
    func authorize() throws -> Int32 {
        lock.withLock { asked += 1 }
        var pair: [Int32] = [-1, -1]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0 else { throw POSIXError(.EIO) }
        let far = pair[1]
        Thread.detachNewThread {
            // What the sign-in program takes as an interface is a datagram socket, as the real one is.
            let device = socket(AF_UNIX, SOCK_DGRAM, 0)
            if NetworkControl.serve(far, open: { (Link(self), device) }) != 0 { self.note("refused") }
            close(device)
            close(far)
            self.done.signal()
        }
        return pair[0]
    }
}

/// A session whose transport is lost once, or never.
private final class Line: Carrier, @unchecked Sendable {
    private let lock = NSLock()
    private let helper: Helper
    private var losses: Int
    private(set) var compared = [TunnelPlan]()
    /// What happens while the data is carried, and while the session is resumed.
    private let carried: @Sendable () async throws -> Void
    private let resuming: @Sendable () -> Void
    init(
        _ helper: Helper, losses: Int = 0, carried: @escaping @Sendable () async throws -> Void = {},
        resuming: @escaping @Sendable () -> Void = {}
    ) {
        self.helper = helper
        self.losses = losses
        self.carried = carried
        self.resuming = resuming
    }
    func carry(device: Int32, channel: Int32, plan: TunnelPlan) async throws {
        helper.note("carry")
        let lost = lock.withLock {
            losses -= 1
            return losses >= 0
        }
        if lost { throw PulseError.transport }
        try await carried()
    }
    func resumed(matching plan: TunnelPlan) async throws -> Self {
        helper.note("resume")
        lock.withLock { compared.append(plan) }
        resuming()
        return self
    }
}

private func gateway(_ include: [AddressRange] = [], _ exclude: [AddressRange] = []) -> TunnelPlan {
    var plan = TunnelPlan(address: 0x0a18_001f, mtu: 1400, dns: [0x0a18_0001], domains: ["corp.example"])
    plan.include = include
    plan.exclude = exclude
    plan.peer = 0xcb00_7101  // 203.0.113.1
    return plan
}

/// A worker of a connection that was asked for, at the point where the person has signed in.
private func attached(_ store: Store, scope: [String]?) throws -> Worker {
    let id = try store.add("https://vpn.example.org/").id
    try store.setScope(id, to: scope)
    let run = try #require(try store.request(.connect, id: id).launch)
    return try store.attach(run)
}

private func scratch() -> (Store, URL) {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-start-\(UUID().uuidString)")
    return (Store(directory: folder), folder)
}

/// Runs a connection from the settings of the gateway to its end. Returns what the tunnel program did.
private func connect(_ plan: TunnelPlan, scope: [String]?, losses: Int = 0, held: Set<String> = []) async throws -> (Helper, Line, TunnelEvent) {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let worker = try attached(store, scope: scope)
    let helper = Helper(held: held)
    let line = Line(helper, losses: losses)
    let event = await Tunnel.run(worker, session: line, plan: plan, authorize: helper.authorize)
    let ended = await Task.detached { helper.ended() }.value
    #expect(ended)
    return (helper, line, event)
}

// spectra-scenario: connection-scope / The settings of the gateway are narrowed
// spectra-scenario: connection-scope / The settings of the gateway are narrowed / routes of a limited scope
@Test func onlyTheRoutesOfTheScopeAreApplied() async throws {
    func range(_ first: UInt32, _ last: UInt32) -> AddressRange { AddressRange(start: first, end: last) }
    let lower = range(0xc633_6400, 0xc633_647f)
    let upper = range(0xc633_6480, 0xc633_64ff)
    let whole = range(0xc633_6400, 0xc633_64ff)
    let host = "192.0.2.10"
    let block = "198.51.100.0/24"
    let rows: [(TunnelPlan, [String], [String]?)] = [
        (gateway(), [host], ["192.0.2.10/32"]),
        (gateway(), [host, block], ["192.0.2.10/32", block]),
        (gateway([lower]), [block], ["198.51.100.0/25"]),
        (gateway([lower]), [block, host], ["198.51.100.0/25"]),
        (gateway([whole], [upper]), [block], ["198.51.100.0/25"]),
        (gateway(), [block, "198.51.100.7"], [block]),
        (gateway([whole]), [host], nil),
        (gateway([whole], [upper]), ["198.51.100.200"], nil),
        (gateway(), ["203.0.113.1"], nil),
    ]
    for (plan, scope, routes) in rows {
        let (helper, _, result) = try await connect(plan, scope: scope)
        guard let routes else {
            // Nobody was asked to allow anything.
            #expect(helper.authorizations == 0 && helper.events.isEmpty, "\(scope)")
            #expect(result == .failed(.scopeUnavailable, established: false), "\(scope)")
            continue
        }
        #expect(result == .disconnected)
        #expect(
            helper.events == routes.map { "add " + $0 } + ["carry"] + routes.reversed().map { "remove " + $0 }, "\(scope)")
        #expect(helper.authorizations == 1)
    }
}

@Test func aGlobalConnectionIsAppliedWithItsDNS() async throws {
    let (helper, _, result) = try await connect(gateway([AddressRange(start: 0xc633_6400, end: 0xc633_64ff)]), scope: nil)
    #expect(result == .disconnected)
    #expect(helper.events == ["add 198.51.100.0/24", "DNS", "carry", "no DNS", "remove 198.51.100.0/24"])
}

// spectra-scenario: connection-scope / A lost transport comes back
// spectra-scenario: connection-scope / A lost transport comes back / a scope through a loss
@Test func aScopeIsTheSameAfterALoss() async throws {
    let plan = gateway()
    let (helper, line, result) = try await connect(plan, scope: ["192.0.2.10"], losses: 1)
    #expect(result == .disconnected)
    #expect(
        helper.events == [
            "add 192.0.2.10/32", "carry", "remove 192.0.2.10/32", "resume", "add 192.0.2.10/32", "carry",
            "remove 192.0.2.10/32",
        ])
    // What the gateway gave, not what was applied: it gives the same again.
    #expect(line.compared == [plan])
}

// spectra-scenario: connection-scope / The result is larger than what can be applied
// spectra-scenario: connection-scope / The result is larger than what can be applied / size of a narrowed result
@Test func aResultThatCannotBeAppliedFailsBeforeTheAuthorization() async throws {
    // 255 single addresses taken out: 256 ranges are left of a prefix that was one.
    let holes = (0..<255).map { index -> AddressRange in
        let address = UInt32(0x0a00_0001) + UInt32(index) * 2
        return AddressRange(start: address, end: address)
    }
    let (many, _, result) = try await connect(gateway([], holes), scope: ["10.0.0.0/8"])
    #expect(result == .disconnected)
    #expect(many.events.filter { $0.hasPrefix("add ") }.count > 256)
    #expect(!many.events.contains("add 10.0.0.1/32"))

    // Prefixes of 65536 addresses without the first and the last one take 30 routes each; the last range takes 4.
    var wide = (0..<34).map { index -> AddressRange in
        let first = UInt32(0x0a00_0000) + UInt32(index) << 17
        return AddressRange(start: first + 1, end: first + 65534)
    }
    wide.append(AddressRange(start: 0x0af0_0001, end: 0x0af0_000f))
    let (full, _, applied) = try await connect(gateway(wide), scope: ["10.0.0.0/8"])
    #expect(applied == .disconnected)
    #expect(full.authorizations == 1 && full.events.filter { $0.hasPrefix("add ") }.count == 1024)

    wide.append(AddressRange(start: 0x0af1_0001, end: 0x0af1_0001))
    let (none, _, refused) = try await connect(gateway(wide), scope: ["10.0.0.0/8"])
    #expect(none.authorizations == 0 && none.events.isEmpty)
    #expect(refused == .failed(.configurationFailed, established: false))
}

/// The mark of a limited connection arrives at the tunnel program: without it, this would look connected.
@Test func aLimitedConnectionWithoutARouteIsNotConnected() async throws {
    let (helper, _, result) = try await connect(gateway(), scope: ["192.0.2.10"], held: ["192.0.2.10/32"])
    #expect(result == .failed(.configurationFailed, established: false))
    #expect(helper.events == ["refused"])
    let (_, _, global) = try await connect(
        gateway([AddressRange(start: 0xc633_6400, end: 0xc633_64ff)]), scope: nil, held: ["198.51.100.0/24"])
    #expect(global == .disconnected)
}

// spectra-scenario: connection-scope / Other interfaces hold the prefixes of the scope
// spectra-scenario: connection-scope / Other interfaces hold the prefixes of the scope / prefixes held by other interfaces
@Test func aLimitedConnectionWithoutARouteAfterALossFails() async throws {
    let one = "192.0.2.10/32"
    let two = "198.51.100.0/24"
    // What others hold at the set-up and when the network comes back, the routes then, and how it ends.
    let rows: [(Set<String>, Set<String>, [String], TunnelEvent)] = [
        ([], [one], [two], .disconnected), ([], [one, two], [], .failed(.configurationFailed, established: true)),
        ([two], [], [one, two], .disconnected),
    ]
    for (first, later, routes, end) in rows {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let worker = try attached(store, scope: ["192.0.2.10", "198.51.100.0/24"])
        let helper = Helper(held: first)
        let line = Line(helper, losses: 1, resuming: { helper.held = later })
        let event = await Tunnel.run(worker, session: line, plan: gateway(), authorize: helper.authorize)
        let ended = await Task.detached { helper.ended() }.value
        #expect(ended && event == end)
        let after = helper.events.drop { $0 != "resume" }
        #expect(after.filter { $0.hasPrefix("add ") } == routes.map { "add " + $0 })
        #expect(after.filter { $0.hasPrefix("remove ") }.count == routes.count)
    }
}

// spectra-scenario: connection-scope / A connection is ended while the file is full
// spectra-scenario: connection-scope / A connection is ended while the file is full / a session in a full file
@Test func aConnectionIsEndedWithAFullFile() async throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    // The scope of another connection fills the file to the last byte.
    _ = try store.add("https://other.example.org/")
    try store.update { $0.endpoints[0].scope = Scope(stored: .string("PLACE")) }
    let id = try store.add("https://vpn.example.org/").id
    let file = folder.appendingPathComponent("state.json")
    let text = String(decoding: try Data(contentsOf: file), as: UTF8.self)
    let filling = String(repeating: "/", count: Store.largest - text.utf8.count + "PLACE".count)
    try Data(text.replacingOccurrences(of: "PLACE", with: filling).utf8).write(to: file)
    #expect(try Data(contentsOf: file).count == Store.largest)

    let worker = try store.attach(try #require(try store.request(.connect, id: id).launch))
    let helper = Helper()
    let line = Line(
        helper,
        carried: {
            #expect(try store.status(id).state == .connected)
            #expect(try store.request(.disconnect, id: id).status.state == .disconnecting)
            // Ended by the request, not by this.
            try await Task.sleep(for: .seconds(30))
            Issue.record("the tunnel stayed up")
        })
    let range = AddressRange(start: 0xc633_6400, end: 0xc633_64ff)
    let event = await Tunnel.run(worker, session: line, plan: gateway([range]), authorize: helper.authorize)
    let ended = await Task.detached { helper.ended() }.value
    #expect(ended && event == .disconnected)
    #expect(helper.events == ["add 198.51.100.0/24", "DNS", "carry", "no DNS", "remove 198.51.100.0/24"])
    #expect(try worker.change(.disconnected))
    #expect(try store.status(id).state == .disconnected)
}

/// Starts the sign-in program of a connection, up to the first question to the person, and answers it with "cancel".
/// Returns the titles of what was shown, and the status afterwards.
@MainActor
private func startSignIn(scope: Scope?, installed: @escaping () -> Bool) throws -> ([String], Status) {
    _ = NSApplication.shared
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let id = try store.add("https://vpn.example.org/").id
    try store.update { $0.endpoints[0].scope = scope }
    let worker = try store.attach(try #require(try store.request(.connect, id: id).launch))
    var shown = [String]()
    var ends = 0
    let controller = LoginController(
        worker, installed: installed,
        show: {
            shown.append($0.messageText)
            return .alertThirdButtonReturn
        }, quit: { ends += 1 })
    controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    #expect(ends == 1)
    return (shown, try store.status(id))
}

private let question = "要在這台 Mac 記住這組 VPN 的登入狀態嗎？"

// spectra-scenario: connection-scope / The sign-in program starts
// spectra-scenario: connection-scope / The sign-in program starts / start by scope
@MainActor
@Test func onlyAConnectionWhoseScopeCanBeReadStarts() throws {
    let limited = try Scope(["192.0.2.10"])
    let unreadable = Scope(stored: .array([]))
    // The scope, whether the tunnel program is there, and the failure (nil: goes on, and the person is asked).
    let rows: [(Scope?, Bool, Failure?)] = [
        (nil, true, nil), (limited, true, nil), (unreadable, true, .scopeUnavailable),
        (nil, false, .helperUnavailable), (limited, false, .helperUnavailable), (unreadable, false, .scopeUnavailable),
    ]
    for (scope, there, failure) in rows {
        var looked = 0
        let (shown, status) = try startSignIn(scope: scope) {
            looked += 1
            return there
        }
        #expect(status.failure == failure && status.state == (failure == nil ? .disconnected : .failed))
        // The scope comes before the look at the tunnel program, and both before the question.
        #expect(looked == (failure == .scopeUnavailable ? 0 : 1))
        #expect(shown.count == 1 && (shown.first == question) == (failure == nil))
    }
}

// spectra-scenario: connection-scope / The sign-in program looks for the tunnel program
// spectra-scenario: connection-scope / The sign-in program looks for the tunnel program / answers of a tunnel program
@MainActor
@Test func onlyATunnelProgramThatTakesTheSameSettingsIsUsed() throws {
    let products = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent(".build/debug")
    #expect(Tunnel.check(products.appendingPathComponent("che-vpn-tunnel")))
    let (_, folder) = scratch()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let program = folder.appendingPathComponent("tunnel")
    #expect(!Tunnel.check(program))
    // The last two are not in the Example: more than a pipe holds, and a program that does not end.
    for (script, used) in [
        ("echo che-vpn/5", true), ("echo che-vpn/4", false), ("echo", false), ("yes che-vpn/5", false),
        ("exec sleep 60", false),
    ] {
        try Data("#!/bin/sh\n\(script)\n".utf8).write(to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: program.path)
        let patience = script.contains("sleep") ? 0.5 : 10
        let (shown, status) = try startSignIn(scope: nil) { Tunnel.check(program, patience: patience) }
        #expect(status.failure == (used ? nil : .helperUnavailable), "\(script)")
        #expect((shown == [question]) == used, "\(script)")
    }
}

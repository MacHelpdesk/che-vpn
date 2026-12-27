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
    private let held: Set<String>
    init(held: Set<String> = []) { self.held = held }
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
    init(_ helper: Helper, losses: Int = 0) {
        self.helper = helper
        self.losses = losses
    }
    func carry(device: Int32, channel: Int32, plan: TunnelPlan) async throws {
        helper.note("carry")
        let lost = lock.withLock {
            losses -= 1
            return losses >= 0
        }
        if lost { throw PulseError.transport }
    }
    func resumed(matching plan: TunnelPlan) async throws -> Self {
        helper.note("resume")
        lock.withLock { compared.append(plan) }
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

// spectra-scenario: connection-scope / The sign-in program starts
// spectra-scenario: connection-scope / The sign-in program starts / start by scope
@MainActor
@Test func onlyAConnectionWhoseScopeCanBeReadStarts() throws {
    let limited = try Scope(["192.0.2.10"])
    let unreadable = Scope(stored: .array([]))
    // The scope, whether the tunnel program is there, and the failure (nil: goes on).
    let rows: [(Scope?, Bool, Failure?)] = [
        (nil, true, nil), (limited, true, nil), (unreadable, true, .scopeUnavailable),
        (nil, false, .helperUnavailable), (limited, false, .helperUnavailable), (unreadable, false, .scopeUnavailable),
    ]
    for (scope, there, failure) in rows {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = try store.add("https://vpn.example.org/").id
        try store.update { $0.endpoints[0].scope = scope }
        let worker = try store.attach(try #require(try store.request(.connect, id: id).launch))
        // The next thing after the checks is whether the person has cancelled. That ends the start here, before a
        // window opens.
        if failure == nil { _ = try store.request(.disconnect, id: id) }
        var looked = 0
        var alerts = [String]()
        var ends = 0
        let controller = LoginController(
            worker,
            installed: {
                looked += 1
                return there
            },
            show: {
                alerts.append($0.messageText)
                return .alertFirstButtonReturn
            }, quit: { ends += 1 })
        controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        let status = try store.status(id)
        #expect(status.failure == failure && status.state == (failure == nil ? .disconnected : .failed))
        #expect(looked == (failure == .scopeUnavailable ? 0 : 1))
        // Only the report of the failure: the person was not asked about the sign-in.
        #expect(alerts.count == (failure == nil ? 0 : 1) && !alerts.contains { $0.contains("記住") })
        #expect(ends == 1)
    }
}

// spectra-scenario: connection-scope / The sign-in program looks for the tunnel program
// spectra-scenario: connection-scope / The sign-in program looks for the tunnel program / answers of a tunnel program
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
    for (answer, used) in [("che-vpn/5", true), ("che-vpn/4", false), ("", false)] {
        try Data("#!/bin/sh\necho '\(answer)'\n".utf8).write(to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: program.path)
        #expect(Tunnel.check(program) == used, "\(answer)")
    }
}

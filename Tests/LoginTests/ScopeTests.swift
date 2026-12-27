import CheMCPKit
import Darwin
import Foundation
import LocalChannel
import Testing
import os

@testable import CheVPNLogin
@testable import NativePulse
@testable import VPNCore

/// The tunnel program, as a thread at the other end of the channel. It takes the settings the way the real one does
/// and applies them with the real lease; only the commands of the system are written down instead of run.
private final class Helper: @unchecked Sendable {
    private let lock = NSLock()
    private var log = [String]()
    private var asked = 0
    var events: [String] { lock.withLock { log } }
    var authorizations: Int { lock.withLock { asked } }
    func note(_ event: String) { lock.withLock { log.append(event) } }

    private final class Link: LinkBackend {
        let helper: Helper
        init(_ helper: Helper) { self.helper = helper }
        func address(_ plan: TunnelPlan) throws {}
        func add(_ prefix: String) throws -> Bool {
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
            defer { close(far) }
            var bytes = [CChar](repeating: 0, count: 32769)
            let count = cv_receive_frame(far, &bytes, bytes.count)
            let json = bytes.withUnsafeBytes { Data($0.prefix(max(0, Int(count)))) }
            let lease = NetworkLease(Link(self))
            // What the sign-in program takes as an interface is a datagram socket, as the real one is.
            let device = socket(AF_UNIX, SOCK_DGRAM, 0)
            defer { close(device) }
            do {
                let plan = try JSONDecoder().decode(TunnelPlan.self, from: json)
                try plan.validate()
                try lease.install(plan)
                guard cv_pass_interface(far, device) == 0 else { return }
                NetworkControl.attend(far, lease: lease)
            } catch {
                self.note("refused")
                var answer = UInt8(ascii: "N")
                _ = send(far, &answer, 1, 0)
            }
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
private func connect(_ plan: TunnelPlan, scope: [String]?, losses: Int = 0) async throws -> (Helper, Line, Result<TunnelEvent, any Error>) {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let worker = try attached(store, scope: scope)
    let helper = Helper()
    let line = Line(helper, losses: losses)
    do {
        let event = try await Tunnel.run(worker, session: line, plan: plan, authorize: helper.authorize)
        return (helper, line, .success(event))
    } catch { return (helper, line, .failure(error)) }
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
            #expect(throws: PulseError.outsideScope, "\(scope)") { try result.get() }
            #expect(Tunnel.failure(PulseError.outsideScope) == .scopeUnavailable)
            continue
        }
        #expect(try result.get() == .disconnected)
        #expect(
            helper.events == routes.map { "add " + $0 } + ["carry"] + routes.reversed().map { "remove " + $0 }, "\(scope)")
        #expect(helper.authorizations == 1)
    }
}

@Test func aGlobalConnectionIsAppliedWithItsDNS() async throws {
    let (helper, _, result) = try await connect(gateway([AddressRange(start: 0xc633_6400, end: 0xc633_64ff)]), scope: nil)
    #expect(try result.get() == .disconnected)
    #expect(helper.events == ["add 198.51.100.0/24", "DNS", "carry", "no DNS", "remove 198.51.100.0/24"])
}

// spectra-scenario: connection-scope / A lost transport comes back
// spectra-scenario: connection-scope / A lost transport comes back / a scope through a loss
@Test func aScopeIsTheSameAfterALoss() async throws {
    let plan = gateway()
    let (helper, line, result) = try await connect(plan, scope: ["192.0.2.10"], losses: 1)
    #expect(try result.get() == .disconnected)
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
    #expect(try result.get() == .disconnected)
    #expect(many.events.filter { $0.hasPrefix("add ") }.count > 256)
    #expect(!many.events.contains("add 10.0.0.1/32"))

    // Every second prefix of 256 addresses loses its first and last address: 14 routes each.
    let wide = (0..<100).map { index -> AddressRange in
        let first = UInt32(0x0a00_0000) + UInt32(index) * 512
        return AddressRange(start: first + 1, end: first + 254)
    }
    let (none, _, refused) = try await connect(gateway(wide), scope: ["10.0.0.0/8"])
    #expect(none.authorizations == 0)
    #expect(throws: PulseError.configuration) { try refused.get() }
}

// spectra-scenario: connection-scope / The sign-in program starts
// spectra-scenario: connection-scope / The sign-in program starts / start by scope
@Test func onlyAConnectionWhoseScopeCanBeReadContactsTheGateway() async throws {
    struct Reached: Error {}
    for (scope, goesOn) in [(nil, true), (try Scope(["192.0.2.10"]), true), (Scope(stored: .array([])), false)] as [(Scope?, Bool)] {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = try store.add("https://vpn.example.org/").id
        try store.update { $0.endpoints[0].scope = scope }
        let worker = try store.attach(try #require(try store.request(.connect, id: id).launch))
        let reached = OSAllocatedUnfairLock(initialState: 0)
        func start() async throws {
            _ = try await Tunnel.begin(worker) { _ in
                reached.withLock { $0 += 1 }
                throw Reached()
            }
        }
        if goesOn {
            await #expect(throws: Reached.self) { try await start() }
            #expect(try store.status(id).phase == .eapStart)
        } else {
            await #expect(throws: Failure.scopeUnavailable) { try await start() }
        }
        #expect(reached.withLock { $0 } == (goesOn ? 1 : 0))
    }
}

import AppKit
import CheMCPKit
import Darwin
import Foundation
import LocalChannel
import Testing
import os

@testable import CheVPNLogin
@testable import NativePulse
@testable import VPNCore

/// The tunnel program, as a thread at the other end of the channel: the real receiver and the real lease. Only the
/// commands of the system are written down instead of run.
private final class Helper: @unchecked Sendable {
    private let lock = NSLock()
    private var log = [String]()
    private var asked = 0
    private var made = 0
    /// How often an interface was made.
    var opened: Int { lock.withLock { made } }
    /// Prefixes another interface has.
    private var taken: Set<String>
    var held: Set<String> {
        get { lock.withLock { taken } }
        set { lock.withLock { taken = newValue } }
    }
    init(held: Set<String> = []) { taken = held }
    var events: [String] { lock.withLock { log } }
    /// The addresses the interface was given.
    var addresses: [String] { lock.withLock { given } }
    private var given = [String]()
    func set(_ address: UInt32) { lock.withLock { given.append(address.ipv4) } }
    var authorizations: Int { lock.withLock { asked } }
    func note(_ event: String) { lock.withLock { log.append(event) } }
    private let done = DispatchSemaphore(value: 0)
    /// Waits for the thread: it writes its last lines after the other end was answered.
    func ended() -> Bool { authorizations == 0 || done.wait(timeout: .now() + 10) == .success }

    private final class Link: LinkBackend {
        let helper: Helper
        init(_ helper: Helper) { self.helper = helper }
        func address(_ plan: TunnelPlan) throws { helper.set(plan.address) }
        func add(_ prefix: String) throws -> Bool? {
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
            let code = NetworkControl.serve(far) {
                self.lock.withLock { self.made += 1 }
                return (Link(self), device)
            }
            if code != 0 { self.note("refused") }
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
    /// The addresses the data was carried with.
    private(set) var used = [String]()
    /// The address the gateway gives at each recovery. The one from before when there is none left.
    private var renewals: [UInt32]
    /// What happens while the data is carried, and while the session is resumed.
    private let carried: @Sendable () async throws -> Void
    private let resuming: @Sendable () async throws -> Void
    /// What the gateway hears of the end, and when the transfer is given up.
    let heard: OSAllocatedUnfairLock<[String]>
    init(
        _ helper: Helper, heard: OSAllocatedUnfairLock<[String]> = .init(initialState: []), losses: Int = 0, renewals: [UInt32] = [], carried: @escaping @Sendable () async throws -> Void = {},
        resuming: @escaping @Sendable () async throws -> Void = {}
    ) {
        self.helper = helper
        self.heard = heard
        self.losses = losses
        self.renewals = renewals
        self.carried = carried
        self.resuming = resuming
    }
    func carry(device: Int32, channel: Int32, plan: TunnelPlan) async throws {
        helper.note("carry")
        let lost = lock.withLock {
            used.append(plan.address.ipv4)
            losses -= 1
            return losses >= 0
        }
        if lost { throw PulseError.transport }
        try await carried()
    }
    func resumed(matching plan: TunnelPlan) async throws -> (session: Line, plan: TunnelPlan) {
        helper.note("resume")
        var next = plan
        lock.withLock {
            compared.append(plan)
            if !renewals.isEmpty { next.address = renewals.removeFirst() }
        }
        try await resuming()
        return (self, next)
    }
    func leave() async { heard.withLock { $0.append("leave") } }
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
    let event = await Tunnel.run(worker, session: line, plan: plan, online: {}, authorize: helper.authorize)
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

// spectra-scenario: connection-recovery / The session goes on with another address
// spectra-scenario: connection-recovery / The session goes on with another address / two recoveries
@Test func theConnectionGoesOnWithTheAddressOfTheLatestRecovery() async throws {
    let plan = gateway([AddressRange(start: 0xc633_6400, end: 0xc633_64ff)])
    for scope in [nil, ["198.51.100.7"]] {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let worker = try attached(store, scope: scope)
        let helper = Helper()
        let line = Line(helper, losses: 2, renewals: [plan.address + 2])
        let event = await Tunnel.run(worker, session: line, plan: plan, online: {}, authorize: helper.authorize)
        let ended = await Task.detached { helper.ended() }.value
        #expect(ended && event == .disconnected && helper.authorizations == 1)
        #expect(line.used == ["10.24.0.31", "10.24.0.33", "10.24.0.33"])
        #expect(helper.addresses == ["10.24.0.31", "10.24.0.33"])
        // Compared with what the gateway gave last, not with what was applied.
        var moved = plan
        moved.address += 2
        #expect(line.compared == [plan, moved])
        let route = scope == nil ? "add 198.51.100.0/24" : "add 198.51.100.7/32"
        #expect(helper.events.filter { $0.hasPrefix("add ") } == [route, route, route])
    }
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
@Test func prefixesOfOtherInterfacesAreLeftToThem() async throws {
    let one = "192.0.2.10/32"
    let two = "198.51.100.0/24"
    let scope = ["192.0.2.10", "198.51.100.0/24"]
    let whole = gateway([AddressRange(start: 0xc633_6400, end: 0xc633_64ff)])
    // The scope, what others hold at the set-up, the routes then, what they hold after a loss (nil: no loss), the
    // routes then, and how it ends.
    let rows: [([String]?, Set<String>, [String], Set<String>?, [String], TunnelEvent)] = [
        (scope, [one], [two], nil, [], .disconnected),
        (scope, [one, two], [], nil, [], .failed(.configurationFailed, established: false)),
        (nil, [two], [], nil, [], .disconnected),
        (scope, [two], [one], [], [one, two], .disconnected),
        (scope, [], [one, two], [one], [two], .disconnected),
        (scope, [], [one, two], [one, two], [], .failed(.configurationFailed, established: true)),
    ]
    for (scope, first, before, later, after, end) in rows {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let worker = try attached(store, scope: scope)
        let helper = Helper(held: first)
        let line = Line(helper, losses: later == nil ? 0 : 1, resuming: { helper.held = later ?? [] })
        let event = await Tunnel.run(
            worker, session: line, plan: scope == nil ? whole : gateway(), online: {}, authorize: helper.authorize)
        let ended = await Task.detached { helper.ended() }.value
        #expect(ended && event == end)
        let halves = helper.events.split(separator: "resume", omittingEmptySubsequences: false)
        #expect(halves.count == (later == nil ? 1 : 2))
        #expect(halves[0].filter { $0.hasPrefix("add ") } == before.map { "add " + $0 })
        if halves.count == 2 { #expect(halves[1].filter { $0.hasPrefix("add ") } == after.map { "add " + $0 }) }
        // Only what was added is removed.
        #expect(helper.events.filter { $0.hasPrefix("remove ") }.count == before.count + after.count)
    }
}

// spectra-scenario: connection-scope / The tunnel program is given settings
// spectra-scenario: connection-scope / The tunnel program is given settings / forms of the settings
@Test func onlySettingsOfTheSameFormAreApplied() async throws {
    let applied = try gateway().applied(to: [0xc000_020a...0xc000_020a])
    let given = String(decoding: try JSONEncoder().encode(applied), as: UTF8.self)
    #expect(given.contains("\"form\":6"))
    let whole = try #require(JSONSerialization.jsonObject(with: Data(given.utf8)) as? [String: Any])
    let plan = String(decoding: try JSONSerialization.data(withJSONObject: try #require(whole["plan"])), as: UTF8.self)
    for (settings, taken) in [
        (given, true), (given.replacingOccurrences(of: "\"form\":6", with: "\"form\":5"), false), (plan, false),
    ] {
        let helper = Helper()
        let channel = try helper.authorize()
        let sent = Data(settings.utf8).withUnsafeBytes { cv_send_frame(channel, $0.baseAddress, $0.count) }
        #expect(sent == 0)
        let device = cv_take_interface(channel)
        #expect((device >= 0) == taken)
        if device >= 0 {
            close(device)
            #expect(NetworkControl.finish(channel))
        }
        let ended = await Task.detached { helper.ended() }.value
        close(channel)
        // Refused before an interface is made.
        #expect(ended && helper.opened == (taken ? 1 : 0))
        #expect(helper.events == (taken ? ["add 192.0.2.10/32", "remove 192.0.2.10/32"] : ["refused"]))
    }
}

// spectra-scenario: connection-scope / A connection is ended while the file is full
// spectra-scenario: connection-scope / A connection is ended while the file is full / a session in a full file
@Test func aConnectionIsEndedWithAFullFile() async throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    _ = try store.add("https://other.example.org/")
    let id = try store.add("https://vpn.example.org/").id
    let file = folder.appendingPathComponent("state.json")
    // The scope of another connection fills the file to the last byte.
    let fill: @Sendable () throws -> Void = {
        try store.update { $0.endpoints[0].scope = Scope(stored: .string("PLACE")) }
        let text = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        let filling = String(repeating: "/", count: Store.largest - text.utf8.count + "PLACE".count)
        try Data(text.replacingOccurrences(of: "PLACE", with: filling).utf8).write(to: file)
        #expect(try Data(contentsOf: file).count == Store.largest)
    }
    try fill()
    let worker = try store.attach(try #require(try store.request(.connect, id: id).launch))
    let helper = Helper()
    let line = Line(
        helper,
        carried: {
            #expect(try store.status(id).state == .connected)
            // The writes until here have made room. The request for the end finds the file full again.
            try fill()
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

/// Starts the sign-in program of a connection, and lets the person choose not to be remembered. The gateway refuses.
/// Returns the titles of what was shown, how often the gateway was asked, and the status afterwards.
@MainActor
private func startSignIn(scope: Scope?, installed: @escaping () -> Bool) async throws -> ([String], Int, Status) {
    _ = NSApplication.shared
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let id = try store.add("https://vpn.example.org/").id
    try store.update { $0.endpoints[0].scope = scope }
    let worker = try store.attach(try #require(try store.request(.connect, id: id, byPerson: true).launch))
    let asked = OSAllocatedUnfairLock(initialState: 0)
    var shown = [String]()
    var ends = 0
    let controller = LoginController(
        worker, service: FakeService().service, installed: installed,
        open: { _ in
            asked.withLock { $0 += 1 }
            throw PulseError.denied
        },
        show: {
            shown.append($0.messageText)
            return .alertFirstButtonReturn
        }, quit: { ends += 1 })
    controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    let end = ContinuousClock.now.advanced(by: .seconds(10))
    while ends == 0, ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(10)) }
    #expect(ends == 1)
    return (shown, asked.withLock { $0 }, try store.status(id))
}

private let question = "要在這台 Mac 記住這組 VPN 的登入狀態嗎？"

// spectra-scenario: connection-scope / The sign-in program starts
// spectra-scenario: connection-scope / The sign-in program starts / start by scope
@MainActor
@Test func onlyAConnectionWhoseScopeCanBeReadStarts() async throws {
    let limited = try Scope(["192.0.2.10"])
    let unreadable = Scope(stored: .array([]))
    // The scope, whether the tunnel program is there, and the failure (nil: goes on, and signs in at the gateway).
    let rows: [(Scope?, Bool, Failure?)] = [
        (nil, true, nil), (limited, true, nil), (unreadable, true, .scopeUnavailable),
        (nil, false, .helperUnavailable), (limited, false, .helperUnavailable), (unreadable, false, .scopeUnavailable),
    ]
    for (scope, there, failure) in rows {
        var looked = 0
        let (shown, asked, status) = try await startSignIn(scope: scope) {
            looked += 1
            return there
        }
        // The answer of the gateway shows that the sign-in went on.
        #expect(status.failure == failure ?? .gatewayDenied)
        #expect(asked == (failure == nil ? 1 : 0))
        // The scope comes before the look at the tunnel program, and both before the question.
        #expect(looked == (failure == .scopeUnavailable ? 0 : 1))
        #expect((shown.first == question) == (failure == nil))
    }
}

private final class ThisBuild {}

// spectra-scenario: connection-scope / The sign-in program looks for the tunnel program
// spectra-scenario: connection-scope / The sign-in program looks for the tunnel program / answers of a tunnel program
@MainActor
@Test func onlyATunnelProgramThatTakesTheSameSettingsIsUsed() async throws {
    // Beside the tests that run now, whatever the folder and the configuration of the build.
    let products = Bundle(for: ThisBuild.self).bundleURL.deletingLastPathComponent()
    #expect(Tunnel.check(products.appendingPathComponent("che-vpn-tunnel")))
    let (_, folder) = scratch()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let program = folder.appendingPathComponent("tunnel")
    #expect(!Tunnel.check(program))
    // The last four are not in the Example: more than a pipe holds, and programs that do not end, with an answer and
    // without, also when they are asked to.
    for (script, used) in [
        ("echo che-vpn/6", true), ("echo che-vpn/5", false), ("echo", false), ("yes che-vpn/6", false),
        ("exec sleep 60", false), ("trap '' TERM; while :; do :; done", false),
        ("trap '' TERM; echo che-vpn/6; exec >&-; while :; do :; done", false),
    ] {
        try Data("#!/bin/sh\n\(script)\n".utf8).write(to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: program.path)
        let stays = script.contains("sleep") || script.contains("while")
        let start = ContinuousClock.now
        let (_, asked, status) = try await startSignIn(scope: nil) { Tunnel.check(program, patience: stays ? 0.5 : 10) }
        #expect(status.failure == (used ? .gatewayDenied : .helperUnavailable), "\(script)")
        #expect((asked == 1) == used, "\(script)")
        #expect(start.duration(to: .now) < .seconds(8), "\(script)")
    }
}

/// The worker that is asked to stop once the tunnel program has given the interface.
private let stopWhenAsked = OSAllocatedUnfairLock<Worker?>(initialState: nil)

/// A tunnel program that gives an interface and is gone.
private func vanishing() throws -> Int32 {
    var pair: [Int32] = [-1, -1]
    guard socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0 else { throw POSIXError(.EIO) }
    let far = pair[1]
    var on: Int32 = 1
    setsockopt(pair[0], SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    Thread.detachNewThread {
        var buffer = [CChar](repeating: 0, count: 65536)
        _ = cv_receive_frame(far, &buffer, buffer.count)
        _ = try? stopWhenAsked.withLock { worker in
            defer { worker = nil }
            return try worker?.change(.disconnecting)
        }
        let device = socket(AF_UNIX, SOCK_DGRAM, 0)
        _ = cv_pass_interface(far, device)
        close(device)
        close(far)
    }
    return pair[0]
}

/// A tunnel program that is gone without an interface. The person asks to disconnect meanwhile.
private func refusing(_ worker: Worker) throws -> Int32 {
    var pair: [Int32] = [-1, -1]
    guard socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0 else { throw POSIXError(.EIO) }
    let far = pair[1]
    Thread.detachNewThread {
        var buffer = [CChar](repeating: 0, count: 65536)
        _ = cv_receive_frame(far, &buffer, buffer.count)
        _ = try? worker.change(.disconnecting)
        close(far)
    }
    return pair[0]
}

/// A gateway that agrees on the version and then ends the session, or does what `then` says.
private actor Ending: PulseStream {
    private let then: PulseError
    private var sent = Data()
    /// `answers` come after the one about the version.
    init(_ answers: [Data] = [], then: PulseError = .sessionEnded(errorType: 8)) {
        self.answers += answers
        self.then = then
    }
    func got(_ text: String) -> Bool { got(Data(text.utf8)) }
    func got(_ bytes: Data) -> Bool { sent.range(of: bytes) != nil }
    private var answers = [
        Data("HTTP/1.1 101 Switching Protocols\r\nConnection: Upgrade\r\nUpgrade: IF-T/TLS 1.0\r\n\r\n".utf8),
        Data([0, 0, 0x55, 0x97, 0, 0, 0, 2, 0, 0, 0, 20, 0, 0, 0, 0, 0, 0, 0, 2]),
    ]
    func read() async throws -> Data {
        if answers.isEmpty { throw then }
        return answers.removeFirst()
    }
    func send(_ data: Data) async throws { sent += data }
    nonisolated func cancel() {}
}

// spectra-scenario: session-termination / A failure is recorded with whether the session was established
// spectra-scenario: session-termination / A failure is recorded with whether the session was established / where the failure happens
@Test func howATunnelEndsIsRecordedWithWhetherTheConnectionWasThere() async throws {
    let ended = PulseError.sessionEnded(errorType: 6)
    func outcome(_ run: (Worker) async throws -> TunnelEvent) async throws -> (FailureReport?, Status) {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let worker = try attached(store, scope: nil)
        let report = FailureAlert.record(try await run(worker), worker)
        return (report, try store.status(worker.entry.id))
    }
    // The gateway ends the session while data is carried.
    let helper = Helper()
    let during = try await outcome { worker in
        await Tunnel.run(
            worker, session: Line(helper, carried: { throw ended }), plan: gateway(), authorize: helper.authorize)
    }
    #expect(during.0?.title == "Che VPN 連線已結束")
    #expect(during.0?.text == Failure.sessionReplaced.message)
    #expect(during.1.failure == .sessionReplaced && during.1.gatewayErrorType == 6 && during.1.established)
    // The connection is not there yet: nobody allowed the tunnel program.
    let before = try await outcome { worker in
        await Tunnel.run(worker, session: Line(helper), plan: gateway()) { throw Failure.notAuthorized }
    }
    #expect(before.0?.title == "Che VPN 無法完成連線")
    #expect(before.1.failure == .notAuthorized && !before.1.established)
    // The gateway ends the session before it gave its settings.
    let signIn = try await outcome { worker in
        let session = PulseSession(
            gateway: try Gateway(origin: "https://vpn.example.org/", path: "/"), stream: Ending())
        _ = try await session.negotiate()
        await session.asked()
        return await Tunnel.runSession(worker, session: session, grant: Data("DSID=grant".utf8)) {
            Issue.record("the gateway ended the session: there is nothing to open again")
            throw PulseError.transport
        }
    }
    #expect(signIn.0?.title == "Che VPN 無法完成連線")
    #expect(signIn.0?.text == Failure.sessionTimedOut.endedEarly)
    #expect(signIn.1.failure == .sessionTimedOut && signIn.1.gatewayErrorType == 8 && !signIn.1.established)
    // The settings are not restored after the gateway ended the session: the tunnel program is gone.
    let cleanUp = try await outcome { worker in
        await Tunnel.run(
            worker, session: Line(helper, carried: { throw PulseError.sessionEnded(errorType: 8) }), plan: gateway(),
            authorize: vanishing)
    }
    #expect(cleanUp.0?.title == "Che VPN 連線已結束" && cleanUp.0?.failure == .networkCleanup)
    #expect(cleanUp.1.failure == .networkCleanup && cleanUp.1.endedBy == .sessionTimedOut)
    #expect(cleanUp.1.gatewayErrorType == 8 && cleanUp.1.established)
    // The same, but the person stopped it before data was carried.
    let early = try await outcome { worker in
        await Tunnel.run(worker, session: Line(helper), plan: gateway()) {
            let channel = try vanishing()
            try worker.change(.connecting, phase: .tunnel)
            stopWhenAsked.withLock { $0 = worker }
            return channel
        }
    }
    #expect(early.0?.title == "Che VPN 無法完成連線" && early.1.failure == .networkCleanup && early.1.endedBy == nil)
    #expect(!early.1.established)
    // The person asked to disconnect while the interface was being set up, and the tunnel program does not confirm it.
    let unsure = try await outcome { worker in
        await Tunnel.run(worker, session: Line(helper), plan: gateway()) {
            try worker.change(.connecting, phase: .tunnel)
            return try refusing(worker)
        }
    }
    #expect(unsure.0?.title == "Che VPN 無法完成連線")
    #expect(unsure.1.failure == .configurationFailed && !unsure.1.established)
    // The person asked to disconnect, and then refused the authorization.
    let asking = try await outcome { worker in
        await Tunnel.run(worker, session: Line(helper), plan: gateway()) {
            try worker.change(.disconnecting)
            throw Failure.notAuthorized
        }
    }
    #expect(asking.0 == nil && asking.1.state == .disconnected && asking.1.failure == nil)
    // The person ended it: there is nothing to say.
    let asked = try await outcome { worker in
        await Tunnel.run(worker, session: Line(helper), plan: gateway()) { throw CancellationError() }
    }
    #expect(asked.0 == nil && asked.1.state == .disconnected && asked.1.failure == nil)
}

/// A gateway that says nothing more after its answers. As with the real connection, giving up a read closes it, and nothing
/// can be sent then.
private final class Silent: PulseStream, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [Data]
    private var sent = Data()
    private var closed = false
    private var quiet: (@Sendable () -> Void)?
    init(_ answers: [Data]) {
        self.answers = [
            Data("HTTP/1.1 101 Switching Protocols\r\nConnection: Upgrade\r\nUpgrade: IF-T/TLS 1.0\r\n\r\n".utf8),
            Data([0, 0, 0x55, 0x97, 0, 0, 0, 2, 0, 0, 0, 20, 0, 0, 0, 0, 0, 0, 0, 2]),
        ] + answers
    }
    /// Runs once, when the last answer has been read.
    func whenQuiet(_ action: @escaping @Sendable () -> Void) { lock.withLock { quiet = action } }
    func got(_ bytes: Data) -> Bool { lock.withLock { sent.range(of: bytes) != nil } }
    func read() async throws -> Data {
        if let next = lock.withLock({ answers.isEmpty ? nil : answers.removeFirst() }) { return next }
        lock.withLock {
            defer { quiet = nil }
            return quiet
        }?()
        do { while true { try await Task.sleep(for: .seconds(60)) } } catch {
            cancel()
            throw PulseError.transport
        }
    }
    func send(_ data: Data) async throws {
        try lock.withLock {
            if closed { throw PulseError.transport }
            sent += data
        }
    }
    func cancel() { lock.withLock { closed = true } }
}

/// The gateway takes the sign-in, and then says that it is done.
private let signInAnswers = [
    Frame(
        vendor: 0x5597, type: 5, sequence: 3,
        payload: Data([
            0, 10, 76, 1, 1, 10, 0, 28, 254, 0, 10, 76, 0, 0, 0, 1,
            0, 0, 13, 83, 192, 0, 0, 16, 0, 0, 5, 131, 65, 66, 67, 68,
        ])
    ).encoded, Frame(vendor: 0x5597, type: 7, sequence: 4, payload: Data([0, 10, 76, 1, 3, 10, 0, 4])).encoded,
]

extension PulseSession {
    /// The gateway has asked for the sign-in.
    fileprivate func asked() { authentication = .waiting(2) }
}

// spectra-scenario: session-termination / This Mac ends a session / who is told
@Test func theGatewayIsToldWhenThisMacEndsTheSession() async throws {
    let grant = Data("DSID=grant".utf8)
    let gone = Frame(vendor: 0xa4c, type: 0x89, sequence: 0, payload: Data()).encoded.prefix(8)
    // The person disconnects, or the last borrow is returned, while data is carried: both ask the worker to stop. The
    // gateway hears of it before the transfer is given up.
    let helper = Helper()
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let worker = try attached(store, scope: nil)
    let heard = OSAllocatedUnfairLock<[String]>(initialState: [])
    let carrying = Line(helper, heard: heard, carried: {
        _ = try store.request(.disconnect, id: worker.entry.id)
        do { try await Task.sleep(for: .seconds(60)) } catch {
            heard.withLock { $0.append("given up") }
            throw error
        }
    })
    let event = await Tunnel.run(worker, session: carrying, plan: gateway(), online: {}, authorize: helper.authorize)
    #expect(FailureAlert.record(event, worker) == nil)
    let steps = heard.withLock { $0 }
    #expect(steps.prefix(2) == ["leave", "given up"], "\(steps)")
    // The session was resumed, and the network settings are not taken again.
    let refusing = Helper()
    let (again, folder2) = scratch()
    defer { try? FileManager.default.removeItem(at: folder2) }
    let resumed = Line(refusing, losses: 1, renewals: [0x7f00_0001])
    _ = await Tunnel.run(try attached(again, scope: nil), session: resumed, plan: gateway(), online: {}, authorize: refusing.authorize)
    #expect(resumed.heard.withLock { $0 } == ["leave"])
    // The person disconnects while an attempt to resume the session waits for the gateway.
    let (store3, folder3) = scratch()
    defer { try? FileManager.default.removeItem(at: folder3) }
    let recovering = try attached(store3, scope: nil)
    let (lost, waited) = (Helper(), OSAllocatedUnfairLock<[String]>(initialState: []))
    let pending = Line(lost, heard: waited, losses: 1, resuming: {
        _ = try store3.request(.disconnect, id: recovering.entry.id)
        do { try await Task.sleep(for: .seconds(60)) } catch {
            waited.withLock { $0.append("given up") }
            throw error
        }
    })
    _ = await Tunnel.run(recovering, session: pending, plan: gateway(), online: {}, authorize: lost.authorize)
    #expect(waited.withLock { $0.prefix(2) } == ["leave", "given up"], "\(waited.withLock { $0 })")
    // The time for an attempt is over: nothing is said, the next one needs the session.
    let (store4, folder4) = scratch()
    defer { try? FileManager.default.removeItem(at: folder4) }
    let told = OSAllocatedUnfairLock(initialState: false)
    await #expect(throws: PulseError.timeout) {
        try await Tunnel.attempt(try attached(store4, scope: nil), seconds: 1, leaving: { told.withLock { $0 = true } }) {
            try await Task.sleep(for: .seconds(60))
        }
    }
    #expect(!told.withLock { $0 })
    // Signed in, and it goes no further: nobody allows the tunnel program, or the settings do not come.
    let (other, place) = scratch()
    defer { try? FileManager.default.removeItem(at: place) }
    let second = try attached(other, scope: nil)
    let stream = Ending(signInAnswers, then: .configuration)
    let session = PulseSession(gateway: try Gateway(origin: "https://vpn.example.org/", path: "/"), stream: stream)
    _ = try await session.negotiate()
    await session.asked()
    _ = await Tunnel.runSession(second, session: session, grant: grant) { throw PulseError.transport }
    #expect(await stream.got(gone))
    // The gateway took the sign-in, and nothing more comes: the time is over, or the person disconnects. Giving up closes
    // the connection, as with the real one.
    for asked in [false, true] {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let worker = try attached(store, scope: nil)
        let silent = Silent(signInAnswers)
        let session = PulseSession(gateway: try Gateway(origin: "https://vpn.example.org/", path: "/"), stream: silent)
        _ = try await session.negotiate()
        await session.asked()
        if asked { silent.whenQuiet { _ = try? store.request(.disconnect, id: worker.entry.id) } }
        let event = await Tunnel.runSession(worker, session: session, grant: grant, patience: asked ? 30 : 1) {
            throw PulseError.transport
        }
        #expect(silent.got(gone), "\(asked)")
        let report = FailureAlert.record(event, worker)
        #expect(asked ? report == nil : report?.failure == .timeout)
    }
    // Before the gateway took the sign-in there is no session to end.
    let (third, spot) = scratch()
    defer { try? FileManager.default.removeItem(at: spot) }
    let early = Ending(then: .denied)
    let unsigned = PulseSession(gateway: try Gateway(origin: "https://vpn.example.org/", path: "/"), stream: early)
    _ = try await unsigned.negotiate()
    await unsigned.asked()
    _ = await Tunnel.runSession(try attached(third, scope: nil), session: unsigned, grant: grant) { throw PulseError.transport }
    #expect(await !early.got(gone))
}

/// The sign-in window looks at the state on its own: when that cannot be read, it has to know whether the connection had
/// been there.
@MainActor
@Test func aStateFileThatCannotBeReadEndsWhatHadBeenThere() async throws {
    _ = NSApplication.shared
    for connected in [true, false] {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = try store.add("https://vpn.example.org/").id
        try store.remember(id, enabled: false)
        let worker = try store.attach(try #require(try store.request(.connect, id: id, byPerson: true).launch))
        let file = store.directory.appendingPathComponent("state.json")
        let opened = OSAllocatedUnfairLock(initialState: false)
        let over = DispatchSemaphore(value: 0)
        defer { over.signal() }
        var shown = [String]()
        var ends = 0
        let controller = LoginController(
            worker, service: FakeService().service, installed: { true },
            open: { _ in
                // Not on the main thread. Until the window has ended nothing but the window looks at the state.
                if connected { try worker.change(.connected) }
                opened.withLock { $0 = true }
                over.wait()
                throw PulseError.denied
            },
            show: {
                shown.append($0.messageText)
                return .alertFirstButtonReturn
            }, quit: { ends += 1 })
        controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        let end = ContinuousClock.now.advanced(by: .seconds(60))
        while !opened.withLock({ $0 }) || controller.connected != connected, ContinuousClock.now < end {
            try await Task.sleep(for: .milliseconds(10))
        }
        try Data("{".utf8).write(to: file)
        while ends == 0, ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(10)) }
        #expect(ends == 1 && shown.last == (connected ? "Che VPN 連線已結束" : "Che VPN 無法完成連線"))
    }
}

// spectra-scenario: tunnel-start / The gateway closed the session that waited for the sign-in
// spectra-scenario: tunnel-start / The gateway closed the session that waited for the sign-in / what happens to the sign-in
@Test func aSignInThatTookLongIsNotLost() async throws {
    let gateway = try Gateway(origin: "https://vpn.example.org/", path: "/")
    func waiting(_ stream: Ending) async throws -> PulseSession {
        let session = PulseSession(gateway: gateway, stream: stream)
        _ = try await session.negotiate()
        await session.asked()
        return session
    }
    let (taken, done) = (signInAnswers[0], signInAnswers[1])
    // What the waiting session answers and then meets, the same for the next one, how often one is opened, and the
    // phase in which the connection fails after that.
    for (first, next, opened, phase, failure) in [
        ([], [taken, done], 1, .tunnelSetup, .sessionTimedOut), ([taken], [], 0, .consent, .transportError),
    ] as [([Data], [Data], Int, Phase, Failure)] {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let worker = try attached(store, scope: nil)
        let (old, new) = (Ending(first, then: .transport), Ending(next))
        var opens = 0
        let session = try await waiting(old)
        let event = await Tunnel.runSession(worker, session: session, grant: Data("DSID=grant".utf8)) {
            opens += 1
            return try await waiting(new)
        }
        _ = FailureAlert.record(event, worker)
        let status = try store.status(worker.entry.id)
        #expect(opens == opened && status.failure == failure && status.phase == phase)
        #expect(await new.got("grant") == (opened == 1))
    }
    // What the waiting session meets, what the next one meets (nil: it cannot be opened), how often one is opened, and
    // the failure.
    let rows: [(PulseError, PulseError?, Int, Failure)] = [
        (.transport, .sessionEnded(errorType: 8), 1, .sessionTimedOut),
        (.disconnected, .sessionEnded(errorType: 8), 1, .sessionTimedOut),
        (.timeout, .sessionEnded(errorType: 8), 1, .sessionTimedOut),
        (.transport, .transport, 1, .transportError),
        (.transport, nil, 1, .certificateInvalid),
        (.sessionEnded(errorType: 8), .denied, 0, .sessionTimedOut),
        (.denied, .transport, 0, .gatewayDenied),
    ]
    for (first, second, opened, failure) in rows {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let worker = try attached(store, scope: nil)
        let (old, new) = (Ending(then: first), Ending(then: second ?? .denied))
        var opens = 0
        let session = try await waiting(old)
        let event = await Tunnel.runSession(worker, session: session, grant: Data("DSID=grant".utf8)) {
            opens += 1
            guard second != nil else { throw PulseError.certificate }
            return try await waiting(new)
        }
        let report = FailureAlert.record(event, worker)
        #expect(report?.failure == failure && report?.title == "Che VPN 無法完成連線", "\(first) \(String(describing: second))")
        #expect(opens == opened)
        #expect(await old.got("grant"))
        #expect(await new.got("grant") == (opened == 1 && second != nil))
    }
}

// spectra-scenario: connection-recovery / The computer has no network when the tunnel is lost
/// Through the real steps: the wait before an attempt is one that the person can end, and it is made twice.
@Test func aConnectionWithoutANetworkCanBeEnded() async throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let worker = try attached(store, scope: nil)
    let helper = Helper()
    let asked = OSAllocatedUnfairLock(initialState: 0)
    let event = await Tunnel.run(
        worker, session: Line(helper, carried: { throw PulseError.transport }), plan: gateway(),
        online: {
            // There is one, then it is gone while the attempt is waited for.
            guard asked.withLock({ $0 += 1; return $0 }) == 2 else { return }
            try worker.change(.disconnecting)
            try await Task.sleep(for: .seconds(60))
        }, authorize: helper.authorize)
    let ended = await Task.detached { helper.ended() }.value
    #expect(ended && event == .disconnected && asked.withLock { $0 } == 2)
    // The second look is before the first attempt, not before the second one.
    #expect(!helper.events.contains("resume"))
}

// spectra-scenario: tunnel-start / The person ends the sign-in
// spectra-scenario: tunnel-start / The person ends the sign-in / what the person does
@MainActor
@Test func aCancelledSignInIsAskedAboutAndRecorded() async throws {
    _ = NSApplication.shared
    let cancelling = "要取消這次登入嗎？"
    // What the person does, whether the answer is to go on, what is shown, and the failure.
    let rows: [(String, Bool, [String], Failure?)] = [
        ("cancels", true, [cancelling], nil), ("cancels", false, [cancelling], .loginCancelled),
        ("closes", true, [cancelling], nil), ("closes", false, [cancelling], .loginCancelled),
        ("quits", false, [], .loginCancelled), ("refuses the question", false, [question], .loginCancelled),
    ]
    for (act, goesOn, titles, failure) in rows {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = try store.add("https://vpn.example.org/").id
        if act != "refuses the question" { try store.remember(id, enabled: false) }
        let worker = try store.attach(try #require(try store.request(.connect, id: id, byPerson: true).launch))
        let over = DispatchSemaphore(value: 0)
        defer { over.signal() }
        var shown = [String]()
        var ends = 0
        let controller = LoginController(
            worker, service: FakeService().service, installed: { true },
            open: { _ in
                over.wait()
                throw PulseError.denied
            },
            show: {
                shown.append($0.messageText)
                if $0.messageText == question { return .alertThirdButtonReturn }
                // The first one is the default: a stray Return goes on.
                #expect($0.buttons.map(\.title) == ["繼續登入", "取消登入"] && $0.buttons.first?.keyEquivalent == "\r")
                return goesOn ? .alertFirstButtonReturn : .alertSecondButtonReturn
            }, quit: { ends += 1 })
        controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        switch act {
        case "cancels": controller.stopRequest()
        case "closes": #expect(!controller.windowShouldClose(NSWindow()))
        case "quits": #expect(controller.applicationShouldTerminate(NSApplication.shared) == .terminateNow)
        default: break
        }
        let status = try store.status(id)
        #expect(shown == titles, "\(act)")
        #expect(status.failure == failure && (status.state == .failed) == (failure != nil), "\(act)")
        #expect(ends == (failure == nil || act == "quits" ? 0 : 1), "\(act)")
        if failure != nil { #expect(status.nextAction == .retry) } else { try worker.change(.disconnected) }
    }
}

private let permission = "要允許這次 VPN 連線嗎？"
private let settings = "請在系統設定允許 Che VPN"

/// Starts the sign-in program of a connection whose gateway refuses, and waits for its end.
/// `answer` gets the window as well: while a question is there, the window goes on looking at the state.
@MainActor
private func start(
    byPerson: Bool, service: FakeService, remembers: Bool = true, scope: String = "https://vpn.example.org/",
    withdraw: @escaping () -> Void = {}, answer: @escaping (NSAlert, LoginController?) -> NSApplication.ModalResponse
) async throws -> (shown: [String], asked: Int, status: Status) {
    _ = NSApplication.shared
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let id = try store.add(scope).id
    if remembers { try store.remember(id, enabled: false) }
    let worker = try store.attach(try #require(try store.request(.connect, id: id, byPerson: byPerson).launch))
    let asked = OSAllocatedUnfairLock(initialState: 0)
    var (shown, ends) = ([String](), 0)
    var window: LoginController?
    let controller = LoginController(
        worker, service: service.service, installed: { true },
        open: { _ in
            asked.withLock { $0 += 1 }
            throw PulseError.denied
        },
        show: {
            shown.append($0.messageText)
            if [permission, settings].contains($0.messageText) {
                // The client is told what is waited for.
                let status = try? store.status(id)
                #expect(status?.nextAction == .approveNetwork && status?.state == .connecting)
                #expect(asked.withLock { $0 } == 0)
            }
            return answer($0, window)
        }, withdraw: withdraw, quit: { ends += 1 })
    window = controller
    defer { window = nil }
    controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    let end = ContinuousClock.now.advanced(by: .seconds(60))
    while ends == 0, ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(10)) }
    #expect(ends == 1)
    return (shown, asked.withLock { $0 }, try store.status(id))
}
private let refusal = "Che VPN 無法完成連線"

// spectra-scenario: auto-login / A connection starts
// spectra-scenario: auto-login / A connection starts / who has to allow it
@MainActor
@Test func aConnectionOfAnAIToolWaitsForThePerson() async throws {
    // Who asks, whether it is allowed, what is shown, how often the gateway is asked, and the failure.
    let rows: [(Bool, Bool, [String], Int, Failure)] = [
        (true, true, [refusal], 1, .gatewayDenied), (false, true, [permission, refusal], 1, .gatewayDenied),
        (false, false, [permission], 0, .loginCancelled),
    ]
    for (person, allows, titles, times, failure) in rows {
        let (shown, asked, status) = try await start(byPerson: person, service: FakeService()) {
            guard $0.messageText == permission else { return .alertFirstButtonReturn }
            _ = $1
            #expect($0.buttons.map(\.title) == ["允許這次連線", "取消連線"])
            // It comes up while the person may be typing.
            #expect($0.buttons.map(\.keyEquivalent) == ["", "\u{1b}"])
            #expect($0.informativeText.contains("vpn.example.org") && $0.informativeText.contains("不是你在終端機要求的"))
            return allows ? .alertFirstButtonReturn : .alertSecondButtonReturn
        }
        #expect(shown == titles && asked == times && status.failure == failure, "\(person) \(allows)")
    }
    // The first connection asks about remembering as well, and still nothing goes on without this answer.
    let (shown, asked, _) = try await start(byPerson: false, service: FakeService(), remembers: false) { alert, _ in
        alert.messageText == permission ? .alertSecondButtonReturn : .alertFirstButtonReturn
    }
    #expect(shown == [question, permission] && asked == 0)
}

// spectra-scenario: tunnel-start / A connection needs the service
// spectra-scenario: tunnel-start / A connection needs the service / what the state of the service leads to
@MainActor
@Test func theServiceIsAllowedBeforeTheGatewayIsContacted() async throws {
    let allowed = FakeService()
    let (none, once, _) = try await start(byPerson: true, service: allowed) { _, _ in .alertFirstButtonReturn }
    #expect(none == [refusal] && once == 1 && allowed.steps == ["register"])

    // The settings are opened and the question stays; it goes away when the person has allowed it there.
    let waiting = FakeService([.needsPermission])
    var withdrawn = 0
    let (shown, asked, status) = try await start(
        byPerson: true, service: waiting, withdraw: { withdrawn += 1 }
    ) {
        guard $0.messageText == settings else { return .alertFirstButtonReturn }
        #expect($0.buttons.map(\.title) == ["打開系統設定", "取消連線"])
        for word in ["登入項目與延伸功能", "Che VPN", "管理者密碼", "以後"] { #expect($0.informativeText.contains(word), "\(word)") }
        $0.buttons[0].performClick(nil)
        #expect(waiting.steps == ["register", "settings"])
        $1?.refresh()
        #expect(withdrawn == 0)
        waiting.set(.allowed)
        // Once, however often it looks.
        for _ in 0..<2 { $1?.refresh() }
        #expect(withdrawn == 1)
        return .alertFirstButtonReturn
    }
    #expect(shown == [settings, refusal] && asked == 1 && status.failure == .gatewayDenied)

    let refused = FakeService([.needsPermission])
    let (seen, never, cancelled) = try await start(byPerson: true, service: refused) { _, _ in .alertSecondButtonReturn }
    #expect(seen == [settings] && never == 0 && cancelled.failure == .loginCancelled && refused.steps == ["register"])

    // Nothing is asked of the person when it cannot lead to a connection.
    let (told, zero, missing) = try await start(byPerson: false, service: FakeService([.missing])) { _, _ in .alertFirstButtonReturn }
    #expect(told == [refusal] && zero == 0 && missing.failure == .helperUnavailable)

    // Another account is connected. Nothing is registered, because that could end its connection.
    let used = FakeService()
    used.memory.withLock { $0.busy = [true] }
    let (said, nothing, late) = try await start(byPerson: false, service: used) { _, _ in .alertFirstButtonReturn }
    #expect(said == [refusal] && nothing == 0 && late.failure == .timeout && used.steps.isEmpty)
}

/// The end of a connection takes the question away. That is not an answer: nothing is allowed by it.
@MainActor
@Test func aQuestionThatIsWithdrawnAllowsNothing() async throws {
    for (person, service, title) in [
        (false, FakeService(), permission), (true, FakeService([.needsPermission]), settings),
    ] {
        _ = NSApplication.shared
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = try store.add("https://vpn.example.org/").id
        try store.remember(id, enabled: false)
        let worker = try store.attach(try #require(try store.request(.connect, id: id, byPerson: person).launch))
        var (shown, withdrawn, ends) = ([String](), 0, 0)
        var window: LoginController?
        let controller = LoginController(
            worker, service: service.service, installed: { true },
            open: { _ in
                Issue.record("the gateway is not contacted")
                throw PulseError.denied
            },
            show: {
                shown.append($0.messageText)
                _ = try? store.request(.disconnect, id: id)
                window?.refresh()
                return .alertFirstButtonReturn
            }, withdraw: { withdrawn += 1 }, quit: { ends += 1 })
        window = controller
        defer { window = nil }
        controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        let end = ContinuousClock.now.advanced(by: .seconds(60))
        while ends == 0, ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(10)) }
        #expect(shown == [title] && withdrawn == 1 && ends == 1)
        #expect(try store.status(id).state == .disconnected)
    }
}

// spectra-scenario: tunnel-start / The sign-in is finished while the question is there
@MainActor
@Test func theQuestionGoesAwayWhenTheSignInIsFinished() async throws {
    _ = NSApplication.shared
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let id = try store.add("https://vpn.example.org/").id
    try store.remember(id, enabled: false)
    let worker = try store.attach(try #require(try store.request(.connect, id: id, byPerson: true).launch))
    let over = DispatchSemaphore(value: 0)
    defer { over.signal() }
    var withdrawn = 0
    var meanwhile: () -> Void = {}
    let controller = LoginController(
        worker, service: FakeService().service, installed: { true },
        open: { _ in
            over.wait()
            throw PulseError.denied
        },
        show: { _ in
            meanwhile()
            return withdrawn == 1 ? .alertFirstButtonReturn : .alertSecondButtonReturn
        }, withdraw: { withdrawn += 1 }, quit: {})
    controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    meanwhile = { controller.signInFinished() }
    controller.stopRequest()
    #expect(withdrawn == 1)
    #expect(try !worker.shouldStop())
    // Nothing is asked any more, and nothing is there to withdraw.
    controller.signInFinished()
    #expect(withdrawn == 1)
    try worker.change(.disconnected)
}

/// The sign-in ends while the question is there: the question is gone before the person is told why.
@MainActor
@Test func theQuestionGoesAwayWhenTheSignInHasEnded() async throws {
    _ = NSApplication.shared
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let id = try store.add("https://vpn.example.org/").id
    try store.remember(id, enabled: false)
    let worker = try store.attach(try #require(try store.request(.connect, id: id, byPerson: true).launch))
    let over = DispatchSemaphore(value: 0)
    defer { over.signal() }
    var steps = [String]()
    var meanwhile: () -> Void = {}
    let controller = LoginController(
        worker, service: FakeService().service, installed: { true },
        open: { _ in
            over.wait()
            throw PulseError.denied
        },
        show: {
            guard $0.messageText.hasPrefix("要取消") else {
                steps.append("told")
                return .alertFirstButtonReturn
            }
            meanwhile()
            steps.append("question gone")
            return .alertFirstButtonReturn
        }, withdraw: { steps.append("withdrawn") }, quit: { steps.append("quit") })
    controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    meanwhile = { controller.finish(.failed(.timeout, established: false)) }
    controller.stopRequest()
    #expect(steps == ["withdrawn", "question gone", "told", "quit"])
    let status = try store.status(id)
    #expect(status.state == .failed && status.failure == .timeout)
}

/// The system gives a reason when it ends every program. That is nobody cancelling a sign-in.
@MainActor
@Test func loggingOutIsNotCancellingASignIn() {
    let quit = NSAppleEventDescriptor(
        eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEQuitApplication), targetDescriptor: nil,
        returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
    #expect(!LoginController.endsWithTheSession(nil) && !LoginController.endsWithTheSession(quit))
    quit.setAttribute(NSAppleEventDescriptor(enumCode: kAEShutDown), forKeyword: AEKeyword(kAEQuitReason))
    #expect(LoginController.endsWithTheSession(quit))
}

/// Another request of the client ends the sign-in: nobody has cancelled it.
@MainActor
@Test func aSignInThatWasEndedByARequestIsNotCancelled() async throws {
    _ = NSApplication.shared
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let id = try store.add("https://vpn.example.org/").id
    try store.remember(id, enabled: false)
    let worker = try store.attach(try #require(try store.request(.connect, id: id, byPerson: true).launch))
    let over = DispatchSemaphore(value: 0)
    defer { over.signal() }
    var ends = 0
    let controller = LoginController(
        worker, service: FakeService().service, installed: { true },
        open: { _ in
            over.wait()
            throw PulseError.denied
        },
        show: { _ in
            Issue.record("nothing is asked")
            return .alertFirstButtonReturn
        }, quit: { ends += 1 })
    controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    _ = try store.request(.disconnect, id: id)
    let end = ContinuousClock.now.advanced(by: .seconds(60))
    while ends == 0, ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(10)) }
    #expect(try store.status(id).state == .disconnected && store.status(id).failure == nil)
}

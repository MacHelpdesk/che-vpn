import AppKit
import CryptoKit
import Darwin
import Foundation
import LightweightCodeRequirements
import LocalChannel
import Testing
import os

@testable import CheVPNLogin
@testable import NativePulse
@testable import VPNCore

private func scratch() -> (Store, URL) {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-out-\(UUID().uuidString)")
    return (Store(directory: folder), folder)
}
private func open(_ fill: UInt8) throws -> String {
    try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: Data(repeating: fill, count: 32))
        .publicKey.rawRepresentation.base64EncodedString()
}
private func add(_ store: Store, server: String = "192.0.2.7") throws -> String {
    let file = """
        [Interface]
        Address = 10.24.0.31/32
        DNS = 198.51.100.53
        [Peer]
        PublicKey = \(try open(2))
        AllowedIPs = 0.0.0.0/0
        Endpoint = \(server):51820
        """
    return try store.insertOutward(Data(file.utf8), own: try open(1)).0.id
}

// MARK: The pair of keys

private final class FakeKeychain: @unchecked Sendable {
    var item: Result<Data?, Failure>
    var written = [Data]()
    init(_ item: Result<Data?, Failure>) { self.item = item }
    var store: OutwardKey.Keychain {
        .init(
            read: { try self.item.get() },
            add: {
                self.written.append($0)
                self.item = .success($0)
            })
    }
}

// spectra-scenario: outward-connection / The public key is asked for
// spectra-scenario: outward-connection / The public key is asked for / what becomes of the pair
@Test func aPairOfKeysIsMadeOnceAndKept() throws {
    let empty = FakeKeychain(.success(nil))
    let first = try OutwardKey.pair(empty.store)
    #expect(empty.written.count == 1 && Data(base64Encoded: first)?.count == 32)
    #expect(Data(base64Encoded: first) != empty.written[0])
    #expect(try OutwardKey.pair(empty.store) == first && empty.written.count == 1)
    #expect(try OutwardKey.secret(empty.store) == empty.written[0])
    for item in [.failure(.keyUnavailable), .success(Data()), .success(Data(repeating: 1, count: 31))] as [Result<Data?, Failure>] {
        let wrong = FakeKeychain(item)
        #expect(throws: Failure.keyUnavailable) { try OutwardKey.pair(wrong.store) }
        #expect(throws: Failure.keyUnavailable) { try OutwardKey.secret(wrong.store) }
        #expect(wrong.written.isEmpty)
    }
    // A connection makes none: the provider would not know it.
    let none = FakeKeychain(.success(nil))
    #expect(throws: Failure.keyUnavailable) { try OutwardKey.secret(none.store) }
    #expect(none.written.isEmpty)
    // Section 6.1 of RFC 7748.
    func bytes(_ hex: String) -> Data {
        Data(stride(from: 0, to: hex.count, by: 2).map { UInt8(hex.dropFirst($0).prefix(2), radix: 16)! })
    }
    let known = FakeKeychain(.success(bytes("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a")))
    let expected = bytes("8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a")
    #expect(try OutwardKey.pair(known.store) == expected.base64EncodedString())
}

// MARK: Damaged settings

// spectra-scenario: outward-connection / The settings of an outward connection are damaged
// spectra-scenario: outward-connection / The settings of an outward connection are damaged / damaged settings
@Test func damagedSettingsAreStillOutwardAndDoNotStart() async throws {
    let changes: [(inout [String: Any]) -> Void] = [
        { $0["outward"] = nil }, { $0["outward"] = "text" },
        { $0["outward"] = ($0["outward"] as! [String: Any]).merging(["publicKey": "AAAA"]) { $1 } },
        { $0["outward"] = ($0["outward"] as! [String: Any]).merging(["address": "127.0.0.1"]) { $1 } },
        { $0["outward"] = ($0["outward"] as! [String: Any]).merging(["dns": [String]()]) { $1 } },
    ]
    for (index, change) in changes.enumerated() {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let inward = try store.add("https://gate.example.org/").id
        let id = try add(store)
        let file = folder.appendingPathComponent("state.json")
        var state = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        var entries = try #require(state["endpoints"] as? [[String: Any]])
        change(&entries[1])
        state["endpoints"] = entries
        try JSONSerialization.data(withJSONObject: state).write(to: file)
        let listed = try store.snapshot(store.read())
        #expect(listed.map(\.id) == [inward, id] && listed.map(\.direction) == [nil, .outward], "row \(index + 1)")
        let api = API(
            store: store, launch: { _ in Issue.record("the sign-in program was started") },
            network: Network(read: { Surroundings(services: [], routes: []) }, addresses: { _ in [:] }))
        let result = await api.call("vpn_connect", ["profile_id": .string(id)])
        #expect(result.isError == true)
        #expect(try store.status(id).failure == .outwardUnreadable, "row \(index + 1)")
        // The sign-in program looks at it as well, before anything else.
        let entry = try #require(try store.read().endpoints.last)
        #expect(Tunnel.obstacle(entry, installed: { false }) == .outwardUnreadable)
        // The same file again makes it whole.
        #expect(try add(store) == id)
        #expect(try store.read().endpoints.last?.outward != nil)
    }
}

// MARK: A connection

/// The tunnel program in memory, at the other end of the channel.
private final class Helper: LinkBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var log = [String]()
    private let done = DispatchSemaphore(value: 0)
    var events: [String] { lock.withLock { log } }
    private func note(_ text: String) { lock.withLock { log.append(text) } }
    func address(_ plan: TunnelPlan) throws { note("address") }
    func add(_ prefix: String) throws -> Bool? {
        if prefix == "::/1" { note("IPv6") }
        return true
    }
    func remove(_ prefix: String) { if prefix == "::/1" { note("no IPv6") } }
    func setDNS(_ plan: TunnelPlan) throws { note("DNS") }
    func removeDNS() { note("no DNS") }

    func authorize() throws -> Int32 {
        var pair: [Int32] = [-1, -1]
        try #require(cv_pair(&pair) == 0)
        let far = pair[1]
        Thread.detachNewThread {
            let device = socket(AF_UNIX, SOCK_DGRAM, 0)
            _ = NetworkControl.serve(far) { (self, device) }
            close(device)
            close(far)
            self.done.signal()
        }
        return pair[0]
    }
    private func waited() -> Bool { done.wait(timeout: .now() + 10) == .success }
    func ended() async -> Bool { await Task.detached { self.waited() }.value }
}
private let setUp = ["address", "IPv6", "DNS"]
private let givenBack = ["no DNS", "no IPv6"]

/// What an engine does, step by step.
private enum Act { case answers, silent, end, person, wait }

/// Engines in memory. Each does its acts in order, and the next one starts when the one before has ended.
private final class FakeEngine: @unchecked Sendable {
    let lock = NSLock()
    private var runs: [[Act]]
    private(set) var started = 0
    private(set) var stopped = 0
    private(set) var given = [EngineSettings]()
    let store: Store
    let id: String
    init(_ runs: [[Act]], _ store: Store, _ id: String) { (self.runs, self.store, self.id) = (runs, store, id) }

    func start(_ settings: EngineSettings, _ device: Int32) throws -> EngineLink {
        #expect(fcntl(device, F_GETFD) >= 0)
        let acts = lock.withLock {
            started += 1
            given.append(settings)
            return runs.isEmpty ? [] : runs.removeFirst()
        }
        let (stream, feed) = AsyncStream.makeStream(of: EngineReport.self)
        _ = Task {
            for act in acts {
                // Each state is looked at before the next one comes.
                try await Task.sleep(for: .milliseconds(60))
                switch act {
                case .answers: feed.yield(.answers)
                case .silent: feed.yield(.silent)
                case .end: feed.finish()
                case .person: _ = try store.request(.disconnect, id: id)
                case .wait: break
                }
            }
        }
        return EngineLink(reports: stream) { self.lock.withLock { self.stopped += 1 } }
    }
}

/// Runs an outward connection to its end. Gives the states it went through, in order.
private func connect(
    _ runs: [[Act]], server: String = "192.0.2.7", addresses: [UInt32]? = nil, patience: Int = 1
) async throws -> (states: [VPNState], event: TunnelEvent, helper: Helper, engine: FakeEngine, status: Status) {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let id = try add(store, server: server)
    let worker = try store.attach(try #require(try store.request(.connect, id: id).launch))
    let helper = Helper()
    let engine = FakeEngine(runs, store, id)
    let states = OSAllocatedUnfairLock(initialState: [VPNState]())
    let parts = Tunnel.OutwardParts(
        secret: { Data(repeating: 1, count: 32) }, addresses: { _ in addresses ?? [] }, start: engine.start,
        authorize: helper.authorize, patience: patience, pause: { _ in })
    let event = await Tunnel.runOutward(worker, parts) { state in
        states.withLock { if $0.last != state { $0.append(state) } }
    }
    _ = FailureAlert.record(event, worker)
    let status = try store.status(id)
    return (states.withLock { $0 }, event, helper, engine, status)
}

// spectra-scenario: outward-connection / An outward connection is started
// spectra-scenario: outward-connection / An outward connection is started / how a start ends
@Test func anOutwardConnectionCountsAfterTheFirstHandshake() async throws {
    let rows: [([Act], [VPNState], TunnelEvent)] = [
        ([.answers, .person], [.connected], .disconnected),
        ([], [], .failed(.noHandshake, established: false)),
        ([.silent], [], .failed(.noHandshake, established: false)),
        ([.end], [], .failed(.helperUnavailable, established: false)),
        ([.person], [], .disconnected),
    ]
    for (index, (acts, states, event)) in rows.enumerated() {
        let run = try await connect([acts], patience: event == .failed(.noHandshake, established: false) ? 1 : 60)
        #expect(run.states == states && run.event == event, "row \(index + 1): \(run.states) \(run.event)")
        #expect(await run.helper.ended() && run.helper.events == setUp + givenBack, "row \(index + 1)")
        #expect(run.engine.started == 1 && run.engine.stopped == 1, "row \(index + 1)")
        let (given, key) = (try #require(run.engine.given.first), try open(2))
        #expect(given.server == "192.0.2.7:51820" && given.publicKey == key)
        #expect(given.privateKey == Data(repeating: 1, count: 32).base64EncodedString())
    }
}

// spectra-scenario: outward-connection / The name of the server cannot be looked up
@Test func aServerWithoutAnAddressLeavesTheNetworkAlone() async throws {
    for addresses in [[], [0x7f00_0001]] as [[UInt32]] {
        let run = try await connect([[]], server: "vpn.example.org", addresses: addresses)
        #expect(run.event == .failed(.transportError, established: false) && run.engine.started == 0)
        #expect(run.helper.events.isEmpty)
    }
    let found = try await connect([[.answers, .person]], server: "vpn.example.org", addresses: [0xc000_0208], patience: 60)
    #expect(found.event == .disconnected && found.engine.given.first?.server == "192.0.2.8:51820")
}

// spectra-scenario: outward-connection / The server stops answering
// spectra-scenario: outward-connection / The server stops answering / states while traffic is held
@Test func trafficIsHeldWhileTheServerDoesNotAnswer() async throws {
    let rows: [([[Act]], [VPNState], Int)] = [
        ([[.answers, .silent, .answers, .person]], [.connected, .reconnecting, .connected], 1),
        ([[.answers, .silent, .person]], [.connected, .reconnecting], 1),
        ([[.answers, .end], [.answers, .person]], [.connected, .reconnecting, .connected], 2),
        // One that does not come up is started again as well, and nothing is given back meanwhile.
        ([[.answers, .end], [.end], [.wait, .answers, .person]], [.connected, .reconnecting, .connected], 3),
    ]
    for (index, (runs, states, started)) in rows.enumerated() {
        let run = try await connect(runs, patience: 60)
        #expect(run.states == states && run.event == .disconnected, "row \(index + 1): \(run.states) \(run.event)")
        // Nothing was asked of the tunnel program between the set-up and the end.
        #expect(await run.helper.ended() && run.helper.events == setUp + givenBack, "row \(index + 1)")
        #expect(run.engine.started == started && run.engine.stopped == started, "row \(index + 1)")
    }
}

// MARK: The sign-in program

/// It asks the person about the server and all traffic, and shows neither a page nor a question about a sign-in.
@MainActor
@Test func anAIToolCannotOpenAnOutwardConnectionAlone() async throws {
    _ = NSApplication.shared
    for (byPerson, allowed) in [(false, true), (false, false), (true, true)] {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = try add(store)
        let worker = try store.attach(try #require(try store.request(.connect, id: id, byPerson: byPerson).launch))
        var shown = [String]()
        var ends = 0
        let helper = Helper()
        let engine = FakeEngine([[.end]], store, id)
        let controller = LoginController(
            worker, service: FakeService().service, installed: { true },
            open: { _ in
                Issue.record("a gateway was asked")
                throw PulseError.denied
            },
            show: {
                shown.append($0.messageText + $0.informativeText)
                return allowed ? .alertFirstButtonReturn : .alertSecondButtonReturn
            }, quit: { ends += 1 },
            outward: Tunnel.OutwardParts(
                secret: { Data(repeating: 1, count: 32) }, addresses: { _ in [] }, start: engine.start,
                authorize: helper.authorize, patience: 60, pause: { _ in }))
        controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        let end = ContinuousClock.now.advanced(by: .seconds(60))
        while ends == 0, ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(10)) }
        #expect(ends == 1)
        if !byPerson {
            #expect(shown.first?.contains("192.0.2.7:51820") == true && shown.first?.contains("所有流量") == true)
        }
        #expect(!shown.contains { $0.contains("記住") || $0.contains("登入頁") })
        #expect(engine.started == (allowed ? 1 : 0))
        #expect(try store.status(id).failure == (allowed ? .helperUnavailable : .loginCancelled))
    }
}

/// The words of the menu bar while nothing gets out.
@MainActor
@Test func theMenuSaysThatTheNetworkIsHeld() {
    #expect(LoginController.title(.reconnecting, outward: true).contains("網路暫停"))
    #expect(LoginController.title(.reconnecting, outward: true).contains("沒有回應"))
    #expect(!LoginController.title(.reconnecting, outward: false).contains("暫停"))
}

// MARK: The engine that is built

private final class ThisBuild {}
private let engineProgram = Bundle(for: ThisBuild.self).bundleURL.deletingLastPathComponent()
    .appendingPathComponent("che-vpn-wireguard")

/// The settings arrive at the real program, which refuses what is no interface, and its end is noticed.
@Test(.enabled(if: FileManager.default.isExecutableFile(atPath: engineProgram.path), "make test builds it"))
func theEngineIsStartedOverItsChannel() async throws {
    let settings = EngineSettings(
        privateKey: Data(repeating: 1, count: 32).base64EncodedString(), publicKey: try open(2), server: "192.0.2.7:51820")
    let device = socket(AF_UNIX, SOCK_DGRAM, 0)
    defer { close(device) }
    let link = try Engine.start(engineProgram, settings, device, requirement: nil)
    for await report in link.reports { Issue.record("\(report)") }
    link.stop()
    // This build has no signature of a developer, so nothing could tell the engine from another program.
    #expect(throws: Failure.helperUnavailable) { try Engine.start(settings, device) }
    #expect(throws: Failure.helperUnavailable) {
        try Engine.start(URL(fileURLWithPath: "/nowhere/che-vpn-wireguard"), settings, device, requirement: nil)
    }
}

/// A program in the place of the engine is stopped by the system before it does anything. One that started first and
/// became the engine later could have left a process behind that reads the private key.
@Test(arguments: [("com.apple.sh", true), ("com.apple.other", false)])
func onlyTheProgramOfTheRequirementIsStarted(identifier: String, starts: Bool) async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-engine-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let mark = folder.appendingPathComponent("ran")
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = ["-c", ": > \"$0\"", mark.path]
    process.launchRequirement = try .allOf { SigningIdentifier(identifier); ValidationCategory(.platform) }
    try? process.run()
    process.waitUntilExit()
    #expect(FileManager.default.fileExists(atPath: mark.path) == starts)
}

/// The engine is the one of the same developer. Without a developer there is no requirement, and nothing is started.
@Test func theEngineIsTheOneOfTheSameDeveloper() throws {
    #expect(try CodeRule.launch(CodeRule.engine, team: nil) == nil)
    #expect(try CodeRule.launch(CodeRule.engine, team: "no team") == nil)
    let asked = try #require(try CodeRule.launch(CodeRule.engine, team: "ABCDE12345"))
    let text = String(decoding: try PropertyListEncoder().encode(asked), as: UTF8.self)
    #expect(text.contains(CodeRule.engine) && text.contains("ABCDE12345"), "\(text)")
}

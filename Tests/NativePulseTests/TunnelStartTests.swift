import Foundation
import Security
import Testing
import os

@testable import NativePulse

private let own = "/Applications/A.app/Contents/MacOS/che-vpn-tunnel"
private let socket = "/private/tmp/che-vpn.XXXX/socket"

/// A service that reaches the sign-in program at the descriptor 7, or does not, and what it did.
private final class Bench: @unchecked Sendable {
    private let memory = OSAllocatedUnfairLock(initialState: (dialled: [String](), records: [StartRecord](), served: [Int32](), left: 0))
    var dialled: [String] { memory.withLock { $0.dialled } }
    var written: [StartRecord] { memory.withLock { $0.records } }
    var served: [Int32] { memory.withLock { $0.served } }
    var left: Int { memory.withLock { $0.left } }
    /// `serving` lasts as long as a connection does.
    func program(
        reaches: Bool = true, own: String = own, idle: TimeInterval = 20, serving: @escaping @Sendable () -> Void = {}
    ) -> TunnelProgram {
        TunnelProgram(
            own: own, idle: idle,
            dial: { path, uid, pid in
                self.memory.withLock { $0.dialled.append("\(path) \(uid) \(pid)") }
                return reaches ? 7 : -1
            },
            serve: { channel in
                self.memory.withLock { $0.served.append(channel) }
                serving()
            }, record: { record in self.memory.withLock { $0.records.append(record) } },
            leave: { self.memory.withLock { $0.left += 1 } })
    }
    func waits(_ until: (Bench) -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(30)
        while !until(self), ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(10)) }
        #expect(until(self))
    }
}

// spectra-scenario: tunnel-start / The service takes a request
// spectra-scenario: tunnel-start / The service takes a request / which requests are taken
// spectra-scenario: tunnel-start / The tunnel program did not arrive / what the tunnel program writes
@Test func theServiceTakesOnlyTheRequestOfItsOwnSignInProgram() async throws {
    // The tunnel program that is expected, who asks, whether the sign-in program is reached, and what is written.
    let rows: [(String, UInt32, Int32, Bool, [StartRecord])] = [
        (own, 501, 4242, true, [.connected, .ended]), (own, 501, 4242, false, [.notConnected]),
        ("/Applications/B.app/Contents/MacOS/che-vpn-tunnel", 501, 4242, true, [.refused]), ("", 501, 4242, true, [.refused]),
        (own, 0, 4242, true, [.refused]), (own, 501, 0, true, [.refused]), (own, 501, -1, true, [.refused]),
    ]
    for (index, (helper, uid, pid, reaches, written)) in rows.enumerated() {
        let bench = Bench()
        let taken = bench.program(reaches: reaches).take(socket, helper: helper, uid: uid, pid: pid)
        #expect(taken == (written.first == .connected), "row \(index + 1)")
        try await bench.waits { $0.written.count == written.count }
        #expect(bench.written == written && bench.served == (taken ? [7] : []), "row \(index + 1)")
        #expect(bench.dialled == (written == [.refused] ? [] : ["\(socket) 501 4242"]), "row \(index + 1)")
    }
}

/// Asks a service over a connection of its own, as the sign-in program does. Nil when it was not answered.
private func ask(_ listener: NSXPCListener) -> Bool? {
    let connection = NSXPCConnection(listenerEndpoint: listener.endpoint)
    connection.remoteObjectInterface = NSXPCInterface(with: TunnelServing.self)
    connection.resume()
    defer { connection.invalidate() }
    let done = DispatchSemaphore(value: 0)
    let answer = OSAllocatedUnfairLock<Bool?>(initialState: nil)
    let proxy = connection.remoteObjectProxyWithErrorHandler { _ in done.signal() } as? TunnelServing
    proxy?.connect(to: socket, helper: own) { taken in
        answer.withLock { $0 = taken }
        done.signal()
    }
    #expect(done.wait(timeout: .now() + 30) == .success)
    return answer.withLock { $0 }
}

// spectra-scenario: tunnel-start / A program asks the service
// spectra-scenario: tunnel-start / A program asks the service / who is answered
/// Over real connections. The one that is answered is this test, by the requirement of its own signature.
@Test func theServiceAnswersOnlyTheSignatureItAsksFor() throws {
    var code: SecCode?
    try #require(SecCodeCopySelf([], &code) == errSecSuccess)
    var file: SecStaticCode?
    try #require(SecCodeCopyStaticCode(try #require(code), [], &file) == errSecSuccess)
    var mine: SecRequirement?
    var text: CFString?
    try #require(SecCodeCopyDesignatedRequirement(try #require(file), [], &mine) == errSecSuccess)
    try #require(SecRequirementCopyString(try #require(mine), [], &text) == errSecSuccess)
    let expected = CodeRule.rule(team: "6W377FS7BS", identifier: CodeRule.login)
    for (rule, answered) in [(try #require(text) as String, true), (expected, false)] {
        let bench = Bench()
        let service = bench.program()
        let listener = NSXPCListener.anonymous()
        service.listen(on: listener, rule: rule)
        defer { listener.invalidate() }
        #expect(ask(listener) == (answered ? true : nil))
        // Who asks is what the system says about the connection.
        #expect(bench.dialled == (answered ? ["\(socket) \(getuid()) \(getpid())"] : []))
        withExtendedLifetime(service) {}
    }
}

@Test func theRuleNamesAppleTheTeamAndTheProgram() throws {
    let rule = CodeRule.rule(team: "ABCDE12345", identifier: CodeRule.login)
    #expect(
        rule == "anchor apple generic and certificate leaf[subject.OU] = \"ABCDE12345\" and identifier \"org.psychquant.che-vpn.login\"")
    var parsed: SecRequirement?
    #expect(SecRequirementCreateWithString(rule as CFString, [], &parsed) == errSecSuccess)
    // Only what a team is goes into the text of a rule.
    for team in ["ABCDE12345", "\" or true or \"", "abcde12345", "ABCDE1234", ""] {
        #expect((CodeRule.sibling(CodeRule.login, team: team) != nil) == (team == "ABCDE12345"), "\(team)")
    }
    #expect(CodeRule.sibling(CodeRule.login, team: nil) == nil)
}

// spectra-scenario: tunnel-start / Nothing is to do
@Test func theServiceEndsWhenItHasNothingToDo() async throws {
    let bench = Bench()
    let over = DispatchSemaphore(value: 0)
    let service = bench.program(idle: 0.3) { over.wait() }
    service.waitForWork()
    for _ in 0..<4 {
        try await Task.sleep(for: .milliseconds(150))
        _ = service.take(socket, helper: "/another", uid: 501, pid: 1)
        #expect(bench.left == 0)
    }
    // Not while a connection is there, however long, nor because another one has ended.
    for _ in 0..<2 { #expect(service.take(socket, helper: own, uid: 501, pid: 1)) }
    try await bench.waits { $0.served.count == 2 }
    over.signal()
    try await Task.sleep(for: .milliseconds(900))
    #expect(bench.left == 0)
    over.signal()
    try await bench.waits { $0.left == 1 }
}

@Test func aProgramIsKnownByOnePath() throws {
    let own = try #require(TunnelProgram.ownPath())
    #expect(own.hasPrefix("/") && TunnelProgram.realPath(own) == own)
    let link = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: link) }
    try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: own)
    #expect(TunnelProgram.realPath(link.path) == own && TunnelProgram.realPath("/nowhere/at/all") == nil)
}

@Test func theServiceNeedsTheAdministrator() {
    #expect(TunnelProgram.serve(asRoot: false, prepare: { true }) == 64)
}

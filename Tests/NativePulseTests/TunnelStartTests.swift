import Foundation
import LocalChannel
import Security
import Testing
import os

@testable import NativePulse

private let own = "/Applications/A.app/Contents/MacOS/che-vpn-tunnel"

/// Something for the service to take: it closes what it is given.
private func channel() -> Int32 { open("/dev/null", O_RDONLY | O_CLOEXEC) }

/// A service, and what it did.
private final class Bench: @unchecked Sendable {
    private let memory = OSAllocatedUnfairLock(initialState: (records: [StartRecord](), served: [Int32](), left: 0))
    var written: [StartRecord] { memory.withLock { $0.records } }
    var served: [Int32] { memory.withLock { $0.served } }
    var left: Int { memory.withLock { $0.left } }
    /// `serving` lasts as long as a connection does.
    func program(
        owner: UInt32 = getuid(), idle: TimeInterval = 20, serving: @escaping @Sendable (Int32) -> Void = { _ in }
    ) -> TunnelProgram {
        TunnelProgram(
            own: own, owner: owner, idle: idle,
            serve: { channel in
                self.memory.withLock { $0.served.append(channel) }
                serving(channel)
                close(channel)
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
    let other = "/Applications/B.app/Contents/MacOS/che-vpn-tunnel"
    // The tunnel program that is expected, who asks, whether there is a channel, and whether it is taken.
    let rows: [(String, UInt32, Bool, Bool)] = [
        (own, 501, true, true), (own, 501, false, false), (other, 501, true, false), ("", 501, true, false),
        // The administrator, and another account of this Mac.
        (own, 0, true, false), (own, 502, true, false),
    ]
    for (index, (helper, uid, given, taken)) in rows.enumerated() {
        let bench = Bench()
        let end = given ? channel() : -1
        let answer = bench.program(owner: uid == 0 ? 0 : 501).take(end, helper: helper, uid: uid)
        #expect(answer == (taken ? .taken : .refused), "row \(index + 1)")
        try await bench.waits { $0.written.count == (taken ? 2 : 1) }
        #expect(bench.written == (taken ? [.connected, .ended] : [.refused]), "row \(index + 1)")
        #expect(bench.served == (taken ? [end] : []), "row \(index + 1)")
    }
}

/// One that is refused is closed: the other side notices it.
@Test func theChannelOfARefusedRequestIsClosed() throws {
    var ends: [Int32] = [-1, -1]
    try #require(cv_pair(&ends) == 0)
    defer { close(ends[0]) }
    #expect(Bench().program(owner: 501).take(ends[1], helper: own, uid: 502) == .refused)
    var byte: UInt8 = 0
    #expect(recv(ends[0], &byte, 1, MSG_DONTWAIT) == 0)
}

/// Asks a service over a connection of its own, as the sign-in program does. Nil when it was not answered.
private func ask(_ listener: NSXPCListener, over channel: FileHandle) -> TunnelAnswer? {
    let connection = NSXPCConnection(listenerEndpoint: listener.endpoint)
    connection.remoteObjectInterface = NSXPCInterface(with: TunnelServing.self)
    connection.resume()
    defer { connection.invalidate() }
    let done = DispatchSemaphore(value: 0)
    let answer = OSAllocatedUnfairLock<TunnelAnswer?>(initialState: nil)
    let proxy = connection.remoteObjectProxyWithErrorHandler { _ in done.signal() } as? TunnelServing
    proxy?.connect(over: channel, helper: own) { taken in
        answer.withLock { $0 = TunnelAnswer(rawValue: taken) }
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
        // It greets over the channel that it was given.
        let service = bench.program(serving: { _ = send($0, "x", 1, 0) })
        let listener = NSXPCListener.anonymous()
        service.listen(on: listener, rule: rule)
        defer { listener.invalidate() }
        var ends: [Int32] = [-1, -1]
        try #require(cv_pair(&ends) == 0)
        defer { close(ends[0]) }
        let theirs = FileHandle(fileDescriptor: ends[1], closeOnDealloc: true)
        // Who asks is what the system says about the connection: the program serves this account only.
        #expect(ask(listener, over: theirs) == (answered ? .taken : nil))
        try theirs.close()
        var byte: UInt8 = 0
        // The end of the service is the last one: when that is closed, nothing more comes.
        if answered { #expect(recv(ends[0], &byte, 1, 0) == 1 && byte == UInt8(ascii: "x")) }
        #expect(recv(ends[0], &byte, 1, 0) == 0)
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
    let service = bench.program(owner: 501, idle: 0.3, serving: { _ in over.wait() })
    service.waitForWork()
    for _ in 0..<4 {
        try await Task.sleep(for: .milliseconds(150))
        _ = service.take(channel(), helper: "/another", uid: 501)
        #expect(bench.left == 0)
    }
    // Not while a connection is there, however long, nor because another one has ended.
    for _ in 0..<2 { #expect(service.take(channel(), helper: own, uid: 501) == .taken) }
    try await bench.waits { $0.served.count == 2 }
    over.signal()
    try await Task.sleep(for: .milliseconds(900))
    #expect(bench.left == 0)
    // It says so: whoever asks must not end it.
    service.isBusy { #expect($0) }
    #expect(service.take(-1, helper: "", uid: 501) == .busy)
    #expect(service.take(channel(), helper: own, uid: 502) == .busy)
    over.signal()
    try await bench.waits { $0.left == 1 }
    service.isBusy { #expect(!$0) }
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

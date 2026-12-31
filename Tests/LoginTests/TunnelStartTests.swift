import Darwin
import Foundation
import LocalChannel
import Testing
import os

@testable import CheVPNLogin
@testable import NativePulse
@testable import Packaging
@testable import VPNCore

/// The place where the sign-in program waits, with a real program in the role of the tunnel program.
private final class Meeting {
    let listener: Int32
    let path: String
    private var programs: [Process] = []
    static let program = "/usr/bin/nc"

    init() throws {
        var buffer = [CChar](repeating: 0, count: 108)
        listener = cv_listen(&buffer, buffer.count)
        path = buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        try #require(listener >= 0)
    }

    deinit {
        for program in programs where program.isRunning { program.terminate() }
        cv_dispose(listener, path)
    }

    /// Starts a program that connects and stays until it is told to leave.
    func arrive() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: Self.program)
        process.arguments = ["-U", path]
        process.standardInput = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        programs.append(process)
    }

    func leave() {
        for program in programs {
            program.terminate()
            while program.isRunning { usleep(5000) }
        }
    }

    var isKnocking: Bool {
        var item = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
        return poll(&item, 1, 0) == 1
    }

    func waitForKnock() { while !isKnocking { usleep(5000) } }

    /// The failure of the wait, or nil when a program was accepted.
    func result(
        program: String = Meeting.program, patience: Duration = .milliseconds(200),
        record: (StartRecord) -> Void = { _ in }
    ) -> Failure? {
        do {
            close(try Tunnel.acceptHelper(listener, owner: getuid(), program: program, patience: patience, record: record))
            return nil
        } catch { return error as? Failure ?? .unrecognized }
    }
}

// spectra-scenario: tunnel-start / The tunnel program connects
// spectra-scenario: tunnel-start / The tunnel program connects / how the wait for the tunnel program ends
// spectra-scenario: tunnel-start / The tunnel program did not arrive / what the sign-in program writes

@Test func aTunnelProgramThatConnectsIsAccepted() throws {
    let meeting = try Meeting()
    try meeting.arrive()
    var written = [StartRecord]()
    #expect(meeting.result(patience: .seconds(60), record: { written.append($0) }) == nil)
    #expect(written == [.accepted])
}

@Test func aTunnelProgramThatNeverConnectsIsATimeout() throws {
    var written = [StartRecord]()
    #expect(try Meeting().result(record: { written.append($0) }) == .timeout)
    #expect(written == [.missing])
}

@Test func aTunnelProgramThatHasLeftIsATimeout() throws {
    let meeting = try Meeting()
    try meeting.arrive()
    meeting.waitForKnock()
    meeting.leave()
    var written = [StartRecord]()
    #expect(meeting.result(record: { written.append($0) }) == .timeout)
    #expect(written == [.notAccepted, .missing])
}

@Test func anotherProgramInItsPlaceIsRefused() throws {
    let meeting = try Meeting()
    try meeting.arrive()
    meeting.waitForKnock()
    var written = [StartRecord]()
    #expect(meeting.result(program: "/bin/sh", record: { written.append($0) }) == .timeout)
    #expect(written == [.notAccepted, .missing])
}

@Test func theWaitGoesOnAfterAnotherProgramWasRefused() throws {
    let meeting = try Meeting()
    let other = cv_dial(meeting.path, getuid(), getpid())
    try #require(other >= 0)
    defer { close(other) }
    var written = [StartRecord]()
    let failure = meeting.result(patience: .seconds(60)) {
        written.append($0)
        if $0 == .notAccepted { #expect(throws: Never.self) { try meeting.arrive() } }
    }
    #expect(failure == nil)
    #expect(written == [.notAccepted, .accepted])
}

/// A service in memory: what it says about itself, what it was asked, and what it does with that.
final class FakeService: @unchecked Sendable {
    struct Memory {
        var states: [TunnelService.State]
        var answers: [Bool]
        var steps = [String]()
    }
    let memory: OSAllocatedUnfairLock<Memory>
    /// The last state and the last answer stay.
    init(_ states: [TunnelService.State] = [.allowed], answers: [Bool] = [true]) {
        memory = .init(initialState: Memory(states: states, answers: answers))
    }
    var steps: [String] { memory.withLock { $0.steps } }
    func set(_ state: TunnelService.State) { memory.withLock { $0.states = [state] } }
    var service: TunnelService {
        TunnelService(
            state: { self.memory.withLock { $0.states.count > 1 ? $0.states.removeFirst() : $0.states[0] } },
            register: { self.memory.withLock { $0.steps.append("register") } },
            unregister: { self.memory.withLock { $0.steps.append("unregister") } },
            start: { socket, helper in
                self.memory.withLock {
                    $0.steps.append("start \(socket) \(helper)")
                    return $0.answers.count > 1 ? $0.answers.removeFirst() : $0.answers[0]
                }
            }, openSettings: { self.memory.withLock { $0.steps.append("settings") } }, pause: {})
    }
}

// spectra-scenario: tunnel-start / The service is asked for a connection
// spectra-scenario: tunnel-start / The service is asked for a connection / how often the service is asked
@Test func aServiceThatDoesNotAnswerIsRegisteredAgainOnce() {
    let again = ["unregister", "register"]
    // What it says about itself each time it is asked about, what it answers, what is done, and the failure.
    let rows: [([TunnelService.State], [Bool], [String], Failure?, [StartRecord])] = [
        ([.allowed], [true], ["start s h"], nil, []),
        ([.allowed], [false, true], ["start s h"] + again + ["start s h"], nil, [.serviceSilent]),
        // The system needs a moment to take it again.
        ([.allowed, .missing, .missing, .allowed], [false, true], ["start s h"] + again + ["register", "register", "start s h"], nil, [.serviceSilent]),
        ([.allowed], [false], ["start s h"] + again + ["start s h"], .timeout, [.serviceSilent, .serviceSilent]),
        ([.needsPermission], [false], ["start s h"], .notAuthorized, [.serviceSilent]),
        ([.allowed, .needsPermission], [false], ["start s h"] + again, .notAuthorized, [.serviceSilent]),
    ]
    for (index, (states, answers, steps, failure, records)) in rows.enumerated() {
        let fake = FakeService(states, answers: answers)
        var written = [StartRecord]()
        var found: Failure?
        do { try fake.service.launch(socket: "s", helper: "h", record: { written.append($0) }) } catch { found = error as? Failure }
        #expect(found == failure && fake.steps == steps && written == records, "row \(index + 1): \(fake.steps)")
    }
    // One that never comes back is not waited for without end.
    let gone = FakeService([.missing], answers: [false])
    #expect(throws: Failure.timeout) { try gone.service.launch(socket: "s", helper: "h", record: { _ in }) }
    #expect(gone.steps.count < 100)
}

/// This build of the tests has no signature of a developer: nothing is registered on this Mac, whatever is asked.
@Test func aBuildWithoutADeveloperSignatureHasNoService() {
    #expect(CodeRule.sibling(CodeRule.tunnel) == nil)
    #expect(TunnelService.system.state() == .missing && TunnelService.system.prepare() == .missing)
    #expect(!TunnelService.system.start("/private/tmp/che-vpn.XXXX/socket", "/a"))
}

/// The names are written in the signatures by the packaging, and asked for by the programs.
@Test func theProgramsAskForTheNamesTheyAreSignedWith() {
    #expect(CodeRule.login == Identity.login && CodeRule.tunnel == Identity.tunnel && TunnelProgram.service == Identity.service)
}

// spectra-scenario: tunnel-start / The person looks at the service or removes it
@Test func theServiceIsShownAndRemoved() {
    for (state, word) in [(TunnelService.State.allowed, "已允許"), (.needsPermission, "還沒有允許"), (.missing, "沒有登記")] {
        let fake = FakeService([state])
        let text = fake.service.answer([])
        #expect(text?.hasPrefix(word) == true && fake.steps.isEmpty, "\(state)")
        #expect((text?.contains("系統設定") == true) == (state != .missing), "\(state)")
    }
    let fake = FakeService()
    let text = fake.service.answer(["off"])
    #expect(fake.steps == ["unregister"] && text?.contains("已取消登記") == true && text?.contains("系統設定") == true)
    for wrong in [["on"], ["off", "off"], [""]] { #expect(fake.service.answer(wrong) == nil) }
    #expect(fake.steps == ["unregister"])
}

// spectra-scenario: tunnel-start / The failure is shown
// spectra-scenario: tunnel-start / The failure is shown / what a late tunnel program is reported as
@Test func aLateTunnelProgramIsNotBlamedOnTheInstallation() {
    #expect(NextAction.forStatus(.failed, phase: .systemApproval, failure: .timeout) == .retry)
    #expect(!Failure.timeout.message.contains("安裝"))
}

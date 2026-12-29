import Darwin
import Foundation
import LocalChannel
import NativePulse
import Testing

@testable import CheVPNLogin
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
    func arrive(startedBy shell: String? = nil) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell == nil ? Self.program : "/bin/sh")
        process.arguments = shell.map { ["-c", $0, "sh", Self.program, path] } ?? ["-U", path]
        process.standardInput = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        programs.append(process)
    }

    var starter: Process { programs[0] }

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
        record: (StartRecord) -> Void = { _ in }, ended: () -> Int32?
    ) -> Failure? {
        do {
            close(
                try Tunnel.acceptHelper(
                    listener, owner: getuid(), program: program, patience: patience, record: record, ended: ended))
            return nil
        } catch { return error as? Failure ?? .unrecognized }
    }
}

// spectra-scenario: tunnel-start / The person answers the authorization dialog
// spectra-scenario: tunnel-start / The person answers the authorization dialog / how the wait for the tunnel program ends
// spectra-scenario: tunnel-start / The tunnel program did not arrive / what the sign-in program writes

/// No clock: the program that asks is asked about for the second time since the knock only by a wait that did not
/// accept in between. Then the tunnel program leaves, as the real one does when it gets no configuration.
@Test func aTunnelProgramIsAcceptedBeforeTheProgramThatAsksEnds() throws {
    let meeting = try Meeting()
    try meeting.arrive()
    var asked = 0
    let failure = meeting.result {
        guard meeting.isKnocking else { return nil }
        asked += 1
        if asked == 1 { return nil }
        meeting.leave()
        return 0
    }
    #expect(failure == nil)
}

/// The same with a real program in the role of the one that asks. It ends only when this test is over.
@Test func theProgramThatAsksIsNeitherWaitedForNorEnded() throws {
    let meeting = try Meeting()
    try meeting.arrive(startedBy: "\"$1\" -U \"$2\" <&0 & wait")
    let starter = meeting.starter
    #expect(meeting.result { Tunnel.exitStatus(starter) } == nil)
    #expect(starter.isRunning)
}

@Test func aTunnelProgramThatConnectsAfterTheProgramThatAsksEndedIsAccepted() throws {
    let meeting = try Meeting()
    var started = false
    let failure = meeting.result(patience: .seconds(60)) {
        if !started { #expect(throws: Never.self) { try meeting.arrive() } }
        started = true
        return 0
    }
    #expect(failure == nil)
}

@Test func aTunnelProgramThatNeverConnectsIsATimeout() throws {
    var written = [StartRecord]()
    #expect(try Meeting().result(record: { written.append($0) }) { 0 } == .timeout)
    #expect(written == [.missing])
}

@Test func aTunnelProgramThatHasLeftIsATimeout() throws {
    let meeting = try Meeting()
    try meeting.arrive()
    meeting.waitForKnock()
    meeting.leave()
    var written = [StartRecord]()
    #expect(meeting.result(record: { written.append($0) }) { 0 } == .timeout)
    #expect(written == [.notAccepted, .missing])
}

@Test func anotherProgramInItsPlaceIsRefused() throws {
    let meeting = try Meeting()
    try meeting.arrive()
    meeting.waitForKnock()
    var written = [StartRecord]()
    #expect(meeting.result(program: "/bin/sh", record: { written.append($0) }) { 0 } == .timeout)
    #expect(written == [.notAccepted, .missing])
}

@Test func theWaitGoesOnAfterAnotherProgramWasRefused() throws {
    let meeting = try Meeting()
    let other = cv_dial(meeting.path, getuid(), getpid())
    try #require(other >= 0)
    defer { close(other) }
    var asked = 0
    var written = [StartRecord]()
    let failure = meeting.result(patience: .seconds(60), record: { written.append($0) }) {
        asked += 1
        if asked == 2 { #expect(throws: Never.self) { try meeting.arrive() } }
        return 0
    }
    #expect(failure == nil)
    #expect(asked >= 2)
    #expect(written == [.notAccepted, .accepted])
}

@Test func aRefusedAuthorizationIsReportedAsThat() throws {
    // The person did not allow it, so nothing was to arrive.
    var written = [StartRecord]()
    #expect(try Meeting().result(record: { written.append($0) }) { 1 } == .notAuthorized)
    #expect(written.isEmpty)
}

// spectra-scenario: tunnel-start / The failure is shown
// spectra-scenario: tunnel-start / The failure is shown / what a late tunnel program is reported as
@Test func aLateTunnelProgramIsNotBlamedOnTheInstallation() {
    #expect(NextAction.forStatus(.failed, phase: .systemApproval, failure: .timeout) == .retry)
    #expect(!Failure.timeout.message.contains("安裝"))
}

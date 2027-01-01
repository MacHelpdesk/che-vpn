import Darwin
import Foundation
import LocalChannel
import Testing
import os

@testable import CheVPNLogin
@testable import NativePulse
@testable import Packaging
@testable import VPNCore

/// A service in memory: what it says about itself, what it was asked, and what it does with that.
final class FakeService: @unchecked Sendable {
    struct Memory {
        var states: [TunnelService.State]
        var answers: [TunnelAnswer?]
        var unregisters = true
        /// The last one stays.
        var busy = [false]
        /// The last channel it was given, a copy of its own.
        var taken: Int32 = -1
        var steps = [String]()
    }
    let memory: OSAllocatedUnfairLock<Memory>
    /// The last state and the last answer stay.
    init(_ states: [TunnelService.State] = [.allowed], answers: [TunnelAnswer?] = [.taken]) {
        memory = .init(initialState: Memory(states: states, answers: answers))
    }
    var steps: [String] { memory.withLock { $0.steps } }
    func set(_ state: TunnelService.State) { memory.withLock { $0.states = [state] } }
    var service: TunnelService {
        TunnelService(
            isSigned: true,
            state: { self.memory.withLock { $0.states.count > 1 ? $0.states.removeFirst() : $0.states[0] } },
            register: { self.memory.withLock { $0.steps.append("register") } },
            unregister: {
                self.memory.withLock {
                    $0.steps.append("unregister")
                    return $0.unregisters
                }
            },
            start: { channel, helper in
                self.memory.withLock {
                    $0.steps.append("start \(helper)")
                    $0.taken = dup(channel.fileDescriptor)
                    return $0.answers.count > 1 ? $0.answers.removeFirst() : $0.answers[0]
                }
            }, isBusy: { self.memory.withLock { $0.busy.count > 1 ? $0.busy.removeFirst() : $0.busy[0] } },
            openSettings: { self.memory.withLock { $0.steps.append("settings") } }, pause: {})
    }
}

// spectra-scenario: tunnel-start / The service is asked for a connection
// spectra-scenario: tunnel-start / The service is asked for a connection / how often the service is asked
// spectra-scenario: tunnel-start / The tunnel program did not arrive / what the sign-in program writes
@Test func aServiceThatDoesNotAnswerIsRegisteredAgainOnce() {
    let again = ["unregister", "register"]
    // What it says about itself each time it is asked about, what it answers, what is done, and the failure.
    let rows: [([TunnelService.State], [TunnelAnswer?], [String], Failure?, [StartRecord])] = [
        ([.allowed], [.taken], ["start h"], nil, [.accepted]),
        ([.allowed], [nil, .taken], ["start h"] + again + ["start h"], nil, [.serviceSilent, .accepted]),
        // The system needs a moment to take it again.
        ([.allowed, .missing, .missing, .allowed], [.refused, .taken], ["start h"] + again + ["register", "register", "start h"], nil, [.serviceSilent, .accepted]),
        ([.allowed], [nil], ["start h"] + again + ["start h"], .timeout, [.serviceSilent, .serviceSilent]),
        ([.needsPermission], [nil], ["start h"], .notAuthorized, [.serviceSilent]),
        ([.allowed, .needsPermission], [nil], ["start h"] + again, .notAuthorized, [.serviceSilent]),
        // Another account is connected: that goes on.
        ([.allowed], [.busy], ["start h"], .timeout, [.serviceBusy]),
    ]
    for (index, (states, answers, steps, failure, records)) in rows.enumerated() {
        let fake = FakeService(states, answers: answers)
        var written = [StartRecord]()
        var found: Failure?
        do { close(try fake.service.launch(helper: "h", record: { written.append($0) })) } catch { found = error }
        #expect(found == failure && fake.steps == steps && written == records, "row \(index + 1): \(fake.steps)")
    }
    // One that never comes back is not waited for without end.
    let gone = FakeService([.missing], answers: [nil])
    #expect(throws: Failure.timeout) { try gone.service.launch(helper: "h", record: { _ in }) }
    #expect(gone.steps.count < 100)
}

// spectra-scenario: tunnel-start / The tunnel program is given its end of the channel
/// Nobody else has the other end: when the service lets go of it, the sign-in program notices.
@Test func theChannelLeadsToTheServiceAndToNobodyElse() throws {
    let fake = FakeService()
    let mine = try fake.service.launch(helper: "h", record: { _ in })
    defer { close(mine) }
    let theirs = fake.memory.withLock { $0.taken }
    var byte: UInt8 = 0
    #expect(send(theirs, "x", 1, 0) == 1 && recv(mine, &byte, 1, 0) == 1 && byte == UInt8(ascii: "x"))
    close(theirs)
    #expect(recv(mine, &byte, 1, MSG_DONTWAIT) == 0)
}

/// This build of the tests has no signature of a developer: nothing is registered on this Mac, whatever is asked.
@Test func aBuildWithoutADeveloperSignatureHasNoService() {
    #expect(CodeRule.sibling(CodeRule.tunnel) == nil)
    #expect(!TunnelService.system.isSigned && TunnelService.system.prepare() == .missing)
    #expect(TunnelService.system.start(FileHandle.nullDevice, "/a") == nil && !TunnelService.system.isBusy())
    var service = FakeService().service
    service.isSigned = false
    #expect(service.prepare() == .missing)
}

/// The names are written in the signatures by the packaging, and asked for by the programs.
@Test func theProgramsAskForTheNamesTheyAreSignedWith() {
    #expect(CodeRule.login == Identity.login && CodeRule.tunnel == Identity.tunnel && CodeRule.engine == Identity.engine && TunnelProgram.service == Identity.service)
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
    // What was not done is not said to be done. Nothing to remove is as good as removed.
    for (state, said) in [(TunnelService.State.allowed, false), (.needsPermission, false), (.missing, true)] {
        let stuck = FakeService([state])
        stuck.memory.withLock { $0.unregisters = false }
        #expect((stuck.service.answer(["off"])?.contains("已取消登記") == true) == said, "\(state)")
    }
    // Another account is connected.
    let busy = FakeService()
    busy.memory.withLock { $0.busy = [true] }
    #expect(busy.service.answer(["off"]) == nil && busy.steps.isEmpty)
    // One that has just ended is waited for.
    let ending = FakeService()
    ending.memory.withLock { $0.busy = [true, true, false] }
    #expect(ending.service.answer(["off"]) != nil && ending.steps == ["unregister"])
    for wrong in [["on"], ["off", "off"], [""]] { #expect(fake.service.answer(wrong) == nil) }
    #expect(fake.steps == ["unregister"])
}

// spectra-scenario: tunnel-start / The failure is shown
// spectra-scenario: tunnel-start / The failure is shown / what a late tunnel program is reported as
@Test func aLateTunnelProgramIsNotBlamedOnTheInstallation() {
    #expect(NextAction.forStatus(.failed, phase: .systemApproval, failure: .timeout) == .retry)
    #expect(!Failure.timeout.message.contains("安裝"))
}

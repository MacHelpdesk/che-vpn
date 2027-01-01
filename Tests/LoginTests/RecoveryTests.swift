import Darwin
import Foundation
import LocalChannel
import Testing

@testable import CheVPNLogin
@testable import NativePulse
@testable import VPNCore

extension TunnelPlan {
    fileprivate static var sample: Self { TunnelPlan(address: 0x0a18_001f, mtu: 1400) }
}

/// The steps of a transfer, with what each relay and each attempt to resume does given in advance. The privileged
/// program is a thread at the other end of the channel: what it is asked for is a step as well.
private final class Script: @unchecked Sendable {
    private let lock = NSLock()
    private var log = [String]()
    private var relays: [PulseError?]
    private var resumptions: [PulseError?]
    var withdraws = true
    var restores = true
    var stopsAt: VPNState?
    /// Whether the waits for a network are steps as well, and the one that finds none.
    var showsWaits = false
    var offlineAt: Int?
    private var waits = 0
    private var delay = 0
    /// How long each relay lasts, on a clock of its own.
    var lasts: Duration = .zero
    private var time = ContinuousClock.now

    init(relays: [PulseError?], resumptions: [PulseError?] = []) {
        self.relays = relays
        self.resumptions = resumptions
    }

    var steps: [String] { lock.withLock { log } }
    private func note(_ step: String) { lock.withLock { log.append(step) } }

    /// Answers with the byte of the request when it was carried out.
    private func serve(_ far: Int32) {
        while true {
            var byte: UInt8 = 0
            guard recv(far, &byte, 1, 0) == 1 else { return }
            let withdrawal = byte == UInt8(ascii: "W")
            note(withdrawal ? "withdraw" : byte == NetworkControl.restoration ? "restore" : "unknown \(byte)")
            if !withdrawal {
                var settings = [CChar](repeating: 0, count: 32769)
                guard cv_receive_frame(far, &settings, settings.count) > 0 else { return }
            }
            var answer = (withdrawal ? withdraws : restores) ? byte : 78
            _ = send(far, &answer, 1, 0)
        }
    }

    func run() async -> Error? {
        var pair: [Int32] = [-1, -1]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0 else { return POSIXError(.EIO) }
        let (near, far) = (pair[0], pair[1])
        Thread.detachNewThread {
            self.serve(far)
            close(far)
        }
        defer { close(near) }
        do {
            try await Tunnel.keep(
                0, channel: near,
                now: { self.lock.withLock { self.time } },
                change: { state in
                    self.note(state.rawValue)
                    return state != self.stopsAt
                },
                relay: { link in
                    self.note("relay \(link)")
                    let error = self.lock.withLock {
                        self.time += self.lasts
                        return self.relays.removeFirst()
                    }
                    if let error { throw error }
                },
                pause: { delay in
                    if self.showsWaits { self.note("wait for a network") }
                    let wait = self.lock.withLock {
                        self.waits += 1
                        self.delay = delay
                        return self.waits
                    }
                    if wait == self.offlineAt { throw PulseError.transport }
                },
                resume: { link in
                    self.note("resume after \(self.lock.withLock { self.delay })")
                    if let error = self.lock.withLock({ self.resumptions.removeFirst() }) { throw error }
                    return link + 1
                },
                // What is applied is not looked at here: the other end answers for it.
                restore: { _ in NetworkControl.restore(near, try TunnelPlan.sample.applied(to: nil)) })
            return nil
        } catch { return error }
    }
}

// spectra-scenario: connection-recovery / The tunnel is lost and comes back
// spectra-scenario: connection-recovery / The tunnel is lost and comes back / the order of a recovery
// spec-example: connection-recovery / the order of a recovery
@Test func theNetworkIsGivenBackBeforeTheFirstAttemptAndTakenAfterTheTunnelIsBack() async {
    for lost in [PulseError.transport, .disconnected, .timeout] {
        let script = Script(relays: [lost, nil], resumptions: [.timeout, nil])
        #expect(await script.run() == nil)
        #expect(
            script.steps == [
                "connected", "relay 0", "reconnecting", "withdraw", "resume after 2", "resume after 5", "restore",
                "connected", "relay 1",
            ])
    }
}

// spectra-scenario: connection-recovery / The tunnel does not come back
@Test func theNetworkStaysGivenBackWhenEveryAttemptFails() async {
    let script = Script(relays: [.transport], resumptions: [.timeout, .transport, .disconnected])
    #expect(await script.run() as? PulseError == .transport)
    #expect(
        script.steps == [
            "connected", "relay 0", "reconnecting", "withdraw", "resume after 2", "resume after 5", "resume after 15",
        ])
}

// spectra-scenario: connection-recovery / An attempt meets a certificate that is not accepted / attempts with a certificate
@Test func aCertificateThatIsNotAcceptedUsesUpOneAttempt() async {
    // The sign-in page of a wireless network answers in place of the gateway until the person has signed in there.
    let passing = Script(relays: [.transport, nil], resumptions: [.certificate, nil])
    #expect(await passing.run() == nil)
    #expect(passing.steps.suffix(3) == ["restore", "connected", "relay 1"])
    for (attempts, end) in [
        ([PulseError.certificate, .certificate, .certificate], PulseError.certificate),
        ([.timeout, .transport, .certificate], .certificate), ([.certificate, .certificate, .timeout], .transport),
    ] {
        let script = Script(relays: [.transport], resumptions: attempts)
        #expect(await script.run() as? PulseError == end, "\(attempts)")
        #expect(script.steps.last == "resume after 15", "\(attempts)")
    }
    // Not the loss itself: nothing was tried yet.
    let first = Script(relays: [.certificate])
    #expect(await first.run() as? PulseError == .certificate)
}

// spectra-scenario: connection-recovery / An attempt meets a certificate that is not accepted / how long an attempt takes
@Test func anAttemptThatMeetsACertificateTakesAsLongAsOneWithoutAnAnswer() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(directory: root)
    let id = try store.add("https://vpn.example.org").id
    let worker = try store.attach(try #require(try store.request(.connect, id: id).launch))
    func ending(_ seconds: Int, _ resume: @escaping @Sendable () async throws -> Int) async -> (PulseError?, Duration) {
        let start = ContinuousClock.now
        do {
            _ = try await Tunnel.attempt(worker, seconds: seconds, resume)
            return (nil, start.duration(to: .now))
        } catch { return (error as? PulseError, start.duration(to: .now)) }
    }
    // A Mac that stalls for the second between the two times reports the limit. Then once more.
    var refused = await ending(3) { throw PulseError.certificate }
    for _ in 0..<2 where refused.0 == .timeout { refused = await ending(3) { throw PulseError.certificate } }
    #expect(refused.0 == .certificate && refused.1 >= .seconds(2), "\(refused)")
    let silent = await ending(1) {
        try await Task.sleep(for: .seconds(60))
        return 1
    }
    #expect(silent.0 == .timeout && silent.1 < .seconds(30), "\(silent)")
    // Anything else is not held up.
    let lost = await ending(60) { throw PulseError.transport }
    #expect(lost.0 == .transport && lost.1 < .seconds(30), "\(lost)")
    let back = await ending(60) { 1 }
    #expect(back.0 == nil && back.1 < .seconds(30), "\(back)")
}

// spectra-scenario: connection-recovery / The computer has no network when the tunnel is lost
@Test func everyAttemptWaitsForANetwork() async {
    let script = Script(relays: [.transport, nil], resumptions: [.timeout, .transport, nil])
    script.showsWaits = true
    #expect(await script.run() == nil)
    #expect(
        script.steps == [
            "connected", "relay 0", "reconnecting", "withdraw", "wait for a network", "resume after 2",
            "wait for a network", "resume after 5", "wait for a network", "resume after 15", "restore", "connected",
            "relay 1",
        ])
    // None comes: the connection ends, without an attempt that could only fail.
    let alone = Script(relays: [.transport], resumptions: [.timeout])
    alone.showsWaits = true
    alone.offlineAt = 2
    #expect(await alone.run() as? PulseError == .transport)
    #expect(
        alone.steps == [
            "connected", "relay 0", "reconnecting", "withdraw", "wait for a network", "resume after 2",
            "wait for a network",
        ])
}

// spectra-scenario: connection-recovery / The computer has no network when the tunnel is lost
// spectra-scenario: connection-recovery / The computer has no network when the tunnel is lost / waiting for a network
@Test func aNetworkIsWaitedForInABoundedTime() async throws {
    // What the system reports, one after the other, and whether there is a network in the end.
    for (reports, found) in [([true], true), ([false, false, true], true), ([false], false), ([], false)] {
        let (changes, report) = AsyncStream.makeStream(of: Bool.self)
        for present in reports { report.yield(present) }
        // The system goes on reporting: the stream does not end.
        let wait = { try await NetworkPresence.wait(for: changes, patience: found ? .seconds(60) : .milliseconds(50)) }
        if found { try await wait() } else { await #expect(throws: PulseError.transport) { try await wait() } }
        withExtendedLifetime(report) {}
    }
    #expect(NetworkPresence.patience == .seconds(600))
    // The person disconnects while there is none.
    let (changes, report) = AsyncStream.makeStream(of: Bool.self)
    let waiting = Task { try await NetworkPresence.wait(for: changes, patience: .seconds(60)) }
    waiting.cancel()
    await #expect(throws: CancellationError.self) { try await waiting.value }
    withExtendedLifetime(report) {}
}

@Test func anEndThatIsNotALostTransportDoesNotTouchTheNetworkHere() async {
    for error in [PulseError.sessionEnded(errorType: 8), .configuration, .loginRequired] {
        let script = Script(relays: [error])
        #expect(await script.run() as? PulseError == error)
        #expect(script.steps == ["connected", "relay 0"])
    }
}

/// Not tried again, and the network stays given back.
@Test func otherSettingsAtARecoveryEndTheTransfer() async {
    let script = Script(relays: [.transport], resumptions: [.settingsChanged])
    let error = await script.run()
    #expect(error as? PulseError == .settingsChanged)
    #expect(script.steps == ["connected", "relay 0", "reconnecting", "withdraw", "resume after 2"])
    #expect(
        Tunnel.conclude(transferError: error, restored: true, established: true)
            == .failed(.settingsChanged, gatewayErrorType: nil, established: true))
}

// spectra-scenario: connection-recovery / The network settings cannot be withdrawn
// spectra-scenario: connection-recovery / The network settings cannot be applied again
@Test func aNetworkThatCannotBeGivenBackOrTakenAgainEndsTheTransfer() async {
    let stuck = Script(relays: [.transport])
    stuck.withdraws = false
    #expect(await stuck.run() as? Failure == .configurationFailed)
    #expect(stuck.steps == ["connected", "relay 0", "reconnecting", "withdraw"])

    let refused = Script(relays: [.transport], resumptions: [nil])
    refused.restores = false
    #expect(await refused.run() as? Failure == .configurationFailed)
    #expect(refused.steps.suffix(2) == ["resume after 2", "restore"])
}

@Test func aDisconnectAskedForDuringARecoveryIsNotAFailure() async {
    let script = Script(relays: [.transport])
    script.stopsAt = .reconnecting
    #expect(await script.run() is CancellationError)
    #expect(script.steps == ["connected", "relay 0", "reconnecting"])
}

// spectra-scenario: connection-recovery / The transport is lost again
// spectra-scenario: connection-recovery / The transport is lost again / which attempt follows a later loss
// spec-example: connection-recovery / which attempt follows a later loss
@Test func attemptsCountAnewOnlyAfterTwoMinutes() async {
    let four = [PulseError?](repeating: .transport, count: 4)
    let steady = Script(relays: four + [nil], resumptions: [nil, nil, nil, nil])
    steady.lasts = .seconds(120)
    #expect(await steady.run() == nil)
    #expect(steady.steps.filter { $0.hasPrefix("resume") } == [String](repeating: "resume after 2", count: 4))

    let failing = Script(relays: four, resumptions: [nil, nil, nil])
    failing.lasts = .seconds(119)
    #expect(await failing.run() as? PulseError == .transport)
    #expect(
        failing.steps.filter { $0.hasPrefix("resume") } == ["resume after 2", "resume after 5", "resume after 15"])
    #expect(failing.steps.last == "withdraw")
}

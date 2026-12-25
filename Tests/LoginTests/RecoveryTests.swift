import Foundation
import NativePulse
import Testing

@testable import CheVPNLogin
@testable import VPNCore

/// The steps of a transfer, with what each relay and each attempt to resume does given in advance.
private final class Script: @unchecked Sendable {
    private let lock = NSLock()
    private var log = [String]()
    private var relays: [PulseError?]
    private var resumptions: [PulseError?]
    var withdraws = true
    var restores = true
    var stopsAt: VPNState?

    init(relays: [PulseError?], resumptions: [PulseError?] = []) {
        self.relays = relays
        self.resumptions = resumptions
    }

    var steps: [String] { lock.withLock { log } }
    private func note(_ step: String) { lock.withLock { log.append(step) } }

    func run() async -> Error? {
        do {
            try await Tunnel.keep(
                0,
                change: { state in
                    self.note(state.rawValue)
                    return state != self.stopsAt
                },
                relay: { link in
                    self.note("relay \(link)")
                    if let error = self.lock.withLock({ self.relays.removeFirst() }) { throw error }
                },
                resume: { link, delay in
                    self.note("resume after \(delay)")
                    if let error = self.lock.withLock({ self.resumptions.removeFirst() }) { throw error }
                    return link + 1
                },
                withdraw: {
                    self.note("withdraw")
                    return self.withdraws
                },
                restore: {
                    self.note("restore")
                    return self.restores
                })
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

@Test func anEndThatIsNotALostTransportDoesNotTouchTheNetworkHere() async {
    for error in [PulseError.sessionEnded(errorType: 8), .configuration, .loginRequired] {
        let script = Script(relays: [error])
        #expect(await script.run() as? PulseError == error)
        #expect(script.steps == ["connected", "relay 0"])
    }
}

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

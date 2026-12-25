import Darwin
import Foundation
import Network
import Testing

@testable import NativePulse

private final class RecordedLink: LinkBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var list = [String]()
    private var refused: String?
    var events: [String] { lock.withLock { list } }
    func refuse(_ value: String?) { lock.withLock { refused = value } }
    private func action(_ value: String) throws {
        try lock.withLock {
            if value == refused { throw PulseError.configuration }
            list.append(value)
        }
    }
    func address(_ plan: TunnelPlan) throws { try action("address") }
    func add(_ prefix: String) throws { try action("add " + prefix) }
    func remove(_ prefix: String) { try? action("remove " + prefix) }
    func setDNS(_ plan: TunnelPlan) throws { try action("DNS") }
    func removeDNS() { try? action("clear DNS") }
}

private let applied = ["add 10.24.0.0/17", "DNS"]
private let withdrawn = ["clear DNS", "remove 10.24.0.0/17"]

/// The privileged side on one end of a socket pair, the sign-in program on the other one.
private final class Bench: @unchecked Sendable {
    let link = RecordedLink()
    let channel: Int32
    private let far: Int32
    private let done = DispatchSemaphore(value: 0)

    init() throws {
        var pair: [Int32] = [-1, -1]
        try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
        (channel, far) = (pair[0], pair[1])
        var on: Int32 = 1
        for fd in pair {
            try #require(setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size)) == 0)
        }
        let lease = NetworkLease(link)
        try lease.install(try TunnelPlan.parse(configuration()))
        let box = UncheckedBox(lease)
        Thread.detachNewThread { [self] in
            NetworkControl.attend(far, lease: box.value)
            close(far)
            done.signal()
        }
    }

    /// The last byte the privileged side sent before it left, or nil when it did not leave.
    func stop(sending byte: UInt8? = 120) -> UInt8? {
        if var byte { _ = send(channel, &byte, 1, 0) } else { shutdown(channel, SHUT_WR) }
        guard done.wait(timeout: .now() + 5) == .success else { return nil }
        defer { close(channel) }
        var answer: UInt8 = 0
        return recv(channel, &answer, 1, 0) == 1 ? answer : 0
    }
}

private struct UncheckedBox<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}

// spectra-scenario: connection-recovery / The tunnel is lost and comes back
// spectra-scenario: connection-recovery / The tunnel is lost and comes back / what the privileged program does with the network settings
// spec-example: connection-recovery / what the privileged program does with the network settings
@Test func theNetworkIsGivenBackAndTakenAgainOnRequest() throws {
    let first = ["address"] + applied
    let bench = try Bench()
    #expect(bench.link.events == first)
    #expect(NetworkControl.withdraw(bench.channel))
    #expect(bench.link.events == first + withdrawn)
    // Asked twice: nothing is left to withdraw.
    #expect(NetworkControl.withdraw(bench.channel))
    #expect(bench.link.events == first + withdrawn)
    // The interface kept its address.
    #expect(NetworkControl.restore(bench.channel))
    #expect(bench.link.events == first + withdrawn + applied)
    #expect(bench.stop() == 68)
    #expect(bench.link.events == first + withdrawn + applied + withdrawn)
}

@Test func theEndWhileTheNetworkIsWithdrawnLeavesNothingBehind() throws {
    for byte in [120, nil] as [UInt8?] {
        let bench = try Bench()
        #expect(NetworkControl.withdraw(bench.channel))
        #expect(bench.stop(sending: byte) == 68)
        #expect(bench.link.events == ["address"] + applied + withdrawn)
    }
}

@Test func aNetworkThatCannotBeTakenAgainIsReportedAndLeftWithdrawn() throws {
    let bench = try Bench()
    #expect(NetworkControl.withdraw(bench.channel))
    bench.link.refuse("DNS")
    #expect(!NetworkControl.restore(bench.channel))
    // The route that was added before the failure is gone again, and the program still answers the end.
    #expect(bench.link.events == ["address"] + applied + withdrawn + ["add 10.24.0.0/17", "remove 10.24.0.0/17"])
    #expect(bench.stop() == 68)
}

@Test func aRestoreWithoutAWithdrawalAddsNothing() throws {
    let bench = try Bench()
    #expect(!NetworkControl.restore(bench.channel))
    #expect(bench.link.events == ["address"] + applied)
    #expect(bench.stop() == 68)
    #expect(bench.link.events == ["address"] + applied + withdrawn)
}

// spectra-scenario: connection-recovery / The transport stops without a word
@Test func aSilentTransportIsGivenUpWithinSeconds() {
    let options = TLSChannel.tcpOptions()
    #expect(options.connectionDropTime == 15)
    #expect(options.enableKeepalive)
    #expect(options.keepaliveIdle + options.keepaliveInterval * options.keepaliveCount == 60)
}

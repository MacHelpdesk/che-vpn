import Darwin
import Foundation
import Network
import Testing

@testable import NativePulse

private final class RecordedLink: LinkBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var list = [String]()
    private var refused: String?
    private let held: String?
    init(held: String? = nil) { self.held = held }
    var events: [String] { lock.withLock { list } }
    func refuse(_ value: String?) { lock.withLock { refused = value } }
    private func action(_ value: String) throws {
        try lock.withLock {
            if value == refused { throw PulseError.configuration }
            list.append(value)
        }
    }
    func address(_ plan: TunnelPlan) throws { try action("address") }
    /// The prefix another interface holds.
    func add(_ prefix: String) throws -> Bool {
        if lock.withLock({ prefix == held }) { return false }
        try action("add " + prefix)
        return true
    }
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
@Test func aSilentTransportIsGivenUpAndResumed() throws {
    // Nothing listens there: only the options of the connection are looked at.
    let channel = try TLSChannel(Gateway(origin: "https://gateway.localhost:9/", path: "/"))
    defer { channel.cancel() }
    let options = try #require(
        channel.connection.parameters.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options)
    #expect(options.connectionDropTime == 15)
    #expect(options.enableKeepalive)
    #expect(options.keepaliveIdle + options.keepaliveInterval * options.keepaliveCount == 60)
    // What the system reports then is a lost transport for the sign-in program, not the end of the session.
    #expect(TLSChannel.classify(.posix(.ETIMEDOUT)) == .timeout)
}

/// The answer to a request that took longer than the sign-in program waited.
@Test func aLateAnswerIsNotTakenForTheEnd() throws {
    var pair: [Int32] = [-1, -1]
    try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
    defer { for fd in pair { close(fd) } }
    var late: [UInt8] = [87, 68]
    try #require(send(pair[1], &late, 2, 0) == 2)
    #expect(NetworkControl.finish(pair[0]))
    var asked: UInt8 = 0
    #expect(recv(pair[1], &asked, 1, 0) == 1 && asked == 120)
    late = [87]
    try #require(send(pair[1], &late, 1, 0) == 1)
    shutdown(pair[1], SHUT_WR)
    #expect(!NetworkControl.finish(pair[0]))
}

// spectra-scenario: connection-recovery / The network of another interface has the same prefix
@Test func aPrefixOfAnotherInterfaceIsLeftAlone() throws {
    var plan = try TunnelPlan.parse(configuration())
    plan.include.append(AddressRange(start: 0xc000_0200, end: 0xc000_02ff))
    let link = RecordedLink(held: "10.24.0.0/17")
    let lease = NetworkLease(link)
    let ours = ["add 192.0.2.0/24", "DNS", "clear DNS", "remove 192.0.2.0/24"]
    try lease.install(plan)
    lease.withdraw()
    #expect(link.events == ["address"] + ours)
    try lease.restore()
    lease.clear()
    #expect(link.events == ["address"] + ours + ours)
}

/// The table of this computer: the loopback network is always there, on lo0 only.
@Test func aRouteOfAnotherInterfaceIsNotOurs() {
    #expect(RouteTable.has("127.0.0.0/8", on: "lo0") == true)
    #expect(RouteTable.has("127.0.0.0/9", on: "lo0") == false)
    #expect(RouteTable.has("127.0.0.0/8", on: "gif0") == false)
    #expect(RouteTable.has("203.0.113.0/24", on: "lo0") == false)
    #expect(RouteTable.has("127.0.0.0/8", on: "none0") == nil)
    #expect(RouteTable.has("127.0.0.0", on: "lo0") == nil)
}

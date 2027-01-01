import Darwin
import Foundation
import LocalChannel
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
    func address(_ plan: TunnelPlan) throws { try action("address " + plan.address.ipv4) }
    /// The prefix another interface holds.
    func add(_ prefix: String) throws -> Bool? {
        if lock.withLock({ prefix == held }) { return false }
        try action("add " + prefix)
        return true
    }
    func remove(_ prefix: String) { try? action("remove " + prefix) }
    func setDNS(_ plan: TunnelPlan) throws { try action("DNS") }
    func removeDNS() { try? action("clear DNS") }
}

private let addressed = "address 10.24.0.31"
private let applied = ["add 10.24.0.0/17", "DNS"]
private let withdrawn = ["clear DNS", "remove 10.24.0.0/17"]

/// The privileged side on one end of a socket pair, the sign-in program on the other one.
private final class Bench: @unchecked Sendable {
    let link = RecordedLink()
    let channel: Int32
    /// What was applied at the set-up.
    let settings: AppliedPlan
    private let far: Int32
    private let done = DispatchSemaphore(value: 0)

    init(scope: [ClosedRange<UInt32>]? = nil, given: TunnelPlan? = nil) throws {
        settings = try (given ?? TunnelPlan.parse(configuration())).applied(to: scope)
        var pair: [Int32] = [-1, -1]
        try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
        (channel, far) = (pair[0], pair[1])
        var on: Int32 = 1
        for fd in pair {
            try #require(setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size)) == 0)
        }
        let lease = NetworkLease(link)
        try lease.install(settings.plan)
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
    let first = [addressed] + applied
    let bench = try Bench()
    #expect(bench.link.events == first)
    #expect(NetworkControl.withdraw(bench.channel))
    #expect(bench.link.events == first + withdrawn)
    // Asked twice: nothing is left to withdraw.
    #expect(NetworkControl.withdraw(bench.channel))
    #expect(bench.link.events == first + withdrawn)
    // The interface kept its address.
    #expect(NetworkControl.restore(bench.channel, bench.settings))
    #expect(bench.link.events == first + withdrawn + applied)
    #expect(bench.stop() == 68)
    #expect(bench.link.events == first + withdrawn + applied + withdrawn)
}

@Test func theEndWhileTheNetworkIsWithdrawnLeavesNothingBehind() throws {
    for byte in [120, nil] as [UInt8?] {
        let bench = try Bench()
        #expect(NetworkControl.withdraw(bench.channel))
        #expect(bench.stop(sending: byte) == 68)
        #expect(bench.link.events == [addressed] + applied + withdrawn)
    }
}

@Test func aNetworkThatCannotBeTakenAgainIsReportedAndLeftWithdrawn() throws {
    let bench = try Bench()
    #expect(NetworkControl.withdraw(bench.channel))
    bench.link.refuse("DNS")
    #expect(!NetworkControl.restore(bench.channel, bench.settings))
    // The route that was added before the failure is gone again, and the program still answers the end.
    #expect(bench.link.events == [addressed] + applied + withdrawn + ["add 10.24.0.0/17", "remove 10.24.0.0/17"])
    #expect(bench.stop() == 68)
}

@Test func aRestoreWithoutAWithdrawalAddsNothing() throws {
    let bench = try Bench()
    #expect(!NetworkControl.restore(bench.channel, bench.settings))
    #expect(bench.link.events == [addressed] + applied)
    #expect(bench.stop() == 68)
    #expect(bench.link.events == [addressed] + applied + withdrawn)
}

// spectra-scenario: connection-recovery / The privileged program is asked to put the network back
// spectra-scenario: connection-recovery / The privileged program is asked to put the network back / what it takes
@Test func onlyAnotherAddressIsTakenWhenTheNetworkIsPutBack() throws {
    let given = try TunnelPlan.parse(configuration())
    var moved = given
    moved.address += 2
    var wider = moved
    wider.include.append(AddressRange(start: 0xc000_0200, end: 0xc000_02ff))
    let there = "address 10.24.0.33"
    // The gateway at another address, which lies in what goes through the tunnel: the routes leave that one out.
    var elsewhere = given
    elsewhere.peer = given.include[0].start
    let around = try elsewhere.routePrefixes()
    #expect(try around != given.routePrefixes())
    let rows: [(TunnelPlan, [String]?)] = [
        (given, applied), (moved, [there] + applied), (wider, nil),
        (elsewhere, around.map { "add \($0)" } + applied.filter { !$0.hasPrefix("add") }),
    ]
    for (plan, done) in rows {
        let bench = try Bench()
        #expect(NetworkControl.withdraw(bench.channel))
        let before = bench.link.events
        #expect(NetworkControl.restore(bench.channel, AppliedPlan(plan: plan)) == (done != nil))
        #expect(bench.link.events == before + (done ?? []))
        #expect(bench.stop() == 68)
        let undone = (done ?? []).reversed().compactMap { step in
            step == "DNS" ? "clear DNS" : step.hasPrefix("add ") ? "remove " + step.dropFirst(4) : nil
        }
        #expect(bench.link.events == before + (done ?? []) + undone)
    }

    let limited = try Bench(scope: [0x0a18_0000...0x0a18_0000])
    #expect(NetworkControl.withdraw(limited.channel))
    var before = limited.link.events
    #expect(!NetworkControl.restore(limited.channel, AppliedPlan(plan: given)))
    #expect(limited.link.events == before)
    #expect(NetworkControl.restore(limited.channel, try moved.applied(to: [0x0a18_0000...0x0a18_0000])))
    #expect(limited.link.events == before + [there, "add 10.24.0.0/32"])
    #expect(limited.stop() == 68)

    // The gateway at another address, inside the scope before or after: the scope stays, and the routes go around it.
    let (one, two): (UInt32, UInt32) = (0x0a18_0001, 0x0a18_0002)
    for (scope, before, after) in [
        (0x0a18_0000...0x0a18_0003, one, two), (0x0a18_0000...0x0a18_0003, one, nil),
        (0x0a18_0000...0x0a18_0003, nil, two), (one...two, one, two),
    ] as [(ClosedRange<UInt32>, UInt32?, UInt32?)] {
        var first = given
        first.peer = before
        var second = given
        second.peer = after
        let bench = try Bench(scope: [scope], given: first)
        #expect(NetworkControl.withdraw(bench.channel))
        let events = bench.link.events
        #expect(NetworkControl.restore(bench.channel, try second.applied(to: [scope])), "\(scope)")
        // Every address of the scope but the one of the gateway, and no other.
        let expected = scope.filter { $0 != after }.map(\.ipv4)
        var reached = [String]()
        for event in bench.link.events.dropFirst(events.count) {
            let parts = event.dropFirst("add ".count).split(separator: "/")
            let low = try #require(IPv4Address(String(parts[0]))).rawValue.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            let size = try UInt32(1) << (32 - #require(UInt32(parts[1])))
            reached += (low..<low + size).map(\.ipv4)
        }
        #expect(reached.sorted() == expected.sorted(), "\(scope)")
        // The next recovery is compared with these.
        let back = try first.applied(to: [scope])
        #expect(NetworkControl.withdraw(bench.channel))
        #expect(NetworkControl.restore(bench.channel, back))
        // Another scope is refused.
        #expect(NetworkControl.withdraw(bench.channel))
        #expect(!NetworkControl.restore(bench.channel, try second.applied(to: [0x0a18_0000...0x0a18_0007])))
        #expect(bench.stop() == 68)
    }

    // The request of the sign-in program, with something else than settings behind it.
    let bench = try Bench()
    #expect(NetworkControl.withdraw(bench.channel))
    before = bench.link.events
    var request = NetworkControl.restoration
    try #require(send(bench.channel, &request, 1, 0) == 1)
    let text = Data("{}".utf8)
    try #require(text.withUnsafeBytes { cv_send_frame(bench.channel, $0.baseAddress, $0.count) } == 0)
    var answer: UInt8 = 0
    #expect(recv(bench.channel, &answer, 1, 0) == 1 && answer == 78)
    #expect(bench.link.events == before)
    #expect(bench.stop() == 68)
}

/// Nobody knows where the next request starts then.
@Test func aRequestWithoutSettingsEndsWithTheNetworkWithdrawn() throws {
    // A length of zero, one above the limit, and one with a zero byte behind it.
    for frame in [[0, 0, 0, 0], [0, 0, 0x80, 1], [0, 0, 0, 1, 0]] as [[UInt8]] {
        for withdrawal in [false, true] {
            let bench = try Bench()
            #expect(!withdrawal || NetworkControl.withdraw(bench.channel))
            let request = [NetworkControl.restoration] + frame
            try #require(send(bench.channel, request, request.count, 0) == request.count)
            #expect(bench.stop(sending: nil) == 68, "\(frame)")
            #expect(bench.link.events == [addressed] + applied + withdrawn, "\(frame)")
        }
    }
}

/// The second recovery is compared with the authorized settings as well, and starts from the address of the first.
@Test func theNewAddressStaysUntilThereIsAnotherOne() throws {
    let given = try TunnelPlan.parse(configuration())
    var moved = given
    moved.address += 2
    let bench = try Bench()
    var expected = [addressed] + applied
    for (plan, address) in [(moved, "address 10.24.0.33"), (moved, nil), (given, addressed)] {
        #expect(NetworkControl.withdraw(bench.channel))
        #expect(NetworkControl.restore(bench.channel, AppliedPlan(plan: plan)))
        expected += withdrawn + (address.map { [$0] } ?? []) + applied
    }
    #expect(bench.link.events == expected)
    #expect(bench.stop() == 68)
}

@Test func anAddressTheInterfaceDoesNotTakeLeavesTheNetworkWithdrawn() throws {
    var moved = try TunnelPlan.parse(configuration())
    moved.address += 2
    let bench = try Bench()
    #expect(NetworkControl.withdraw(bench.channel))
    let before = bench.link.events
    bench.link.refuse("address 10.24.0.33")
    #expect(!NetworkControl.restore(bench.channel, AppliedPlan(plan: moved)))
    #expect(bench.link.events == before)
    #expect(bench.stop() == 68)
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
    // What the system reports after the other side closed the connection. Measured: ENOTCONN for a send, ECONNRESET for
    // a read (docs/compatibility.md). EPIPE is what a socket documents.
    for code in [POSIXErrorCode.ECONNRESET, .ENOTCONN, .EPIPE] { #expect(TLSChannel.classify(.posix(code)) == .transport) }
}

// spectra-scenario: connection-recovery / The network settings have many routes
@Test func aRequestHasAsMuchTimeAsTheSetUp() throws {
    // The other side does not answer.
    #expect(NetworkControl.patience == .seconds(60))
    var pair: [Int32] = [-1, -1]
    try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
    defer { for fd in pair { close(fd) } }
    let start = ContinuousClock.now
    #expect(!NetworkControl.withdraw(pair[0], within: .milliseconds(200)))
    // The limit that was given, not another one.
    let took = start.duration(to: .now)
    #expect(took >= .milliseconds(200) && took < .seconds(15), "\(took)")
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
    #expect(link.events == [addressed] + ours)
    try lease.restore(plan)
    lease.clear()
    #expect(link.events == [addressed] + ours + ours)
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

import Darwin
import Foundation
import os
import Testing

@testable import NativePulse

let sampleDatagram = Data([0x45, 0, 0, 20, 0, 0, 0, 0, 64, 17, 0, 0, 10, 24, 0, 31, 10, 24, 0, 2])
let family = Data([0, 0, 0, 2])

@Test func utunPacketsAreBoundToTheAssignedAddressAndIPv4() {
    #expect(TunnelPacket.outgoing(family + sampleDatagram, address: 0x0a18_001f) == sampleDatagram)
    #expect(TunnelPacket.incoming(sampleDatagram, address: 0x0a18_0002) == family + sampleDatagram)
    #expect(TunnelPacket.incoming(sampleDatagram, address: 0x0a18_0001) == nil)
    #expect(TunnelPacket.outgoing(family + sampleDatagram, address: 0x0a18_0002) == nil)
    #expect(TunnelPacket.outgoing(Data([0, 0, 0, 30]) + sampleDatagram, address: 0x0a18_001f) == nil)
    #expect(TunnelPacket.incoming(sampleDatagram.dropLast(), address: 0x0a18_0002) == nil)
    #expect(TunnelPacket.incoming(Data(), address: 0x0a18_0002) == nil)
}

private actor DuplexStream: PulseStream {
    private var chunks: [Data]
    private(set) var sent: [Data] = []
    init(_ inputs: [Data]) { chunks = inputs }
    func read() async throws -> Data {
        while chunks.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        return chunks.removeFirst()
    }
    func send(_ data: Data) async throws { sent.append(data) }
    nonisolated func cancel() {}
}

@Test func roundTripOverSimulatedInterfaceDoesNotNeedRootOrANetwork() async throws {
    let cfg = Frame(vendor: 0xa4c, type: 1, sequence: 5, payload: configuration()).encoded
    let done = Frame(vendor: 0xa4c, type: 0x8f, sequence: 6, payload: Data([0, 0, 0, 0])).encoded
    var reply = sampleDatagram
    reply[15] = 2
    reply[19] = 31
    let inbound = Frame(vendor: 0xa4c, type: 4, sequence: 7, payload: reply).encoded
    let stream = DuplexStream([
        upgradeReply, versionReply, authIntro, initialInfo, issued, authSuccess, cfg, done + inbound,
    ])
    let session = PulseSession(gateway: try fixtureGateway(), stream: stream)
    _ = try await session.negotiate()
    try await session.startAuthentication()
    try await session.finishAuthentication(browserGrant: loginFixture)
    let plan = try await session.receivePlan()
    var pair: [Int32] = [-1, -1]
    var ctl: [Int32] = [-1, -1]
    try #require(socketpair(AF_UNIX, SOCK_DGRAM, 0, &pair) == 0)
    try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &ctl) == 0)
    let interface = pair[0]
    let other = pair[1]
    let channel = ctl[0]
    defer { for fd in pair + ctl { close(fd) } }
    let outbound = family + sampleDatagram
    _ = outbound.withUnsafeBytes { send(other, $0.baseAddress, $0.count, 0) }
    let task = Task.detached { try await session.relay(device: interface, channel: channel, plan: plan) }
    defer { task.cancel() }
    var buffer = [UInt8](repeating: 0, count: 200)
    var count = -1
    for _ in 0..<150 {
        count = recv(other, &buffer, buffer.count, MSG_DONTWAIT)
        if count > 0 { break }
        try await Task.sleep(for: .milliseconds(10))
    }
    try #require(count > 0)
    #expect(Data(buffer.prefix(count)) == family + reply)
    for _ in 0..<150 {
        if await stream.sent.count >= 7 { break }
        try await Task.sleep(for: .milliseconds(10))
    }
    let last = try #require(await stream.sent.last)
    #expect(try last.number(4, as: UInt32.self) == 4)
    #expect(last.dropFirst(16) == sampleDatagram)
    task.cancel()
    _ = try? await task.value
}

/// Runs an authenticated session whose gateway sends one 0x93 frame while relaying, and returns what relay threw.
private func relayFailure(endOfSession payload: Data) async throws -> PulseError? {
    let cfg = Frame(vendor: 0xa4c, type: 1, sequence: 5, payload: configuration()).encoded
    let done = Frame(vendor: 0xa4c, type: 0x8f, sequence: 6, payload: Data([0, 0, 0, 0])).encoded
    let ended = Frame(vendor: 0xa4c, type: 0x93, sequence: 7, payload: payload).encoded
    let stream = DuplexStream([
        upgradeReply, versionReply, authIntro, initialInfo, issued, authSuccess, cfg, done + ended,
    ])
    let session = PulseSession(gateway: try fixtureGateway(), stream: stream)
    _ = try await session.negotiate()
    try await session.startAuthentication()
    try await session.finishAuthentication(browserGrant: loginFixture)
    let plan = try await session.receivePlan()
    var pair: [Int32] = [-1, -1]
    var ctl: [Int32] = [-1, -1]
    try #require(socketpair(AF_UNIX, SOCK_DGRAM, 0, &pair) == 0)
    defer { for fd in pair { close(fd) } }
    try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &ctl) == 0)
    defer { for fd in ctl { close(fd) } }
    let interface = pair[0]
    let channel = ctl[0]
    let task = Task.detached { try await session.relay(device: interface, channel: channel, plan: plan) }
    let limit = Task.detached {
        try await Task.sleep(for: .seconds(5))
        task.cancel()
    }
    defer { limit.cancel() }
    do {
        try await task.value
        return nil
    } catch let error as PulseError {
        return error
    }
}

// spectra-scenario: session-termination / A 0x93 frame arrives on an established session
// spectra-scenario: session-termination / A 0x93 frame arrives on an established session / end-of-session payload classification
// spec-example: session-termination / end-of-session payload classification
@Test func endOfSessionFrameIsClassifiedByItsErrorType() async throws {
    let cases: [(String, UInt32?)] = [
        ("errorType=8 errorString=session timed out\n", 8),
        ("errorType=6 errorString=agentd error\n", 6),
        ("errorType=7 errorString=terminated\n", 7),
        ("garbage", nil),
        ("", nil),
    ]
    for (text, expected) in cases {
        let failure = try await relayFailure(endOfSession: Data(text.utf8))
        #expect(failure == .sessionEnded(errorType: expected), "payload: \(text.debugDescription)")
    }
}

// spectra-scenario: session-termination / A 0x93 frame carries error text
// spectra-scenario: session-termination / A 0x93 frame carries error text / error text of an end-of-session frame is dropped
// spec-example: session-termination / error text of an end-of-session frame is dropped
@Test func endOfSessionErrorTextIsDropped() async throws {
    let failure = try #require(
        try await relayFailure(endOfSession: Data("errorType=8 errorString=MUST_NOT_ECHO\n".utf8)))
    #expect(failure == .sessionEnded(errorType: 8))
    #expect(!String(describing: failure).contains("MUST_NOT_ECHO"))
    #expect(!String(reflecting: failure).contains("MUST_NOT_ECHO"))
}

// spectra-scenario: session-termination / The error type has many digits
// spectra-scenario: session-termination / The error type has many digits / digit count and overflow of the error type
// spec-example: session-termination / digit count and overflow of the error type
@Test func errorTypeReadsEveryDigitAndRejectsOverflow() {
    let rows: [(String, UInt32?)] = [
        ("0000000006 errorString=x", 6),
        ("000000000000000000008", 8),
        ("4294967295", 4_294_967_295),
        ("4294967296", nil),
        ("99999999999999999999", nil),
        (" 8", nil),
    ]
    for (text, expected) in rows {
        let parsed = SessionEnd.errorType(Data(("errorType=" + text).utf8))
        #expect(parsed == expected, "after errorType=: \(text.debugDescription)")
    }
}

/// A stream whose sends start to fail on request, as when the gateway has closed the connection, while a
/// chunk that was already on its way can still be read a little later. It records when the first send
/// failed, so that a test can wait for it and measure from that moment.
private actor ClosingStream: PulseStream {
    private var chunks: [Data]
    private var sendFailure: PulseError?
    private(set) var failedAt: ContinuousClock.Instant?
    init(_ inputs: [Data]) { chunks = inputs }
    func read() async throws -> Data {
        while chunks.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        return chunks.removeFirst()
    }
    func send(_ data: Data) async throws {
        guard let sendFailure else { return }
        if failedAt == nil { failedAt = ContinuousClock.now }
        throw sendFailure
    }
    func failSends(with error: PulseError) { sendFailure = error }
    func arrive(_ chunk: Data) { chunks.append(chunk) }
    nonisolated func cancel() {}
}

/// A stream on which nothing that is sent gets through until it is given up.
private actor StuckStream: PulseStream {
    private var chunks: [Data]
    private var stuck = false
    private let over = OSAllocatedUnfairLock(initialState: false)
    init(_ inputs: [Data]) { chunks = inputs }
    func read() async throws -> Data {
        if chunks.isEmpty { throw PulseError.disconnected }
        return chunks.removeFirst()
    }
    func stick() { stuck = true }
    func send(_ data: Data) async throws {
        while stuck && !over.withLock({ $0 }) && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
        if stuck { throw PulseError.transport }
    }
    nonisolated func cancel() { over.withLock { $0 = true } }
}

// spectra-scenario: session-termination / The gateway does not take the last message
@Test func theLastMessageIsSentOnceAndHoldsNothingUp() async throws {
    let answers = [upgradeReply, versionReply, authIntro, initialInfo, issued, authSuccess]
    let stream = FixtureStream(answers)
    let session = PulseSession(gateway: try fixtureGateway(), stream: stream)
    _ = try await session.negotiate()
    try await session.startAuthentication()
    // No session yet.
    await session.leave()
    let before = await stream.sent.count
    try await session.finishAuthentication(browserGrant: loginFixture)
    let signedIn = await stream.sent.count
    #expect(signedIn == before + 2)
    await session.leave()
    await session.leave()
    let sent = await stream.sent
    try #require(sent.count == signedIn + 1)
    // Vendor, type and length: a header and nothing after it.
    #expect(Array(try #require(sent.last).prefix(12)) == [0, 0, 0x0a, 0x4c, 0, 0, 0, 0x89, 0, 0, 0, 16])
    // The connection is stuck: the time is over soon.
    let jam = StuckStream(answers)
    let slow = PulseSession(gateway: try fixtureGateway(), stream: jam)
    _ = try await slow.negotiate()
    try await slow.startAuthentication()
    try await slow.finishAuthentication(browserGrant: loginFixture)
    await jam.stick()
    let start = ContinuousClock.now
    await slow.leave(within: .milliseconds(200))
    let took = start.duration(to: .now)
    #expect(took >= .milliseconds(200) && took < .seconds(10), "\(took)")
    #expect(PulseSession.farewell == .seconds(1))
}

/// Answers, and then says nothing. Giving up a read closes it, as the real connection, and nothing can be sent then.
final class LivingStream: PulseStream, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [Data]
    private var frames = [Data]()
    private var closed = false
    init(_ answers: [Data]) { self.answers = answers }
    var sent: [Data] { lock.withLock { frames } }
    var isQuiet: Bool { lock.withLock { answers.isEmpty } }
    /// The last message of a client that is done with its session.
    var saidGoodbye: Bool { sent.contains { Array($0.prefix(12)) == [0, 0, 0x0a, 0x4c, 0, 0, 0, 0x89, 0, 0, 0, 16] } }
    func read() async throws -> Data {
        if let next = lock.withLock({ answers.isEmpty ? nil : answers.removeFirst() }) { return next }
        do { while true { try await Task.sleep(for: .seconds(60)) } } catch {
            cancel()
            throw PulseError.transport
        }
    }
    func send(_ data: Data) async throws {
        try lock.withLock {
            if closed { throw PulseError.transport }
            frames.append(data)
        }
    }
    func cancel() { lock.withLock { closed = true } }
}

// spectra-scenario: session-termination / This Mac gives a session up / which of them the gateway hears of
@Test func aSessionThisMacGivesUpIsEndedAtTheGateway() async throws {
    func online() async throws -> (PulseSession, LivingStream, TunnelPlan) {
        let cfg = Frame(vendor: 0xa4c, type: 1, sequence: 5, payload: configuration()).encoded
        let done = Frame(vendor: 0xa4c, type: 0x8f, sequence: 6, payload: Data([0, 0, 0, 0])).encoded
        let stream = LivingStream([upgradeReply, versionReply, authIntro, initialInfo, issued, authSuccess, cfg, done])
        let session = PulseSession(gateway: try fixtureGateway(), stream: stream)
        _ = try await session.negotiate()
        try await session.startAuthentication()
        try await session.finishAuthentication(browserGrant: loginFixture)
        return (session, stream, try await session.receivePlan())
    }
    // A recovery: the gateway takes the session back and gives settings that differ, or that cannot be read.
    var other = configuration()
    other[115] = 2
    for payload in [other, configuration().prefix(40), Data([1, 2, 3])] {
        let (session, _, plan) = try await online()
        let again = LivingStream([
            upgradeReply, versionReply, authIntro, initialInfo, issued, authSuccess,
            Frame(vendor: 0xa4c, type: 1, sequence: 5, payload: Data(payload)).encoded,
            Frame(vendor: 0xa4c, type: 0x8f, sequence: 6, payload: Data([0, 0, 0, 0])).encoded,
        ])
        await #expect(throws: PulseError.self) { try await session.resume(matching: plan, transport: again) }
        #expect(again.saidGoodbye, "\(payload.count)")
    }
    // The person disconnects while the settings are waited for: the session that was there tells the new one.
    let (session, _, plan) = try await online()
    let waiting = LivingStream([upgradeReply, versionReply, authIntro, initialInfo, issued, authSuccess])
    let attempt = Task { try await session.resume(matching: plan, transport: waiting) }
    for _ in 0..<2000 where !waiting.isQuiet || waiting.sent.count < 6 { try await Task.sleep(for: .milliseconds(5)) }
    await session.leave()
    #expect(waiting.saidGoodbye)
    attempt.cancel()
    _ = await attempt.result
    // The attempt is given up because of its time limit: the next one needs the session.
    let (kept, _, wanted) = try await online()
    let late = LivingStream([upgradeReply, versionReply, authIntro, initialInfo, issued, authSuccess])
    let slow = Task { try await kept.resume(matching: wanted, transport: late) }
    for _ in 0..<2000 where !late.isQuiet || late.sent.count < 6 { try await Task.sleep(for: .milliseconds(5)) }
    slow.cancel()
    _ = await slow.result
    #expect(!late.saidGoodbye)
    // The tunnel program is gone while data is transferred.
    let (carrying, stream, settings) = try await online()
    var pair: [Int32] = [-1, -1]
    var ctl: [Int32] = [-1, -1]
    try #require(socketpair(AF_UNIX, SOCK_DGRAM, 0, &pair) == 0)
    try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &ctl) == 0)
    close(ctl[1])
    let (device, channel) = (pair[0], ctl[0])
    await #expect(throws: PulseError.configuration) { try await carrying.relay(device: device, channel: channel, plan: settings) }
    for fd in pair + [channel] { close(fd) }
    #expect(stream.saidGoodbye)
}

/// Set by relay when it starts to wait for the reader, so that a test knows the wait is on before it lets
/// anything arrive: the order of events is then not left to scheduling.
private final class WaitSignal: Sendable {
    private let entered = OSAllocatedUnfairLock<Duration?>(initialState: nil)
    func enter(_ grace: Duration) { entered.withLock { $0 = grace } }
    var isOn: Bool { grace != nil }
    /// How long relay waits at most.
    var grace: Duration? { entered.withLock { $0 } }
}

/// What relay threw, and how long it took from the moment the first failure happened.
private struct RelayOutcome {
    let error: PulseError?
    let elapsed: Duration
    /// How long relay said it waits at most. Nil when it did not wait.
    let grace: Duration?
}

/// The waiting time the timing tests give relay. It is longer than the shipped 500 ms so that the bounds
/// below have room for a busy machine: the part of relay that cannot be cancelled is a 250 ms poll.
private let testGrace: Duration = .milliseconds(1000)

/// Runs an authenticated session and lets one side of relay fail.
/// With `failure`, the next send fails with it; the clock starts at the moment the stream recorded for that
/// failed send, and `late` (an end-of-session payload, or a payload of a frame of `type`) arrives `delay`
/// after the test has seen the failure, nothing when nil.
/// Without `failure`, the reader meets a closed connection `delay` into the run, and the clock starts there.
private func relayOutcome(
    sendFailsWith failure: PulseError?, then late: Data?, type: UInt32 = 0x93, after delay: Duration = .milliseconds(100),
    cancelAfter: Duration? = nil, grace: Duration? = testGrace
) async throws -> RelayOutcome {
    let cfg = Frame(vendor: 0xa4c, type: 1, sequence: 5, payload: configuration()).encoded
    let done = Frame(vendor: 0xa4c, type: 0x8f, sequence: 6, payload: Data([0, 0, 0, 0])).encoded
    let stream = ClosingStream([upgradeReply, versionReply, authIntro, initialInfo, issued, authSuccess, cfg, done])
    let session = PulseSession(gateway: try fixtureGateway(), stream: stream)
    _ = try await session.negotiate()
    try await session.startAuthentication()
    try await session.finishAuthentication(browserGrant: loginFixture)
    let plan = try await session.receivePlan()
    var pair: [Int32] = [-1, -1]
    var ctl: [Int32] = [-1, -1]
    try #require(socketpair(AF_UNIX, SOCK_DGRAM, 0, &pair) == 0)
    guard socketpair(AF_UNIX, SOCK_STREAM, 0, &ctl) == 0 else {
        for fd in pair { close(fd) }
        throw PulseError.configuration
    }
    let descriptors = pair + ctl
    if let failure { await stream.failSends(with: failure) }
    // One packet from this computer makes the sender run into the closed connection.
    let outbound = family + sampleDatagram
    _ = outbound.withUnsafeBytes { send(pair[1], $0.baseAddress, $0.count, 0) }
    let interface = pair[0]
    let channel = ctl[0]
    let clock = ContinuousClock()
    let signal = WaitSignal()
    let waits = failure == .disconnected || failure == .transport
    let task = Task.detached { () -> (PulseError?, ContinuousClock.Instant) in
        do {
            if let grace {
                try await session.relay(
                    device: interface, channel: channel, plan: plan, grace: grace, waiting: signal.enter)
            } else {
                // The call the application makes: no waiting time given, so the shipped one applies.
                try await session.relay(device: interface, channel: channel, plan: plan, waiting: signal.enter)
            }
            return (nil, clock.now)
        } catch let error as PulseError {
            return (error, clock.now)
        } catch {
            return (nil, clock.now)
        }
    }
    let limit = Task.detached {
        try await Task.sleep(for: .seconds(8))
        task.cancel()
    }
    // Every way out of this function stops relay and waits for it before the sockets are closed: relay must
    // never keep using a descriptor that another test may already have been given.
    func finish() async -> (PulseError?, ContinuousClock.Instant) {
        let result = await task.value
        limit.cancel()
        for fd in descriptors { close(fd) }
        return result
    }
    do {
        var start = clock.now
        if failure != nil {
            // The order is not left to scheduling: the reader gets its chunk only after the send has failed.
            var failed: ContinuousClock.Instant?
            for _ in 0..<600 where failed == nil {
                failed = await stream.failedAt
                if failed == nil { try await Task.sleep(for: .milliseconds(5)) }
            }
            start = try #require(failed, "the sender never reached the failing send")
        }
        if waits {
            // Nothing arrives, and nothing is cancelled, before relay has said that it is waiting.
            for _ in 0..<600 where !signal.isOn { try await Task.sleep(for: .milliseconds(5)) }
            try #require(signal.isOn, "relay never started to wait for the reader")
        }
        if let late {
            // An empty chunk is how a stream reports that the connection was closed.
            let chunk = late.isEmpty ? late : Frame(vendor: 0xa4c, type: type, sequence: 7, payload: late).encoded
            try await Task.sleep(for: delay)
            if failure == nil { start = clock.now }
            await stream.arrive(chunk)
        }
        if let cancelAfter {
            try await Task.sleep(for: cancelAfter)
            task.cancel()
        }
        let (error, finished) = await finish()
        return RelayOutcome(error: error, elapsed: finished - start, grace: signal.grace)
    } catch {
        task.cancel()
        _ = await finish()
        throw error
    }
}

// spectra-scenario: session-termination / The gateway sends an end-of-session frame and closes the connection
// spectra-scenario: session-termination / The gateway sends an end-of-session frame and closes the connection / send failure followed by an end-of-session frame
// spec-example: session-termination / send failure followed by an end-of-session frame
@Test func endOfSessionFrameThatArrivedWinsOverASendFailure() async throws {
    // The shipped waiting time. The rows below run with `testGrace`, 1000 ms.
    #expect(PulseSession.endNoticeGrace == .milliseconds(500))
    // (send failure, what arrives, frame type, when it arrives, expected error, whether the full wait is expected)
    let rows: [(PulseError, String?, UInt32, Duration, PulseError, Bool)] = [
        (.disconnected, "errorType=8 errorString=x\n", 0x93, .milliseconds(100), .sessionEnded(errorType: 8), false),
        (.transport, "errorType=6 errorString=x\n", 0x93, .milliseconds(100), .sessionEnded(errorType: 6), false),
        (.disconnected, nil, 0x93, .zero, .disconnected, true),
        (.transport, nil, 0x93, .zero, .transport, true),
        // The reader fails with another error while it is being waited for: the first error stays, at once.
        (.transport, "x", 0x55, .milliseconds(100), .transport, false),
        // The reader meets the closed connection while it is being waited for: nothing more can come, so at once.
        (.transport, "", 0x93, .milliseconds(100), .transport, false),
        // The end-of-session frame arrives long after the waiting time: relay has returned by then.
        (.transport, "errorType=8 errorString=x\n", 0x93, .milliseconds(2000), .transport, true),
    ]
    for (failure, late, type, delay, expected, waitsOut) in rows {
        let outcome = try await relayOutcome(
            sendFailsWith: failure, then: late.map { Data($0.utf8) }, type: type, after: delay)
        #expect(outcome.error == expected)
        if waitsOut {
            // The wait is real and it ends. The clock starts at the failed send, which is before relay
            // counts its own deadline, so a correct relay can never be early.
            #expect(outcome.elapsed >= testGrace)
            #expect(outcome.elapsed < testGrace + .milliseconds(1500))
        } else {
            // What the reader raised is used as soon as it is there, without waiting out the rest.
            #expect(outcome.elapsed < .milliseconds(700))
        }
    }
    // The transfer is cancelled while it waits: it does not wait out the rest, and the error is the sender's.
    let cancelled = try await relayOutcome(sendFailsWith: .transport, then: nil, cancelAfter: .milliseconds(100))
    #expect(cancelled.error == .transport)
    #expect(cancelled.elapsed < .milliseconds(700))
    // No waiting time is given, as in the application: the shipped 500 ms apply.
    let shipped = try await relayOutcome(sendFailsWith: .transport, then: nil, grace: nil)
    #expect(shipped.error == .transport)
    #expect(shipped.elapsed >= .milliseconds(500))
    #expect(shipped.grace == .milliseconds(500))
}

/// Lets a test record the end of the session as the reader does, without the reader coming to an end.
extension PulseSession {
    fileprivate func note(_ end: PulseError) { endNotice = end }
}

// spectra-scenario: session-termination / The gateway sends an end-of-session frame and closes the connection / a recorded frame and the end of the waiting time
/// The reader records the notice before it raises it. When the time is over in between, the notice still counts.
@Test func aNoticeThatWasRecordedCountsAlsoWhenTheTimeIsOverFirst() async throws {
    let cfg = Frame(vendor: 0xa4c, type: 1, sequence: 5, payload: configuration()).encoded
    let done = Frame(vendor: 0xa4c, type: 0x8f, sequence: 6, payload: Data([0, 0, 0, 0])).encoded
    let stream = ClosingStream([upgradeReply, versionReply, authIntro, initialInfo, issued, authSuccess, cfg, done])
    let session = PulseSession(gateway: try fixtureGateway(), stream: stream)
    _ = try await session.negotiate()
    try await session.startAuthentication()
    try await session.finishAuthentication(browserGrant: loginFixture)
    let plan = try await session.receivePlan()
    var pair: [Int32] = [-1, -1]
    var ctl: [Int32] = [-1, -1]
    try #require(socketpair(AF_UNIX, SOCK_DGRAM, 0, &pair) == 0)
    defer { for fd in pair { close(fd) } }
    try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &ctl) == 0)
    defer { for fd in ctl { close(fd) } }
    await stream.failSends(with: .transport)
    let outbound = family + sampleDatagram
    _ = outbound.withUnsafeBytes { send(pair[1], $0.baseAddress, $0.count, 0) }
    // Nothing ever arrives: only the time can end the wait. The notice is there before relay looks.
    await #expect(throws: PulseError.sessionEnded(errorType: 8)) {
        try await session.relay(device: pair[0], channel: ctl[0], plan: plan, grace: .milliseconds(50)) { _ in
            session.assumeIsolated { $0.note(.sessionEnded(errorType: 8)) }
        }
    }
}

// spectra-scenario: session-termination / An error that is not a transport error of the sender
// spectra-scenario: session-termination / An error that is not a transport error of the sender / errors reported without waiting
// spec-example: session-termination / errors reported without waiting
@Test func otherErrorsAreReportedWithoutWaitingForTheReader() async throws {
    // The sender fails with an error that is not a transport error: measured from the failed send.
    let sender = try await relayOutcome(sendFailsWith: .configuration, then: nil)
    #expect(sender.error == .configuration)
    #expect(sender.elapsed < .milliseconds(700))
    // The reader meets the closed connection itself: measured from the moment the connection closed.
    let reader = try await relayOutcome(sendFailsWith: nil, then: Data())
    #expect(reader.error == .disconnected)
    #expect(reader.elapsed < .milliseconds(700))
}

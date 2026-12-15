import Darwin
import Foundation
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
/// chunk that was already on its way can still be read a little later.
private actor ClosingStream: PulseStream {
    private var chunks: [Data]
    private var sendFailure: PulseError?
    init(_ inputs: [Data]) { chunks = inputs }
    func read() async throws -> Data {
        while chunks.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        return chunks.removeFirst()
    }
    func send(_ data: Data) async throws { if let sendFailure { throw sendFailure } }
    func failSends(with error: PulseError) { sendFailure = error }
    func arrive(_ chunk: Data) { chunks.append(chunk) }
    nonisolated func cancel() {}
}

/// Runs an authenticated session, makes its next send fail with `failure`, lets `late` arrive 100 ms later
/// (nothing when nil), and returns what relay threw.
private func relayFailure(
    sendFailsWith failure: PulseError?, then late: Data?, type: UInt32 = 0x93
) async throws -> PulseError? {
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
    try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &ctl) == 0)
    defer { for fd in pair + ctl { close(fd) } }
    if let failure { await stream.failSends(with: failure) }
    // One packet from this computer makes the sender run into the closed connection.
    let outbound = family + sampleDatagram
    _ = outbound.withUnsafeBytes { send(pair[1], $0.baseAddress, $0.count, 0) }
    let interface = pair[0]
    let channel = ctl[0]
    let task = Task.detached { try await session.relay(device: interface, channel: channel, plan: plan) }
    let limit = Task.detached {
        try await Task.sleep(for: .seconds(5))
        task.cancel()
    }
    defer { limit.cancel() }
    if let late {
        // An empty chunk is how a stream reports that the connection was closed.
        let chunk = late.isEmpty ? late : Frame(vendor: 0xa4c, type: type, sequence: 7, payload: late).encoded
        try await Task.sleep(for: .milliseconds(100))
        await stream.arrive(chunk)
    }
    do {
        try await task.value
        return nil
    } catch let error as PulseError {
        return error
    }
}

// spectra-scenario: session-termination / The gateway sends an end-of-session frame and closes the connection
// spectra-scenario: session-termination / The gateway sends an end-of-session frame and closes the connection / send failure followed by an end-of-session frame
// spec-example: session-termination / send failure followed by an end-of-session frame
@Test func endOfSessionFrameThatArrivedWinsOverASendFailure() async throws {
    let rows: [(PulseError, String?, UInt32, PulseError)] = [
        (.disconnected, "errorType=8 errorString=x\n", 0x93, .sessionEnded(errorType: 8)),
        (.transport, "errorType=6 errorString=x\n", 0x93, .sessionEnded(errorType: 6)),
        (.disconnected, nil, 0x93, .disconnected),
        (.transport, nil, 0x93, .transport),
        // The reader fails with another error while it is being waited for: the first error stays.
        (.disconnected, "x", 0x55, .disconnected),
    ]
    for (failure, late, type, expected) in rows {
        let thrown = try await relayFailure(sendFailsWith: failure, then: late.map { Data($0.utf8) }, type: type)
        #expect(thrown == expected)
    }
}

// spectra-scenario: session-termination / An error that is not a transport error of the sender
// spectra-scenario: session-termination / An error that is not a transport error of the sender / errors reported without waiting
// spec-example: session-termination / errors reported without waiting
@Test func otherErrorsAreReportedWithoutWaitingForTheReader() async throws {
    let clock = ContinuousClock()
    // The sender fails with an error that is not a transport error.
    var start = clock.now
    #expect(try await relayFailure(sendFailsWith: .configuration, then: nil) == .configuration)
    #expect(clock.now - start < .milliseconds(400))
    // The reader meets the closed connection itself (100 ms into the run): there is nothing to wait for.
    start = clock.now
    #expect(try await relayFailure(sendFailsWith: nil, then: Data()) == .disconnected)
    #expect(clock.now - start < .milliseconds(500))
}

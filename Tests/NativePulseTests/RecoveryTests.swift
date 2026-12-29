import Foundation
import Testing

@testable import NativePulse

/// The settings of the gateway, with some of their bytes changed.
private func configChunks(_ changes: [Int: UInt8] = [:]) -> [Data] {
    var plan = configuration()
    for (index, value) in changes { plan[index] = value }
    let packet = Frame(vendor: 0xa4c, type: 1, sequence: 5, payload: plan).encoded
    let end = Frame(vendor: 0xa4c, type: 0x8f, sequence: 6, payload: Data([0, 0, 0, 0])).encoded
    return [issued, authSuccess, packet, end]
}

private func onlineSession() async throws -> (PulseSession, TunnelPlan) {
    let (session, _) = try await beforeLogin(configChunks())
    try await session.finishAuthentication(browserGrant: loginFixture)
    let settings = try await session.receivePlan()
    return (session, settings)
}

@Test func resumptionUsesTheLatestSessionAndOnlyAfterFreshHandshake() async throws {
    let (session, plan) = try await onlineSession()
    let stream = FixtureStream([upgradeReply, versionReply, authIntro, initialInfo] + configChunks())
    let (next, renewed) = try await session.resume(matching: plan, transport: stream)
    #expect(renewed == plan)
    let writes = await stream.sent
    try #require(writes.count == 6)
    #expect(writes[1] == VersionExchange.request)
    #expect(writes[4].range(of: Data("ABCD".utf8)) != nil)
    #expect(!writes.contains { $0.range(of: Data("demo-fixture".utf8)) != nil })
    await #expect(throws: PulseError.loginRequired) {
        try await session.resume(matching: plan, transport: FixtureStream([]))
    }
    next.close()
}

// spectra-scenario: connection-recovery / The gateway gives its settings again
// spectra-scenario: connection-recovery / The gateway gives its settings again / what may differ
@Test func onlyTheAddressMayDifferAtARecovery() async throws {
    // Where the last byte of a field is in the settings.
    let address = 99, mask = 107, dns = 115, mtu = 123, domain = 128, range = 67
    // The MTU has two bytes that are used: 0x2578 is 9592, above what Che VPN accepts.
    let high = 122
    let rows: [(String, [Int: UInt8], String?)] = [
        ("nothing", [:], "10.24.0.31"),
        ("the address", [address: 33], "10.24.0.33"),
        ("a range", [range: 254], nil),
        ("a DNS server", [dns: 2], nil),
        ("a search domain", [domain: UInt8(ascii: "d")], nil),
        ("the MTU", [mtu: 121], nil),
        ("the mask", [mask: 0], nil),
        ("the address and a DNS server", [address: 33, dns: 2], nil),
        ("an MTU that is not accepted", [high: 0x25], nil),
        ("an address that is not accepted", [address - 3: 127], nil),
        ("another format of the settings", [16: 0], nil),
        ("a length that is wrong", [31: 0xff], nil),
    ]
    for (name, changes, expected) in rows {
        let (session, plan) = try await onlineSession()
        let stream = FixtureStream([upgradeReply, versionReply, authIntro, initialInfo] + configChunks(changes))
        guard let expected else {
            await #expect(throws: PulseError.settingsChanged, "\(name)") {
                try await session.resume(matching: plan, transport: stream)
            }
            continue
        }
        let (next, renewed) = try await session.resume(matching: plan, transport: stream)
        var wanted = plan
        wanted.address = renewed.address
        #expect(renewed.address.ipv4 == expected && renewed == wanted, "\(name)")
        next.close()
    }
    // The address of the gateway comes from the connection, not from the settings. From another network it can be
    // another one, also of the other kind. Only the one of IPv4 is noted: the tunnel carries nothing else.
    for (before, after) in [
        ("203.0.113.1", "203.0.113.2"), ("203.0.113.1", "2001:db8::1"), ("2001:db8::1", "203.0.113.2"),
    ] {
        let (session, given) = try await onlineSession()
        var plan = given
        plan.peer = try TLSChannel.peer(before)
        let stream = FixtureStream([upgradeReply, versionReply, authIntro, initialInfo] + configChunks(), peer: after)
        let (next, renewed) = try await session.resume(matching: plan, transport: stream)
        #expect(renewed.peer == (after.contains(":") ? nil : 0xcb00_7102), "\(before) \(after)")
        plan.peer = renewed.peer
        #expect(renewed == plan)
        next.close()
    }
    // Changed settings, and something unknown before the gateway has said that this was all: they are not compared.
    let unfinished = Frame(vendor: 0xa4c, type: 0x55, sequence: 9, payload: Data([0, 0])).encoded
    let (session, plan) = try await onlineSession()
    let changed = FixtureStream(
        [upgradeReply, versionReply, authIntro, initialInfo] + configChunks([dns: 2]).dropLast() + [unfinished])
    await #expect(throws: PulseError.configuration, "an answer that is not complete") {
        try await session.resume(matching: plan, transport: changed)
    }
    // Too short to say what it is; and something else than settings, which is not a change of the settings.
    for (type, expected) in [(1, PulseError.settingsChanged), (0x55, .configuration), (0x8f, .configuration)] {
        let (session, plan) = try await onlineSession()
        let frame = Frame(vendor: 0xa4c, type: UInt32(type), sequence: 5, payload: Data([0, 0])).encoded
        let stream = FixtureStream([upgradeReply, versionReply, authIntro, initialInfo, issued, authSuccess, frame])
        await #expect(throws: expected, "\(type)") {
            try await session.resume(matching: plan, transport: stream)
        }
    }
}

// spectra-scenario: session-termination / The gateway asks for a new sign-in during resumption
// spectra-scenario: session-termination / The gateway asks for a new sign-in during resumption / fresh challenge while resuming and while first signing in
// spec-example: session-termination / fresh challenge while resuming and while first signing in
@Test func reauthenticationDoesNotReplayOnChallenge() async throws {
    let (session, plan) = try await onlineSession()
    let stream = FixtureStream([upgradeReply, versionReply, authIntro, initialInfo, initialInfo])
    await #expect(throws: PulseError.sessionEnded(errorType: nil)) {
        try await session.resume(matching: plan, transport: stream)
    }
    // The stored grant went out once and was not replayed in answer to the challenge.
    #expect(await stream.sent.count == 5)
    // First sign-in: the same answer stays a request for additional authentication.
    let (fresh, _) = try await beforeLogin([initialInfo])
    await #expect(throws: PulseError.additionalAuthentication) {
        try await fresh.finishAuthentication(browserGrant: loginFixture)
    }
    // A device check requested while resuming is not the gateway turning the grant down: it keeps its error.
    let deviceCheck = Frame(
        vendor: 0x5597, type: 5, sequence: 3,
        payload: Data([
            0, 10, 76, 1, 1, 9, 0, 32, 254, 0, 10, 76, 0, 0, 0, 1, 0, 0, 0, 79, 64, 0, 0, 20,
            1, 1, 0, 12, 254, 0, 10, 76, 0, 0, 0, 3,
        ])
    ).encoded
    let (checked, checkedPlan) = try await onlineSession()
    let answers = [upgradeReply, versionReply, authIntro, initialInfo, deviceCheck]
    await #expect(throws: PulseError.deviceCheck) {
        try await checked.resume(matching: checkedPlan, transport: FixtureStream(answers))
    }
}

private func endedChunks(_ payload: String) -> [Data] {
    let ended = Frame(vendor: 0xa4c, type: 0x93, sequence: 5, payload: Data(payload.utf8)).encoded
    return [issued, authSuccess, ended]
}

// spectra-scenario: session-termination / The gateway ends a session during resumption
// spectra-scenario: session-termination / The gateway ends a session during resumption / 0x93 while resuming and while first connecting
// spec-example: session-termination / 0x93 while resuming and while first connecting
@Test func endOfSessionWhileResumingIsClassifiedAsEnded() async throws {
    for (payload, expected) in [("errorType=8 errorString=x\n", UInt32(8) as UInt32?), ("garbage", nil)] {
        let (session, plan) = try await onlineSession()
        let stream = FixtureStream([upgradeReply, versionReply, authIntro, initialInfo] + endedChunks(payload))
        await #expect(throws: PulseError.sessionEnded(errorType: expected)) {
            try await session.resume(matching: plan, transport: stream)
        }
    }
    // First tunnel setup: the session was never established, and the frame is read in the same way.
    for (payload, expected) in [("errorType=8 errorString=x\n", UInt32(8) as UInt32?), ("garbage", nil)] {
        let (fresh, _) = try await beforeLogin(endedChunks(payload))
        try await fresh.finishAuthentication(browserGrant: loginFixture)
        await #expect(throws: PulseError.sessionEnded(errorType: expected)) { try await fresh.receivePlan() }
    }
}

// spectra-scenario: session-termination / The gateway ends the session before the plan request
// spectra-scenario: session-termination / The gateway ends the session before the plan request / 0x93 in each earlier step
@Test func endOfSessionIsReadInEveryStep() async throws {
    // What came before the frame, the error of a resumption, and the error of a first connection.
    let rows: [(String, [Data], PulseError)] = [
        ("version exchange", [upgradeReply], .invalidVersion),
        ("start of the authentication", [upgradeReply, versionReply], .malformedFrame),
        ("request for the sign-in", [upgradeReply, versionReply, authIntro], .malformedFrame),
        ("answer to the grant", [upgradeReply, versionReply, authIntro, initialInfo], .sessionEnded(errorType: 8)),
        ("confirmation", [upgradeReply, versionReply, authIntro, initialInfo, issued], .sessionEnded(errorType: 8)),
    ]
    let ended = endedChunks("errorType=8 errorString=x\n").suffix(1)
    for (step, before, first) in rows {
        let (session, plan) = try await onlineSession()
        await #expect(throws: PulseError.sessionEnded(errorType: 8), "\(step)") {
            try await session.resume(matching: plan, transport: FixtureStream(before + ended))
        }
        let fresh = PulseSession(gateway: try fixtureGateway(), stream: FixtureStream(before + ended))
        await #expect(throws: first, "\(step)") {
            _ = try await fresh.negotiate()
            try await fresh.startAuthentication()
            try await fresh.finishAuthentication(browserGrant: loginFixture)
        }
    }
    // The text is not read as a number when it is none.
    let (session, plan) = try await onlineSession()
    await #expect(throws: PulseError.sessionEnded(errorType: nil)) {
        try await session.resume(
            matching: plan, transport: FixtureStream([upgradeReply] + endedChunks("garbage").suffix(1)))
    }
}

// spectra-scenario: session-termination / The gateway refuses a resumption
// spectra-scenario: session-termination / The gateway refuses a resumption / refusal while resuming and while first connecting
// spec-example: session-termination / refusal while resuming and while first connecting
@Test func refusedResumptionIsReportedAsAnEndedSession() async throws {
    let forbidden = Data("HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n".utf8)
    let unauthorized = Data("HTTP/1.1 401 Unauthorized\r\nContent-Length: 0\r\n\r\n".utf8)
    let eapFailure = Frame(
        vendor: 0x5597, type: 5, sequence: 4, payload: Data([0, 10, 76, 1, 4, 9, 0, 4])
    ).encoded
    let refusals: [[Data]] = [
        [forbidden],
        [unauthorized],
        [upgradeReply, versionReply, authIntro, initialInfo, eapFailure],
    ]
    for answers in refusals {
        let (session, plan) = try await onlineSession()
        await #expect(throws: PulseError.sessionEnded(errorType: nil)) {
            try await session.resume(matching: plan, transport: FixtureStream(answers))
        }
    }
    // First connection: the same answers stay a sign-in refusal.
    let first = PulseSession(gateway: try fixtureGateway(), stream: FixtureStream([forbidden]))
    await #expect(throws: PulseError.denied) { try await first.negotiate() }
    let (fresh, _) = try await beforeLogin([eapFailure])
    await #expect(throws: PulseError.denied) {
        try await fresh.finishAuthentication(browserGrant: loginFixture)
    }
}

/// The gateway gives its own settings again, not the narrowed ones.
@Test func resumptionComparesWhatTheGatewayGaveAlsoWithAScope() async throws {
    let scope: [ClosedRange<UInt32>] = [0x0a18_0005...0x0a18_0005]
    func again() -> FixtureStream {
        FixtureStream([upgradeReply, versionReply, authIntro, initialInfo] + configChunks())
    }
    let (first, given) = try await onlineSession()
    let narrowed = try given.applied(to: scope).plan
    #expect(narrowed != given)
    try await first.resume(matching: given, transport: again()).session.close()
    let (second, _) = try await onlineSession()
    await #expect(throws: PulseError.settingsChanged) {
        try await second.resume(matching: narrowed, transport: again())
    }
}

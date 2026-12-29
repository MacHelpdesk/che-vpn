import Foundation
import Testing

@testable import NativePulse

let authIntro = Frame(vendor: 0x5597, type: 5, sequence: 1, payload: Data([0, 10, 76, 1])).encoded
let initialInfo = Frame(
    vendor: 0x5597, type: 5, sequence: 2,
    payload: Data([0, 10, 76, 1, 1, 9, 0, 12, 254, 0, 10, 76, 0, 0, 0, 1])
).encoded
let issued = Frame(
    vendor: 0x5597, type: 5, sequence: 3,
    payload: Data([
        0, 10, 76, 1, 1, 10, 0, 28, 254, 0, 10, 76, 0, 0, 0, 1,
        0, 0, 13, 83, 192, 0, 0, 16, 0, 0, 5, 131, 65, 66, 67, 68,
    ])
).encoded
let authSuccess = Frame(vendor: 0x5597, type: 7, sequence: 4, payload: Data([0, 10, 76, 1, 3, 10, 0, 4]))
    .encoded
let loginFixture = Data("DSID=demo-fixture".utf8)

func beforeLogin(_ responses: [Data]) async throws -> (PulseSession, FixtureStream) {
    let transport = FixtureStream([upgradeReply, versionReply, authIntro, initialInfo] + responses)
    let session = PulseSession(gateway: try fixtureGateway(), stream: transport)
    _ = try await session.negotiate()
    try await session.startAuthentication()
    return (session, transport)
}

@Test func approvedBrowserLoginRequiresARealEAPSuccessAndIgnoresTLSBoundaries() async throws {
    let input = authIntro + initialInfo + issued + authSuccess
    let chunks = input.map { Data([$0]) }
    let stream = FixtureStream([upgradeReply, versionReply] + chunks)
    let session = PulseSession(gateway: try fixtureGateway(), stream: stream)
    _ = try await session.negotiate()
    try await session.startAuthentication()
    let before = await stream.sent
    #expect(before.count == 4)
    #expect(!before.contains { $0.range(of: loginFixture) != nil })
    try await session.finishAuthentication(browserGrant: loginFixture)
    let sent = await stream.sent
    try #require(sent.count == 6)
    #expect(try sent[2].number(4, as: UInt32.self) == 136)
    #expect(try sent[3].number(4, as: UInt32.self) == 6)
    #expect(sent[4].range(of: Data("demo-fixture".utf8)) != nil)
    #expect(sent[4].range(of: Data("CheVPN/".utf8)) != nil)
    #expect(sent[4].range(of: Data("Pulse-Secure".utf8)) == nil)
    #expect(sent[5].count == 32 && sent[5][21] == 10)
    await #expect(throws: PulseError.loginRequired) {
        try await session.finishAuthentication(browserGrant: loginFixture)
    }
}

@Test func malformedOrMissingLoginNeverReachesTheTransport() async throws {
    for data in [Data(), Data("wrong=value".utf8), Data("DSID=a;b".utf8), Data("DSID=abc\nx".utf8)] {
        let (session, stream) = try await beforeLogin([])
        await #expect(throws: PulseError.loginRequired) {
            try await session.finishAuthentication(browserGrant: data)
        }
        #expect(await stream.sent.count == 4)
    }
}

@Test func authenticationRejectionsAndExtraChallengesAreTerminal() async throws {
    let failure = Frame(vendor: 0x5597, type: 5, sequence: 4, payload: Data([0, 10, 76, 1, 4, 9, 0, 4])).encoded
    let check = Frame(
        vendor: 0x5597, type: 5, sequence: 3,
        payload: Data([
            0, 10, 76, 1, 1, 9, 0, 32, 254, 0, 10, 76, 0, 0, 0, 1, 0, 0, 0, 79, 64, 0, 0, 20,
            1, 1, 0, 12, 254, 0, 10, 76, 0, 0, 0, 3,
        ])
    ).encoded
    var bad = issued
    bad[39] = 0
    for (response, error): (Data, PulseError) in [
        (failure, .denied), (initialInfo, .additionalAuthentication), (check, .deviceCheck),
        (bad, .malformedFrame), (issued + failure, .denied),
    ] {
        let (session, _) = try await beforeLogin([response])
        await #expect(throws: error) { try await session.finishAuthentication(browserGrant: loginFixture) }
    }
}

@Test func clientCertificateIsNeverSilentlySubstituted() async throws {
    let ttls = Frame(vendor: 0x5597, type: 5, sequence: 2, payload: Data([0, 10, 76, 1, 1, 7, 0, 6, 21, 32]))
        .encoded
    let stream = FixtureStream([upgradeReply, versionReply, authIntro, ttls])
    let session = PulseSession(gateway: try fixtureGateway(), stream: stream)
    _ = try await session.negotiate()
    await #expect(throws: PulseError.additionalAuthentication) { try await session.startAuthentication() }
    #expect(await stream.sent.count == 4)
}

/// Whether another session may get the same sign-in depends on it.
@Test func theSessionKnowsWhetherTheGatewayHasAnsweredTheSignIn() async throws {
    for (answers, answered) in [([Data](), false), ([issued], true)] {
        let (session, _) = try await beforeLogin(answers)
        #expect(await !session.grantAnswered)
        await #expect(throws: PulseError.disconnected) { try await session.finishAuthentication(browserGrant: loginFixture) }
        #expect(await session.grantAnswered == answered)
    }
}

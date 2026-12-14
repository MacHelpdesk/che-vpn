import Foundation
import Testing

@testable import NativePulse

private func configChunks(_ address: UInt8 = 31) -> [Data] {
    var plan = configuration()
    let start = 92
    plan[start + 7] = address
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
    let next = try await session.resume(matching: plan, transport: stream)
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

@Test func changedNetworkAssignmentStopsResumption() async throws {
    let (session, plan) = try await onlineSession()
    let stream = FixtureStream([upgradeReply, versionReply, authIntro, initialInfo] + configChunks(33))
    await #expect(throws: PulseError.configuration) {
        try await session.resume(matching: plan, transport: stream)
    }
}

@Test func reauthenticationDoesNotReplayOnChallenge() async throws {
    let (session, plan) = try await onlineSession()
    let stream = FixtureStream([upgradeReply, versionReply, authIntro, initialInfo, initialInfo])
    await #expect(throws: PulseError.additionalAuthentication) {
        try await session.resume(matching: plan, transport: stream)
    }
    #expect(await stream.sent.count == 5)
}

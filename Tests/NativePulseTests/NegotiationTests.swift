import Foundation
import Testing

@testable import NativePulse

actor FixtureStream: PulseStream {
    private var segments: [Data]
    private(set) var sent: [Data] = []
    private let other: String?
    /// `peer` is the address of the gateway, as TLSChannel has it. Without one the stream does not say.
    init(_ segments: [Data], peer: String? = nil) {
        self.segments = segments
        other = peer
    }
    nonisolated func peer() throws -> UInt32? { try other.flatMap { try TLSChannel.peer($0) } }
    func read() async throws -> Data {
        if segments.isEmpty { throw PulseError.disconnected }
        return segments.removeFirst()
    }
    func send(_ data: Data) async throws { sent.append(data) }
    nonisolated func cancel() {}
}

func fixtureGateway() throws -> Gateway {
    try Gateway(origin: "https://vpn.example.org:8443/", path: "/dept/sso")
}

@Test func nativeNegotiationPreservesTheFourBytesAndTheNextRecord() async throws {
    let stream = FixtureStream([upgradeReply, versionReply.prefix(16), versionReply.suffix(4) + emptyFrame])
    let session = PulseSession(gateway: try fixtureGateway(), stream: stream)
    let selected = try await session.negotiate()
    #expect(selected == 2)
    let requests = await stream.sent
    try #require(requests.count == 2)
    let http = String(decoding: requests[0], as: UTF8.self)
    #expect(http.hasPrefix("GET /dept/sso HTTP/1.1\r\n"))
    #expect(http.contains("Host: vpn.example.org:8443\r\n"))
    #expect(!http.lowercased().contains("cookie"))
    #expect(!http.lowercased().contains("authorization:"))
    #expect(requests[1] == VersionExchange.request)
    let next = try await session.nextFrame()
    #expect(next.encoded == emptyFrame)
}

@Test func shortenedVersionResponseDoesNotProceedToLogin() async throws {
    let stream = FixtureStream([upgradeReply, versionReply.prefix(16)])
    let session = PulseSession(gateway: try fixtureGateway(), stream: stream)
    await #expect(throws: PulseError.disconnected) { try await session.negotiate() }
    #expect(await stream.sent.count == 2)
}

@Test func rejectsRefusedHTTPUpgradeBeforeSendingVersionOrLogin() async throws {
    let stream = FixtureStream([Data("HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n".utf8)])
    let session = PulseSession(gateway: try fixtureGateway(), stream: stream)
    await #expect(throws: PulseError.denied) { try await session.negotiate() }
    #expect(await stream.sent.count == 1)
}

@Test func helperCannotAcceptCredentialsOrAnInjectedHTTPHeader() throws {
    for (origin, path) in [
        ("https://user:pass@vpn.example.org/", "/"),
        ("http://vpn.example.org/", "/"),
        ("https://vpn.example.org/", "/staff\r\nInjected: invalid"),
        ("https://vpn.example.org/", "/staff\u{0}other"),
        ("https://vpn.example.org/", "/staff?code=invalid"),
        ("https://vpn.example.org:99999/", "/"),
    ] {
        #expect(throws: PulseError.invalidEndpoint) { try Gateway(origin: origin, path: path) }
    }
}

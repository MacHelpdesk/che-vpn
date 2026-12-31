import Foundation
import LocalChannel

protocol PulseStream: Sendable {
    func read() async throws -> Data
    func send(_ data: Data) async throws
    func cancel()
    /// The address of the other end, when it is one of IPv4. The traffic to it must not go into the tunnel.
    func peer() throws -> UInt32?
}
extension PulseStream {
    func peer() throws -> UInt32? { nil }
}

package struct Gateway: Sendable {
    let host: String
    let port: UInt16
    let path: String
    package init(origin: String, path: String) throws {
        guard !origin.utf8.contains(0), !path.utf8.contains(0),
            cv_valid_origin(origin) == 1, cv_valid_path(path) == 1,
            let url = URL(string: origin), let name = url.host,
            let number = UInt16(exactly: url.port ?? 443), number != 0
        else { throw PulseError.invalidEndpoint }
        self.host = name
        self.port = number
        self.path = path
    }

    var request: Data {
        let authority = port == 443 ? host : "\(host):\(port)"
        return Data(
            [
                "GET \(path) HTTP/1.1", "Host: \(authority)", "User-Agent: CheVPN/0.3 (macOS)",
                "Content-Type: EAP", "Connection: Upgrade", "Upgrade: IF-T/TLS 1.0", "Content-Length: 0", "",
                "",
            ].joined(separator: "\r\n").utf8)
    }
}

package actor PulseSession {
    let gateway: Gateway
    nonisolated let stream: any PulseStream
    /// It takes the place of a session that had been established.
    private let replaces: Bool
    private var decoder = FrameDecoder()
    private(set) var version: UInt8?
    private var sequence: UInt32 = 1
    enum Authentication {
        case initial
        case waiting(UInt8)
        case pending, complete
    }
    var authentication = Authentication.initial
    var resumedGrant: Data?
    /// The gateway has answered the grant of the sign-in.
    package internal(set) var grantAnswered = false
    /// The end of the session the reader of the data transfer has read, set before it raises the error:
    /// what the transfer reports when its sending side failed first. A session runs one transfer.
    var endNotice: PulseError?

    init(gateway: Gateway, stream: any PulseStream, replacing: Bool = false) {
        self.gateway = gateway
        self.replaces = replacing
        self.stream = stream
    }

    package init(gateway: Gateway) throws {
        self.gateway = gateway
        self.replaces = false
        self.stream = try TLSChannel(gateway)
    }

    package nonisolated func close() { stream.cancel() }

    /// How long the last message may take.
    package static let farewell: Duration = .seconds(1)
    private(set) var left = false
    /// The session that is taking the place of this one.
    var successor: PulseSession?

    /// Tells the gateway that the person is done with the session. Without it the gateway keeps the session until it times
    /// out, and warns about it at the next sign-in. Sent once, and only for a session there is. No answer is waited for,
    /// and nothing depends on it: the connection may be gone.
    package func leave(within limit: Duration = PulseSession.farewell) async {
        if let successor { return await successor.leave(within: limit) }
        guard case .complete = authentication, !left else { return }
        left = true
        await withTaskGroup(of: Void.self) { group in
            group.addTask { try? await self.sendFrame(Frame.juniper, Frame.farewell) }
            group.addTask { try? await Task.sleep(for: limit) }
            await group.next()
            group.cancelAll()
        }
    }

    package func negotiate() async throws -> UInt8 {
        guard version == nil else { throw PulseError.invalidVersion }
        try await stream.send(gateway.request)
        var http = UpgradeDecoder()
        while true {
            let next = try await readChunk()
            if let extra = try http.feed(next) {
                try decoder.feed(extra)
                break
            }
        }
        try await stream.send(VersionExchange.request)
        let selected = try VersionExchange.accept(try await answer())
        version = selected
        return selected
    }

    private func readChunk() async throws -> Data {
        try Task.checkCancellation()
        let chunk = try await stream.read()
        guard !chunk.isEmpty else { throw PulseError.disconnected }
        return chunk
    }

    func nextFrame() async throws -> Frame {
        while true {
            if let message = try decoder.pop() { return message }
            let chunk = try await readChunk()
            try decoder.feed(chunk)
        }
    }

    /// The answer to a step before the settings are asked for. The gateway can end the session in place of it: a session
    /// that is taken up again at every step, a new one once the sign-in was handed over (`signedIn`). Before that there
    /// is no session to end, and such a frame is an answer like any other that does not belong there. One that came
    /// while the person signed in is read only after that, and counts as one that came later.
    func answer(signedIn: Bool = false) async throws -> Frame {
        let frame = try await nextFrame()
        if replaces || signedIn, frame.vendor == Frame.juniper, frame.type == 0x93 {
            throw PulseError.sessionEnded(errorType: SessionEnd.errorType(frame.payload))
        }
        return frame
    }

    func sendFrame(_ vendor: UInt32, _ type: UInt32, _ body: Data = Data()) async throws {
        guard version != nil, body.count <= Frame.limit - 16 else { throw PulseError.malformedFrame }
        let frame = Frame(vendor: vendor, type: type, sequence: sequence, payload: body)
        sequence &+= 1
        try await stream.send(frame.encoded)
    }
}

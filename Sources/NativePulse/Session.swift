import Foundation
import LocalChannel

protocol PulseStream: Sendable {
    func read() async throws -> Data
    func send(_ data: Data) async throws
    func cancel()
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
    /// The end of the session the reader of the data transfer has read, set before it raises the error:
    /// what the transfer reports when its sending side failed first. A session runs one transfer.
    var endNotice: PulseError?

    init(gateway: Gateway, stream: any PulseStream) {
        self.gateway = gateway
        self.stream = stream
    }

    package init(gateway: Gateway) throws {
        self.gateway = gateway
        self.stream = try TLSChannel(gateway)
    }

    package nonisolated func close() { stream.cancel() }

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
        let selected = try VersionExchange.accept(try await nextFrame())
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

    func sendFrame(_ vendor: UInt32, _ type: UInt32, _ body: Data = Data()) async throws {
        guard version != nil, body.count <= Frame.limit - 16 else { throw PulseError.malformedFrame }
        let frame = Frame(vendor: vendor, type: type, sequence: sequence, payload: body)
        sequence &+= 1
        try await stream.send(frame.encoded)
    }
}

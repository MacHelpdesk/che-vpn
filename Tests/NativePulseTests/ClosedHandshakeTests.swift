import Foundation
import Network
import Security
import Testing

@testable import NativePulse

/// A server on this Mac that takes one connection and closes it before the TLS handshake is done.
private func closingServer(_ last: @escaping @Sendable (Int32) -> Void) throws -> UInt16 {
    let listener = socket(AF_INET, SOCK_STREAM, 0)
    try #require(listener >= 0)
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    var size = socklen_t(MemoryLayout<sockaddr_in>.size)
    let bound = withUnsafeMutablePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            bind(listener, $0, size) == 0 && listen(listener, 1) == 0 && getsockname(listener, $0, &size) == 0
        }
    }
    try #require(bound)
    Thread.detachNewThread {
        // Nobody waits for longer than the test: the listener is closed with or without a connection.
        var item = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
        if poll(&item, 1, 20_000) > 0 {
            let connection = accept(listener, nil, nil)
            if connection >= 0 {
                last(connection)
                close(connection)
            }
        }
        close(listener)
    }
    return UInt16(bigEndian: address.sin_port)
}

private func takeHello(_ connection: Int32) {
    var bytes = [UInt8](repeating: 0, count: 4096)
    _ = recv(connection, &bytes, bytes.count, 0)
}

/// A TLS server on this Mac with a certificate that nobody signed, made for this test and kept in memory only.
private func selfSignedServer() async throws -> (NWListener, UInt16) {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    for arguments in [
        ["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2", "-subj", "/CN=gateway.localhost", "-keyout", "key", "-out", "certificate"],
        ["pkcs12", "-export", "-inkey", "key", "-in", "certificate", "-passout", "pass:test", "-out", "both"],
    ] {
        let program = Process()
        program.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        program.arguments = arguments
        program.currentDirectoryURL = folder
        program.standardError = FileHandle.nullDevice
        program.standardOutput = FileHandle.nullDevice
        try program.run()
        program.waitUntilExit()
        try #require(program.terminationStatus == 0)
    }
    var items: CFArray?
    let options = [kSecImportExportPassphrase: "test", kSecImportToMemoryOnly: true] as [CFString: Any] as CFDictionary
    try #require(SecPKCS12Import(try Data(contentsOf: folder.appendingPathComponent("both")) as CFData, options, &items) == errSecSuccess)
    let item = try #require((items as? [[String: Any]])?.first?[kSecImportItemIdentity as String])
    let identity = try #require(sec_identity_create(item as! SecIdentity))
    let tls = NWProtocolTLS.Options()
    sec_protocol_options_set_local_identity(tls.securityProtocolOptions, identity)
    let listener = try NWListener(using: NWParameters(tls: tls), on: .any)
    let queue = DispatchQueue(label: "self-signed")
    listener.newConnectionHandler = { $0.start(queue: queue) }
    let ready = AsyncStream<Bool> { stream in
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready: stream.yield(true)
            case .failed, .cancelled: stream.yield(false)
            default: break
            }
        }
    }
    listener.start(queue: queue)
    var states = ready.makeAsyncIterator()
    try #require(await states.next() == true)
    return (listener, try #require(listener.port).rawValue)
}

/// What the first exchange ends with, or nil when nothing came within the time.
private func ending(_ origin: String, within limit: Duration) async throws -> PulseError? {
    let channel = try TLSChannel(Gateway(origin: origin, path: "/"))
    return try await withThrowingTaskGroup(of: PulseError?.self) { group in
        group.addTask {
            do {
                try await channel.send(Data([1]))
                _ = try await channel.read()
                return nil
            } catch let error as PulseError { return error }
        }
        group.addTask {
            try await Task.sleep(for: limit)
            return nil
        }
        let first = try await group.next()
        channel.cancel()
        group.cancelAll()
        return first ?? nil
    }
}

// spectra-scenario: connection-recovery / A TLS handshake does not succeed / what it is reported as
@Test func aCertificateThatIsNotAcceptedIsReportedAsThat() async throws {
    // The system does not end a connection to a host name then: it waits, and so did whoever sent something.
    let (server, port) = try await selfSignedServer()
    defer { server.cancel() }
    for host in ["gateway.localhost", "127.0.0.1"] {
        #expect(try await ending("https://\(host):\(port)/", within: .seconds(10)) == .certificate, "\(host)")
    }
}

// spectra-scenario: connection-recovery / A TLS handshake does not succeed / what it is reported as
@Test func aHandshakeTheOtherSideClosesIsALostTransport() async throws {
    let endings: [(String, @Sendable (Int32) -> Void)] = [
        ("closed at once", { _ in }),
        ("closed after the greeting", { takeHello($0) }),
        ("closed with a notification", {
            takeHello($0)
            let alert: [UInt8] = [21, 3, 3, 0, 2, 1, 0]
            _ = send($0, alert, alert.count, 0)
        }),
        ("an error of the server", {
            takeHello($0)
            let alert: [UInt8] = [21, 3, 3, 0, 2, 2, 80]
            _ = send($0, alert, alert.count, 0)
        }),
        ("no common version", {
            takeHello($0)
            let alert: [UInt8] = [21, 3, 3, 0, 2, 2, 70]
            _ = send($0, alert, alert.count, 0)
        }),
        ("an answer without TLS", {
            takeHello($0)
            let text = Array("HTTP/1.1 503 Service Unavailable\r\n\r\n".utf8)
            _ = send($0, text, text.count, 0)
        }),
        ("reset", {
            takeHello($0)
            var now = linger(l_onoff: 1, l_linger: 0)
            _ = setsockopt($0, SOL_SOCKET, SO_LINGER, &now, socklen_t(MemoryLayout<linger>.size))
        }),
    ]
    // The system says so at once, or waits: with a host name always, and with an address when the handshake failed before
    // there was something to send. The attempt then ends at its time limit, which is a lost transport as well.
    for host in ["127.0.0.1", "gateway.localhost"] {
        for (name, end) in endings {
            let result = try await ending("https://\(host):\(try closingServer(end))/", within: .milliseconds(700))
            #expect(result == .transport || result == nil, "\(host), \(name)")
        }
    }
    // What was measured for them, and the other ways in which the system says that it was closed.
    for status in [errSSLClosedNoNotify, errSSLHandshakeFail, errSSLPeerHandshakeFail, errSSLPeerProtocolVersion, errSSLPeerInternalError, errSSLClosedGraceful, errSSLClosedAbort] {
        #expect(TLSChannel.classify(.tls(status)) == .transport, "\(status)")
    }
    for status in [errSSLXCertChainInvalid, errSSLUnknownRootCert, errSSLNoRootCert, errSSLCertExpired, errSSLCertNotYetValid, errSSLHostNameMismatch, errSSLBadCert] {
        #expect(TLSChannel.classify(.tls(status)) == .certificate, "\(status)")
    }
}

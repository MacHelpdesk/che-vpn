import Foundation
import Network
import Security
import Synchronization

/// Network.framework handles certificate chains, host-name verification, SNI and TLS.
final class TLSChannel: PulseStream, @unchecked Sendable {
    let connection: NWConnection
    /// Why the connection was given up before it was there.
    private let refusal = Mutex<PulseError?>(nil)

    init(_ gateway: Gateway) throws {
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        sec_protocol_options_add_tls_application_protocol(tls.securityProtocolOptions, "http/1.1")
        let params = NWParameters(tls: tls, tcp: Self.tcpOptions())
        guard let port = NWEndpoint.Port(rawValue: gateway.port) else { throw PulseError.invalidEndpoint }
        connection = NWConnection(host: NWEndpoint.Host(gateway.host), port: port, using: params)
        // A connection to a host name does not end when the certificate is not accepted: the system waits for another
        // network, and what was sent gets no answer. Other reasons to wait can pass, and have the time limit of the
        // caller.
        connection.stateUpdateHandler = { [weak self] state in
            guard case .waiting(let error) = state, Self.classify(error) == .certificate, let self else { return }
            self.refusal.withLock { $0 = .certificate }
            self.connection.cancel()
        }
        connection.start(queue: DispatchQueue(label: "org.psychquant.che-vpn.tls"))
    }

    /// Until a transport that stopped without a word is given up, the routes and the DNS of the tunnel lead nowhere.
    /// When something was sent, which is what a person at the computer does, the drop time gives it up. The system looks
    /// at it only when it sends again, at growing intervals, so it can take about twice as long. When nothing was sent,
    /// the keepalive does it.
    static func tcpOptions() -> NWProtocolTCP.Options {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 30
        tcp.keepaliveInterval = 10
        tcp.keepaliveCount = 3
        tcp.connectionTimeout = 12
        tcp.connectionDropTime = 15
        return tcp
    }

    private func address(_ endpoint: NWEndpoint?) -> String? {
        guard case .hostPort(let host, _) = endpoint else { return nil }
        switch host {
        case .ipv4(let address): return address.debugDescription
        case .ipv6(let address): return address.debugDescription.components(separatedBy: "%")[0]
        default: return nil
        }
    }
    var localAddress: String? { address(connection.currentPath?.localEndpoint) }
    var remoteAddress: String? { address(connection.currentPath?.remoteEndpoint) }
    func peer() throws -> UInt32? { try Self.peer(remoteAddress) }
    static func peer(_ address: String?) throws -> UInt32? {
        guard let address else { throw PulseError.configuration }
        var ipv4 = in_addr()
        if inet_pton(AF_INET, address, &ipv4) == 1 { return UInt32(bigEndian: ipv4.s_addr) }
        guard address.contains(":") else { throw PulseError.configuration }
        return nil
    }
    func cancel() { connection.cancel() }
    deinit { connection.cancel() }

    private func failure(_ error: NWError) -> PulseError { refusal.withLock { $0 } ?? Self.classify(error) }

    private static let certificateErrors: Set<OSStatus> = [
        errSSLXCertChainInvalid, errSSLBadCert, errSSLUnknownRootCert, errSSLNoRootCert, errSSLCertExpired,
        errSSLCertNotYetValid, errSSLHostNameMismatch,
    ]

    static func classify(_ error: NWError) -> PulseError {
        // Other errors of the handshake are not about the certificate: the other side closed the connection, is not able
        // to answer, or does not speak TLS (measured, docs/compatibility.md).
        if case .tls(let status) = error, certificateErrors.contains(status) { return .certificate }
        if case .posix(.ETIMEDOUT) = error { return .timeout }
        return .transport
    }

    func send(_ data: Data) async throws {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                connection.send(
                    content: data,
                    completion: .contentProcessed { error in
                        if let error {
                            continuation.resume(throwing: self.failure(error))
                        } else {
                            continuation.resume()
                        }
                    })
            }
        } onCancel: {
            self.cancel()
        }
    }

    func read() async throws -> Data {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { content, _, _, error in
                    if let bytes = content, !bytes.isEmpty {
                        continuation.resume(returning: bytes)
                    } else if let error {
                        continuation.resume(throwing: self.failure(error))
                    } else {
                        continuation.resume(throwing: PulseError.disconnected)
                    }
                }
            }
        } onCancel: {
            self.cancel()
        }
    }
}

import CryptoKit
import Darwin
import Foundation
import LightweightCodeRequirements
import LocalChannel
import NativePulse
import Security
import VPNCore

/// The pair of keys of this Mac, for every outward connection. The person registers the public one with a provider. The
/// private one is kept in the login keychain, and nothing but this program reads it.
enum OutwardKey {
    static let service = "org.psychquant.che-vpn.outward"

    struct Keychain: Sendable {
        /// Nil when there is no such item. Throws when the keychain does not give it.
        var read: @Sendable () throws -> Data?
        var add: @Sendable (Data) throws -> Void

        static let login = Keychain(
            read: {
                var query = item
                query[kSecMatchLimit as String] = kSecMatchLimitOne
                query[kSecReturnData as String] = true
                var found: CFTypeRef?
                switch SecItemCopyMatching(query as CFDictionary, &found) {
                case errSecSuccess: return found as? Data ?? Data()
                case errSecItemNotFound: return nil
                default: throw Failure.keyUnavailable
                }
            },
            add: { secret in
                var new = item
                new[kSecAttrLabel as String] = "Che VPN WireGuard"
                new[kSecValueData as String] = secret
                // It fails when another process has added one meanwhile. That one is used then.
                let code = SecItemAdd(new as CFDictionary, nil)
                guard code == errSecSuccess || code == errSecDuplicateItem else { throw Failure.keyUnavailable }
            })

        private static var item: [String: Any] {
            [
                kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                kSecAttrAccount as String: "private-key", kSecAttrSynchronizable as String: false,
            ]
        }
    }

    private static func read(_ keychain: Keychain) throws -> Curve25519.KeyAgreement.PrivateKey? {
        guard let bytes = try keychain.read() else { return nil }
        // Never replaced: the provider knows the key that belongs to what is there.
        guard let key = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: bytes) else { throw Failure.keyUnavailable }
        return key
    }

    /// The public key. The pair is made when there is none.
    static func pair(_ keychain: Keychain = .login) throws -> String {
        if try read(keychain) == nil { try keychain.add(Curve25519.KeyAgreement.PrivateKey().rawRepresentation) }
        guard let key = try read(keychain) else { throw Failure.keyUnavailable }
        return key.publicKey.rawRepresentation.base64EncodedString()
    }

    /// The private key, for the engine.
    static func secret(_ keychain: Keychain = .login) throws -> Data {
        guard let key = try read(keychain) else { throw Failure.keyUnavailable }
        return key.rawRepresentation
    }
}

/// `--outward key` and `--outward add [name]`, which the terminal commands start.
enum OutwardCommand {
    static func run(_ arguments: [String]) -> Int32 {
        do {
            switch arguments.first {
            case "key" where arguments.count == 1: print(try OutwardKey.pair())
            case "add" where arguments.count <= 2:
                // One byte more than is accepted shows that there is more.
                let file = try FileHandle.standardInput.read(upToCount: 65537) ?? Data()
                let (entry, _) = try Store.local.insertOutward(
                    file, own: OutwardKey.pair(), name: arguments.count == 2 ? arguments[1] : "")
                print(entry.identifier)
            default: return 1
            }
            return 0
        } catch {
            FileHandle.standardError.write(Data((Store.explain(error) + "\n").utf8))
            return 1
        }
    }
}

/// What the engine is given, in the names it reads.
struct EngineSettings: Codable, Equatable, Sendable {
    let privateKey: String
    let publicKey: String
    let server: String
    private enum CodingKeys: String, CodingKey {
        case privateKey = "private_key"
        case publicKey = "public_key"
        case server
    }
}

/// What the engine says of the server, and only when it changes.
enum EngineReport: Sendable { case answers, silent }

/// An engine that runs. The reports end when it has ended.
struct EngineLink: Sendable {
    let reports: AsyncStream<EngineReport>
    let stop: @Sendable () -> Void
}

enum Engine {
    static let name = "che-vpn-wireguard"

    static func start(_ settings: EngineSettings, _ device: Int32) throws -> EngineLink {
        guard let program = Tunnel.helper?.deletingLastPathComponent().appendingPathComponent(name) else {
            throw Failure.helperUnavailable
        }
        // As with the background service: a build without the signature of a developer does not connect.
        guard let requirement = try? CodeRule.launch(CodeRule.engine) else { throw Failure.helperUnavailable }
        return try start(program, settings, device, requirement: requirement)
    }

    /// Starts the program and gives it the settings and the interface. The private key is among the settings, so the system
    /// ends a program that does not meet the requirement before it runs. Only a test has none.
    static func start(_ program: URL, _ settings: EngineSettings, _ device: Int32, requirement: LaunchCodeRequirement?) throws -> EngineLink {
        var ends: [Int32] = [-1, -1]
        guard cv_pair(&ends) == 0 else { throw Failure.helperUnavailable }
        let (channel, theirs) = (ends[0], FileHandle(fileDescriptor: ends[1], closeOnDealloc: true))
        let process = Process()
        process.executableURL = program
        process.arguments = []
        process.launchRequirement = requirement
        process.environment = [:]
        process.currentDirectoryURL = URL(fileURLWithPath: "/", isDirectory: true)
        process.standardInput = theirs
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            // Kept open here, the end of the program would not be noticed.
            try theirs.close()
            let text = try JSONEncoder().encode(settings)
            guard text.withUnsafeBytes({ cv_send_frame(channel, $0.baseAddress, $0.count) }) == 0,
                cv_pass_interface(channel, device) == 0
            else { throw Failure.helperUnavailable }
        } catch {
            close(channel)
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            throw Failure.helperUnavailable
        }
        let (reports, feed) = AsyncStream.makeStream(of: EngineReport.self)
        let source = DispatchSource.makeReadSource(fileDescriptor: channel, queue: .global())
        source.setEventHandler {
            var byte: UInt8 = 0
            let count = recv(channel, &byte, 1, MSG_DONTWAIT)
            if count < 0, errno == EINTR || errno == EAGAIN { return }
            switch count == 1 ? byte : 0 {
            case UInt8(ascii: "U"): feed.yield(.answers)
            case UInt8(ascii: "D"): feed.yield(.silent)
            default:
                feed.finish()
                source.cancel()
            }
        }
        // The program ends when its channel is closed.
        source.setCancelHandler { close(channel) }
        source.resume()
        return EngineLink(reports: reports) {
            feed.finish()
            source.cancel()
            DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(3)) {
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }
    }
}

extension Tunnel {
    /// What an outward connection is made of. A test replaces them.
    struct OutwardParts: Sendable {
        var secret: @Sendable () throws -> Data = { try OutwardKey.secret() }
        /// The IPv4 addresses of a host, or none when they are not known in time.
        var addresses: @Sendable (String) async -> [UInt32] = { await Outward.addresses(of: $0) }
        var start: @Sendable (EngineSettings, Int32) throws -> EngineLink = { try Engine.start($0, $1) }
        var authorize: @Sendable () throws -> Int32 = { try connectHelper() }
        /// The seconds the server has for the first handshake.
        var patience = 20
        var pause: @Sendable (Int) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    }

    /// From the consent of the person to the end. Nothing of the network is changed before the address of the server is
    /// known, and nothing but the end gives it back. `noted` hears of each state.
    static func runOutward(
        _ worker: Worker, _ parts: OutwardParts, noted: @escaping @Sendable (VPNState) -> Void = { _ in }
    ) async -> TunnelEvent {
        do {
            guard let outward = worker.entry.outward, let address = Outward.number(outward.address) else {
                throw Failure.outwardUnreadable
            }
            let secret = try parts.secret()
            guard try worker.change(.connecting, phase: .tunnel) else { throw CancellationError() }
            let (host, port) = worker.entry.server
            let found: [UInt32]
            if let literal = Outward.number(host) { found = [literal] } else {
                found = try await whileActive(worker, seconds: 0) { await parts.addresses(host) }
            }
            // One of them, and not always the same: it can be the one that does not answer.
            guard let server = found.filter({ Outward.number($0.ipv4) != nil }).randomElement() else {
                throw Failure.transportError
            }
            let plan = try TunnelPlan(
                outwardAddress: address, dns: outward.dns.compactMap(Outward.number), mtu: outward.mtu, server: server)
            let applied = try plan.applied(to: nil)
            let channel = try parts.authorize()
            defer { close(channel) }
            // The person can have ended it meanwhile.
            guard try worker.change(.connecting, phase: .tunnel) else { throw CancellationError() }
            let device = try configure(channel, plan: applied)
            let settings = EngineSettings(
                privateKey: secret.base64EncodedString(), publicKey: outward.publicKey, server: "\(server.ipv4):\(port)")
            var transferError: Error?
            var established = false
            do {
                try await hold(worker, parts, noted: noted, began: { established = true }) {
                    try parts.start(settings, device)
                }
            } catch { transferError = error }
            return conclude(
                transferError: transferError, restored: shutdownLink(channel, device: device), established: established)
        } catch { return abandon(setupError: error) }
    }

    /// Runs the engine until the person ends the connection. While the server does not answer, or there is no engine, the
    /// routes stay: traffic waits, and does not leave past the tunnel. So nothing after the first handshake ends it.
    private static func hold(
        _ worker: Worker, _ parts: OutwardParts, noted: @escaping @Sendable (VPNState) -> Void, began: () -> Void,
        start: () throws -> EngineLink
    ) async throws {
        @Sendable func change(_ state: VPNState) throws {
            guard try worker.change(state) else { throw CancellationError() }
            noted(state)
        }
        var link: EngineLink? = try start()
        defer { link?.stop() }
        do {
            let reports = link?.reports
            let answered = try await whileActive(worker, seconds: parts.patience) {
                if let reports { for await report in reports where report == .answers { return true } }
                return false
            }
            guard answered else { throw Failure.helperUnavailable }
        } catch PulseError.timeout { throw Failure.noHandshake }
        try change(.connected)
        began()
        var wait = 2
        while true {
            if let reports = link?.reports {
                let begin = ContinuousClock.now
                try await whileActive(worker, seconds: 0) {
                    for await report in reports { try change(report == .answers ? .connected : .reconnecting) }
                }
                if begin.duration(to: .now) >= .seconds(120) { wait = 2 }
            }
            // The engine has ended, which it never does by itself as long as everything is well.
            link?.stop()
            link = nil
            try change(.reconnecting)
            let seconds = wait
            try await whileActive(worker, seconds: 0) { try await parts.pause(seconds) }
            wait = min(15, wait * 2)
            link = try? start()
        }
    }
}

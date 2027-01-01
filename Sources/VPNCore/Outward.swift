import CryptoKit
import Darwin
import Foundation

/// Why a WireGuard file is not accepted. Never says what was in it: a file can hold a private key.
package enum OutwardFlaw: Error, CaseIterable {
    case size, field, twice, hook, peers, presharedKey, otherKey, address, dns, mtu, publicKey, allowedIPs, server

    package var message: String { "這個 WireGuard 設定檔不能使用，設定沒有變動。" + reason }

    private var reason: String {
        switch self {
        case .size: "檔案超過 65536 個位元組，或不是 UTF-8 的文字。"
        case .field: "有這個版本不認得的欄位或段落。"
        case .twice: "同一個欄位或段落出現兩次。"
        case .hook: "檔案要求在連線時執行指令（PreUp、PostUp、PreDown 或 PostDown）。Che VPN 不執行設定檔裡的指令。"
        case .peers: "要剛好有一個 [Peer]，也就是一台伺服器。"
        case .presharedKey: "檔案用了預先共用的金鑰（PresharedKey），這個版本不支援。"
        case .otherKey: "檔案裡的私鑰不是這台 Mac 的。請用 che-vpn outward key 顯示的公鑰向業者登記，再下載設定檔。"
        case .address: "[Interface] 要有一個 IPv4 的 Address。"
        case .dns: "DNS 要有一到八個 IPv4 位址，而且不能是主機名稱，也不能是伺服器自己的位址。否則查詢會從原本的網路出去。"
        case .mtu: "MTU 要是 576 到 9000 的整數。"
        case .publicKey: "[Peer] 的 PublicKey 不是 WireGuard 的公鑰。"
        case .allowedIPs: "AllowedIPs 要包含 0.0.0.0/0。只涵蓋部分位址的設定檔，其餘流量仍會從原本的網路出去。"
        case .server: "Endpoint 要是主機名稱或 IPv4 位址加上連接埠，而且不能和另一組連線的入口相同。"
        }
    }
}

/// What is kept of a WireGuard file besides the address of the server, which is the address of the connection. Nothing of
/// a private key.
package struct Outward: Codable, Equatable, Sendable {
    package let publicKey: String
    package let address: String
    package let dns: [String]
    package var mtu: Int

    package init(publicKey: String, address: String, dns: [String], mtu: Int) {
        self.publicKey = publicKey
        self.address = address
        self.dns = dns
        self.mtu = mtu
    }

    /// Throws for what the rules of a file refuse: another program can have written the settings.
    package init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        publicKey = try values.decode(String.self, forKey: .publicKey)
        address = try values.decode(String.self, forKey: .address)
        dns = try values.decode([String].self, forKey: .dns)
        mtu = try values.decode(Int.self, forKey: .mtu)
        guard Self.key(publicKey) != nil, Self.number(address) != nil, (1...8).contains(dns.count),
            dns.allSatisfy({ Self.number($0) != nil }), Self.sizes.contains(mtu)
        else { throw VPNError.invalidStorage }
    }

    private static let sizes = 576...9000

    /// The 32 bytes of a key. Nil for anything else, and for the key that is all zero.
    package static func key(_ text: String) -> Data? {
        guard text.utf8.count == 44, let bytes = Data(base64Encoded: text), bytes.count == 32,
            bytes.base64EncodedString() == text, bytes.contains(where: { $0 != 0 })
        else { return nil }
        return bytes
    }

    /// An IPv4 address that a host can have, as a number.
    package static func number(_ text: String) -> UInt32? {
        var bytes = in_addr()
        guard inet_pton(AF_INET, text, &bytes) == 1 else { return nil }
        let value = UInt32(bigEndian: bytes.s_addr)
        return (1...223).contains(value >> 24) && value >> 24 != 127 ? value : nil
    }
    private static func isIPv6(_ text: String) -> Bool {
        var bytes = in6_addr()
        return inet_pton(AF_INET6, text, &bytes) == 1
    }

    /// The addresses of a host, none when they are not known within 10 seconds.
    package static func addresses(of host: String) async -> [UInt32] {
        (await Network.resolve([host], seconds: 10)?[host] ?? []).compactMap(number)
    }

    private static let fields: [String: Set<String>] = [
        "[interface]": ["address", "privatekey", "dns", "mtu", "listenport"],
        "[peer]": ["publickey", "allowedips", "endpoint", "persistentkeepalive"],
    ]

    /// The fields of a WireGuard file, and its sections, each once.
    private static func fields(of text: String) throws -> [String: String] {
        var found: [String: String] = [:]
        var section = ""
        for line in text.split(whereSeparator: \.isNewline) {
            let line = line.prefix { $0 != "#" }.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("[") {
                section = line.lowercased()
                guard fields[section] != nil else { throw OutwardFlaw.field }
                guard found.updateValue("", forKey: section) == nil else {
                    throw section == "[peer]" ? OutwardFlaw.peers : .twice
                }
                continue
            }
            let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { throw OutwardFlaw.field }
            let name = parts[0].trimmingCharacters(in: .whitespaces).lowercased()
            if ["preup", "postup", "predown", "postdown"].contains(name) { throw OutwardFlaw.hook }
            if name == "presharedkey" { throw OutwardFlaw.presharedKey }
            guard fields[section]?.contains(name) == true else { throw OutwardFlaw.field }
            guard found.updateValue(parts[1].trimmingCharacters(in: .whitespaces), forKey: name) == nil else {
                throw OutwardFlaw.twice
            }
        }
        guard found["[peer]"] != nil else { throw OutwardFlaw.peers }
        return found
    }

    /// Reads a WireGuard file. `own` is the public key of this Mac. The server comes as `host:port`.
    static func read(_ data: Data, own: String) throws -> (server: String, settings: Outward) {
        guard data.count <= 65536, let text = String(data: data, encoding: .utf8) else { throw OutwardFlaw.size }
        let found = try fields(of: text)
        func list(_ name: String) -> [String] {
            (found[name] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        // A provider that got only the public key writes some words here.
        if let secret = found["privatekey"].flatMap(key) {
            let pair = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: secret)
            guard pair?.publicKey.rawRepresentation.base64EncodedString() == own else { throw OutwardFlaw.otherKey }
        }
        let addresses = list("address").map { String($0.prefix { $0 != "/" }) }.filter { !isIPv6($0) }
        guard addresses.count == 1, number(addresses[0]) != nil else { throw OutwardFlaw.address }
        let servers = list("dns").filter { !isIPv6($0) }
        guard (1...8).contains(servers.count), servers.allSatisfy({ number($0) != nil }) else { throw OutwardFlaw.dns }
        guard let mtu = Int(found["mtu"] ?? "1420"), sizes.contains(mtu) else { throw OutwardFlaw.mtu }
        guard let publicKey = found["publickey"], key(publicKey) != nil else { throw OutwardFlaw.publicKey }
        guard list("allowedips").contains("0.0.0.0/0") else { throw OutwardFlaw.allowedIPs }
        guard let server = found["endpoint"], server.wholeMatch(of: /[A-Za-z0-9.-]+:[0-9]{1,5}/) != nil else {
            throw OutwardFlaw.server
        }
        // The server is reached past the tunnel. One with a name is looked at again when it connects.
        let host = number(String(server.prefix { $0 != ":" }))
        guard host == nil || !servers.contains(where: { number($0) == host }) else { throw OutwardFlaw.dns }
        return (server, Outward(publicKey: publicKey, address: addresses[0], dns: servers, mtu: mtu))
    }
}

extension Endpoint {
    /// Whether the connection leads out of the network this Mac is in, and not into an institution. Also when what is kept
    /// of its server cannot be read: a version before this one keeps the protocol, and drops the rest.
    package var leadsOutward: Bool { outward != nil || protocolCode == VPNProtocol.wireguard.rawValue }
    /// Why the connection cannot be started with the settings it has. Nil when they can be read.
    package var unreadable: Failure? {
        if leadsOutward { return outward == nil ? .outwardUnreadable : nil }
        return scope?.state == .unreadable ? .scopeUnavailable : nil
    }
    /// For what only makes sense with a sign-in page or a gateway.
    func needsGateway() throws { if leadsOutward { throw VPNError.notApplicable } }
    package var identifier: String { id }
    /// The name or the address of the server, and its port.
    package var server: (host: String, port: Int) { (url.host ?? "", url.port ?? 443) }
}

extension Store {
    /// What the person is told when a file was not accepted.
    package static func explain(_ error: any Error) -> String {
        switch error {
        case let flaw as OutwardFlaw: flaw.message
        case let failure as Failure: failure.message
        case VPNError.busy: "這組連線正在使用中，設定沒有變動。請先中斷連線。"
        case VPNError.invalidArguments: "已達 64 組連線的上限，請先移除不用的連線。"
        default: (error as? VPNError ?? .unavailable).message
        }
    }

    /// Adds the connection of a WireGuard file, or gives a connection to the same server the settings of the file: a
    /// provider can give a new file for it. The flag says whether it is new.
    package func insertOutward(_ data: Data, own: String, name: String = "") throws -> (Endpoint, Bool) {
        let (server, settings) = try Outward.read(data, own: own)
        guard var candidate = try? Endpoint("https://\(server)/") else { throw OutwardFlaw.server }
        candidate.selectedProtocol = .wireguard
        candidate.outward = settings
        return try update { value in
            if let index = value.endpoints.firstIndex(where: { $0.url == candidate.url }) {
                guard value.endpoints[index].leadsOutward else { throw OutwardFlaw.server }
                let state = try snapshot(value)[index].state
                guard state == .disconnected || state == .failed else { throw VPNError.busy }
                // The last failure can be about the settings that are replaced.
                if value.session?.id == value.endpoints[index].id { value.session = nil }
                value.endpoints[index].selectedProtocol = .wireguard
                value.endpoints[index].outward = settings
                return (value.endpoints[index], false)
            }
            if let label = try ProfileName.stored(name) {
                try ProfileName.free(label, in: value.endpoints, except: nil)
                candidate.name = label
            }
            guard value.endpoints.count < 64 else { throw VPNError.invalidArguments }
            value.endpoints.append(candidate)
            return (candidate, true)
        }
    }
}

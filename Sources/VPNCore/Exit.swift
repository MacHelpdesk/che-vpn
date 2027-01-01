import CryptoKit
import Foundation
import SystemConfiguration

/// Which way traffic to public addresses leaves this Mac.
enum Exit: String, Codable, Sendable {
    case outward = "outward_vpn"
    /// Into an outward connection whose server does not answer: nothing leaves.
    case held
    case institution = "institution_vpn"
    case other = "other_vpn"
    case marked = "institution_network"
    case unmarked = "unmarked_network"
    /// Not all of it goes the same way.
    case mixed
    case unknown

    /// Public addresses in every part of the address space. They are only compared with the routes: nothing is sent.
    private static let places = [
        ["1.1.1.1", "8.8.8.8", "104.16.0.1", "151.101.1.1", "193.0.6.139", "208.67.222.222"],
        ["2001:4860:4860::8888", "2606:4700:4700::1111", "2a00:1450:4001::1"],
    ].flatMap { $0 }

    /// `own` is the connection of Che VPN that is in use. `isMarked` says whether the network of an interface is marked,
    /// or nil when that cannot be told.
    static func measure(
        _ surroundings: Surroundings?, own: (outward: Bool, state: VPNState)?, isMarked: (String) -> Bool?
    ) -> Exit {
        guard let surroundings else { return .unknown }
        if let own, own.state != .connected, own.state != .reconnecting { return .unknown }
        let used = Set(places.compactMap(surroundings.interface))
        let tunnels = surroundings.tunnels
        // A tunnel of Che VPN has no service. Which one it is can be told only when there is no other like it.
        let unlisted = tunnels.subtracting(surroundings.services)
        if let own, !used.isDisjoint(with: unlisted) {
            // While an inward connection is made again its routes are taken away and come back.
            guard unlisted.count == 1, own.outward || own.state == .connected else { return .unknown }
        }
        let ways = Set(
            used.map { interface -> Exit in
                if let own, unlisted.contains(interface) {
                    return own.outward ? (own.state == .connected ? .outward : .held) : .institution
                }
                if tunnels.contains(interface) { return .other }
                return isMarked(interface).map { $0 ? .marked : .unmarked } ?? .unknown
            })
        if ways.contains(.unknown) { return .unknown }
        return ways.count > 1 ? .mixed : ways.first ?? .unknown
    }

    var message: String {
        switch self {
        case .outward: "對外的流量經過向外的 VPN 連線。"
        case .held: "向外的 VPN 連線的伺服器沒有回應，對外的流量停在這台 Mac，沒有改走原本的網路。"
        case .institution: "對外的流量經過機構的 VPN，也就是從機構的網路出去。"
        case .other: "對外的流量經過別的 VPN 用戶端。"
        case .marked: "對外的流量直接從這個網路出去，本人標記過這是機構的網路。"
        case .unmarked: "對外的流量直接從這個網路出去，本人沒有把它標記為機構的網路。沒有標記不代表它不是。"
        case .mixed: "對外的流量走不同的路，有一部分不走 VPN，或走另一個網路。"
        case .unknown: "看不出對外的流量從哪裡出去。連線正在建立或結束時也是這樣。"
        }
    }
}

extension Surroundings {
    /// The interface that traffic to an address takes: the route that fits it most closely. Nil when none fits.
    func interface(to address: String) -> String? {
        guard let wanted = Self.bytes(address) else { return nil }
        let fitting = routes.filter { route in
            guard let start = Self.bytes(route.destination), start.count == wanted.count else { return false }
            return zip(start, wanted).enumerated().allSatisfy { index, pair in
                let bits = min(8, max(0, route.prefix - index * 8))
                return bits == 0 || (pair.0 ^ pair.1) >> (8 - bits) == 0
            }
        }
        return fitting.max { $0.prefix < $1.prefix }?.interface
    }

    private static func bytes(_ text: String) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: 16)
        if inet_pton(AF_INET, text, &bytes) == 1 { return Array(bytes.prefix(4)) }
        return inet_pton(AF_INET6, text, &bytes) == 1 ? bytes : nil
    }
}

extension Network {
    /// What macOS knows the network of an interface by, or the one that is used first when no interface is given. Nil
    /// without a network, for a tunnel, and when it cannot be told from others: the address of a router is the same in
    /// many networks, so its hardware address has to be there.
    static func readIdentity(_ interface: String?) -> String? {
        guard let store = SCDynamicStoreCreate(nil, "Che VPN" as CFString, nil, nil) else { return nil }
        var interface = interface
        if interface == nil {
            let first = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any]
            interface = first?["PrimaryInterface"] as? String
        }
        guard let interface, !Surroundings.isTunnel(interface), !interface.hasPrefix("ppp"),
            let found = SCDynamicStoreCopyMultiple(store, nil, ["State:/Network/Service/[^/]+/IPv4"] as CFArray)
                as? [String: [String: Any]]
        else { return nil }
        return identity(in: Array(found.values), interface: interface)
    }

    static func identity(in services: [[String: Any]], interface: String) -> String? {
        let known = Set(
            services.filter { $0["InterfaceName"] as? String == interface }.compactMap { $0["NetworkSignature"] as? String })
        guard known.count == 1, let one = known.first, one.contains("RouterHardwareAddress=") else { return nil }
        return one
    }
}

/// The networks the person marked as those of an institution. Kept apart from the connections: a version that does not
/// know them would drop them with its next write.
private struct Marks: Codable {
    static let limit = 256
    let salt: Data
    var institution: Set<String>

    func digest(_ identity: String) -> String {
        HMAC<SHA256>.authenticationCode(for: Data(identity.utf8), using: SymmetricKey(data: salt))
            .map { String(format: "%02x", $0) }.joined()
    }
    var isValid: Bool {
        salt.count == 32 && institution.count <= Self.limit
            && institution.allSatisfy { $0.wholeMatch(of: /[0-9a-f]{64}/) != nil }
    }
}

extension Store {
    private var marksFile: URL { directory.appendingPathComponent("networks.json") }

    /// Nil when nothing was marked yet.
    private func marks() throws -> Marks? {
        guard let data = try contents(of: marksFile) else { return nil }
        guard let value = try? JSONDecoder().decode(Marks.self, from: data), value.isValid else {
            throw VPNError.invalidStorage
        }
        return value
    }

    /// Whether the person marked the network this Mac is in, or the one of an interface, as one of an institution.
    func isMarked(_ network: Network, interface: String? = nil) throws -> Bool {
        guard let identity = network.identity(interface) else { throw VPNError.noNetwork }
        return try locked { try marks().map { $0.institution.contains($0.digest(identity)) } ?? false }
    }

    /// Marks the network this Mac is in as one of an institution, or takes the mark away.
    func mark(_ network: Network, institution: Bool) throws {
        guard let identity = network.identity(nil) else { throw VPNError.noNetwork }
        try locked {
            let old = try marks()
            var value = old ?? Marks(salt: SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }, institution: [])
            let digest = value.digest(identity)
            guard value.institution.contains(digest) != institution else { return }
            if institution { value.institution.insert(digest) } else { value.institution.remove(digest) }
            guard value.isValid else { throw VPNError.invalidArguments }
            try replace(marksFile, with: JSONEncoder().encode(value))
        }
    }
}

extension API {
    func exit() throws -> Reply {
        func inUse() throws -> Status? {
            try store.snapshot(store.read()).first { $0.state != .disconnected && $0.state != .failed }
        }
        let before = try inUse()
        let surroundings = network.read()
        let way = Exit.measure(surroundings, own: before.map { ($0.direction == .outward, $0.state) }) {
            try? store.isMarked(network, interface: $0)
        }
        // The connection can have changed while the routes were read.
        let after = try inUse()
        let steady = before?.id == after?.id && before?.state == after?.state
        let exit = steady ? way : .unknown
        return Reply("exit", exit.message, after.map { [$0] } ?? [], exit: exit)
    }
}

import Darwin
import Foundation
import SystemConfiguration

/// One route of this computer that is used without naming an interface.
struct Route: Hashable, Sendable {
    /// The first address of what it covers, IPv4 or IPv6, as a text.
    let destination: String
    /// How many bits of it count: 0 for the default route.
    let prefix: Int
    let interface: String
    /// A route for one host by way of a router, that a program added. This is what a VPN client adds for the server
    /// it is connected to, so that the traffic of the tunnel does not go into the tunnel.
    var pinned = false
}

/// The network of this computer at one moment.
struct Surroundings: Equatable, Sendable {
    /// The interfaces of the VPN services the system lists.
    var services: Set<String>
    var routes: Set<Route>

    /// The interfaces of tunnels: those of a listed service, and those without one that carry traffic. The system has
    /// `utun` interfaces of its own; they carry nothing that is not for themselves.
    var tunnels: Set<String> {
        services.union(routes.filter { Self.isTunnel($0.interface) && !Self.isLocal($0.destination) }.map(\.interface))
    }

    /// Whether everything of one kind of address, IPv4 or IPv6, goes into these interfaces. A client replaces the
    /// default route, or covers it with one route for each half. The route of a half wins over the default route.
    func everything(goesInto tunnels: Set<String>) -> Bool {
        [("0.0.0.0", ["0.0.0.0", "128.0.0.0"]), ("::", ["::", "8000::"])].contains { all, halves in
            func ways(_ destination: String, _ prefix: Int) -> [String] {
                routes.filter { $0.destination == destination && $0.prefix == prefix }.map(\.interface)
            }
            return halves.allSatisfy { half in
                let own = ways(half, 1)
                let used = own.isEmpty ? ways(all, 0) : own
                return !used.isEmpty && used.allSatisfy(tunnels.contains)
            }
        }
    }

    static func isTunnel(_ interface: String) -> Bool {
        interface.hasPrefix("utun") || interface.hasPrefix("ipsec")
    }

    /// Link-local and multicast addresses never leave the network an interface is on.
    static func isLocal(_ destination: String) -> Bool {
        if destination.contains(":") {
            return ["fe8", "fe9", "fea", "feb", "ff"].contains { destination.hasPrefix($0) }
        }
        let first = destination.split(separator: ".").first.flatMap { Int($0) } ?? 0
        return destination.hasPrefix("169.254.") || (224...255).contains(first)
    }
}

/// What is read of the network. Nothing here changes anything, or reads a text that follows the language of the system.
struct Network: Sendable {
    /// Nil when it cannot be read. Never to be taken for "no tunnel".
    var read: @Sendable () -> Surroundings?
    /// The IPv4 addresses of these hosts. Nil when they are not all known in time.
    var addresses: @Sendable ([String]) async -> [String: Set<String>]?

    /// What the network of an interface is known by, or of the one that is used first. Nil when it cannot be told.
    var identity: @Sendable (String?) -> String? = { _ in nil }

    static let system = Network(read: readSystem, addresses: { await resolve($0) }, identity: readIdentity)

    private static func readSystem() -> Surroundings? {
        guard let services = readServices(), let routes = readRoutes() else { return nil }
        return Surroundings(services: services, routes: routes)
    }

    private static func readServices() -> Set<String>? {
        guard let store = SCDynamicStoreCreate(nil, "Che VPN" as CFString, nil, nil),
            let found = SCDynamicStoreCopyMultiple(
                store, nil, ["State:/Network/Service/[^/]+/IPv[46]"] as CFArray) as? [String: Any]
        else { return nil }
        return tunnels(in: found) { service in
            let setup = "Setup:/Network/Service/\(service)/Interface" as CFString
            return (SCDynamicStoreCopyValue(store, setup) as? [String: Any])?["SubType"] as? String
        }
    }

    /// The interfaces of the VPN services among what the system lists. `kind` is the kind of a dialled service. Nil
    /// when that is not known: it can be a VPN.
    static func tunnels(in found: [String: Any], kind: (String) -> String?) -> Set<String>? {
        var names = Set<String>()
        for (key, value) in found {
            // The system lists services for tunnels of its own as well. They have only a link-local address.
            guard let value = value as? [String: Any], let name = value["InterfaceName"] as? String,
                let addresses = value["Addresses"] as? [String], !addresses.allSatisfy(Surroundings.isLocal)
            else { continue }
            if Surroundings.isTunnel(name) { names.insert(name) }
            // The same kind of interface serves a dialled internet access and a VPN: the settings say which.
            let parts = key.split(separator: "/")
            if name.hasPrefix("ppp") {
                guard parts.count == 5, let kind = kind(String(parts[3])) else { return nil }
                if ["L2TP", "PPTP"].contains(kind) { names.insert(name) }
            }
        }
        return names
    }

    /// The table of routes of the system. Reading it needs no permission.
    static func readRoutes() -> Set<Route>? {
        var query = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_DUMP, 0]
        // The table can grow between the two calls, and an interface in it can go before its name is asked for.
        for _ in 0..<4 {
            var size = 0
            guard sysctl(&query, 6, nil, &size, nil, 0) == 0 else { return nil }
            size += 16384
            var bytes = [UInt8](repeating: 0, count: size)
            if sysctl(&query, 6, &bytes, &size, nil, 0) == 0 {
                if let routes = parse(bytes.prefix(size)) { return routes }
            } else if errno != ENOMEM {
                return nil
            }
        }
        return nil
    }

    private static func parse(_ table: ArraySlice<UInt8>) -> Set<Route>? {
        var routes = Set<Route>()
        var names: [UInt16: String] = [:]
        var start = table.startIndex
        let head = MemoryLayout<rt_msghdr>.size
        while start < table.endIndex {
            guard table.endIndex - start >= head else { return nil }
            let message = table[start...].withUnsafeBytes { $0.loadUnaligned(as: rt_msghdr.self) }
            let end = start + Int(message.rtm_msglen)
            guard Int(message.rtm_msglen) >= head, end <= table.endIndex else { return nil }
            defer { start = end }
            // A route that is only used when an interface is named, or that refuses, carries no ordinary traffic.
            guard message.rtm_version == UInt8(RTM_VERSION), message.rtm_flags & RTF_UP != 0,
                message.rtm_flags & (RTF_IFSCOPE | RTF_REJECT | RTF_BLACKHOLE) == 0
            else { continue }
            // The addresses follow in a fixed order, each with its own length, padded to four bytes.
            var parts: [Int32: ArraySlice<UInt8>] = [:]
            var next = start + head
            for kind in [RTA_DST, RTA_GATEWAY, RTA_NETMASK] where message.rtm_addrs & kind != 0 {
                guard next < end else { return nil }
                let length = Int(table[next])
                guard next + length <= end else { return nil }
                parts[kind] = table[next..<next + length]
                next += length == 0 ? 4 : (length + 3) & ~3
            }
            guard let target = parts[RTA_DST], target.count >= 2 else { continue }
            let family = Int32(target[target.startIndex + 1])
            let (offset, width) = family == AF_INET ? (4, 4) : (8, 16)
            guard family == AF_INET || family == AF_INET6 else { continue }
            // Both can be cut short after the last byte that is not zero.
            func address(_ part: ArraySlice<UInt8>?) -> [UInt8] {
                let given = Array((part ?? []).dropFirst(offset).prefix(width))
                return given + [UInt8](repeating: 0, count: width - given.count)
            }
            let host = message.rtm_flags & RTF_HOST != 0
            var raw = address(target)
            // The kernel keeps the number of the interface inside a link-local address.
            if family == AF_INET6, raw[0] == 0xfe, raw[1] & 0xc0 == 0x80 { (raw[2], raw[3]) = (0, 0) }
            var text = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            guard inet_ntop(family, raw, &text, socklen_t(text.count)) != nil else { return nil }
            if names[message.rtm_index] == nil {
                var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                // Without its interface a route cannot be left out silently: it can be the one that matters.
                guard if_indextoname(UInt32(message.rtm_index), &name) != nil else { return nil }
                names[message.rtm_index] = String(decoding: name.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
            }
            let added = RTF_HOST | RTF_STATIC | RTF_GATEWAY
            routes.insert(
                Route(
                    destination: String(decoding: text.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self),
                    prefix: host ? width * 8 : address(parts[RTA_NETMASK]).reduce(0) { $0 + $1.nonzeroBitCount },
                    interface: names[message.rtm_index] ?? "", pinned: message.rtm_flags & added == added))
        }
        return routes
    }

    /// Asking for names can take much longer than a caller waits. A late answer is dropped.
    static func resolve(_ hosts: [String], seconds: Int = 5) async -> [String: Set<String>]? {
        await withCheckedContinuation { continuation in
            let answer = Once(continuation)
            DispatchQueue.global().async {
                var all: [String: Set<String>] = [:]
                for host in hosts where !answer.given {
                    var hints = addrinfo()
                    hints.ai_family = AF_INET
                    hints.ai_socktype = SOCK_STREAM
                    var list: UnsafeMutablePointer<addrinfo>?
                    guard getaddrinfo(host, nil, &hints, &list) == 0 else { return answer.give(nil) }
                    defer { freeaddrinfo(list) }
                    var next = list
                    while let item = next {
                        if var address = item.pointee.ai_addr?.withMemoryRebound(
                            to: sockaddr_in.self, capacity: 1, { $0.pointee.sin_addr })
                        {
                            var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                            if inet_ntop(AF_INET, &address, &text, socklen_t(text.count)) != nil {
                                all[host, default: []].insert(
                                    String(decoding: text.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self))
                            }
                        }
                        next = item.pointee.ai_next
                    }
                }
                answer.give(all)
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(seconds)) { answer.give(nil) }
        }
    }
}

private final class Once: @unchecked Sendable {
    typealias Value = [String: Set<String>]
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value?, Never>?
    init(_ continuation: CheckedContinuation<Value?, Never>) { self.continuation = continuation }
    var given: Bool { lock.withLock { continuation == nil } }
    func give(_ value: Value?) {
        let taken = lock.withLock {
            defer { continuation = nil }
            return continuation
        }
        taken?.resume(returning: value)
    }
}

/// The tunnels of other VPN clients.
struct Others: Codable, Equatable, Sendable {
    let present: Bool
    let fullTunnel: Bool
    /// The configured connections whose server another client is connected to. Nil when that is not known: that no
    /// sign of a server was found does not say where a tunnel leads.
    let leadsTo: [String]?

    private enum CodingKeys: String, CodingKey {
        case present
        case fullTunnel = "full_tunnel"
        case leadsTo = "leads_to"
    }

    static let none = Others(present: false, fullTunnel: false, leadsTo: [])

    /// Nil when it cannot be measured. `own` is the state of the connection of Che VPN, when one is in use.
    static func measure(_ network: Network, own: VPNState?, entries: [Endpoint]) async -> Others? {
        guard let before = network.read() else { return nil }
        var tunnels = before.tunnels
        // A tunnel of Che VPN has no service. Which one it is can be told only when there is no other like it.
        let unlisted = tunnels.subtracting(before.services)
        if let own, !unlisted.isEmpty {
            guard own == .connected, unlisted.count == 1 else { return nil }
            tunnels.subtract(unlisted)
        }
        guard !tunnels.isEmpty else { return Others.none }
        let full = before.everything(goesInto: tunnels)
        let servers = Set(before.routes.filter { $0.pinned && !tunnels.contains($0.interface) }.map(\.destination))
        let hosts = Set(entries.compactMap { $0.url.host })
        // Names are asked for only when there is something to compare them with.
        guard !servers.isEmpty, !hosts.isEmpty else { return Others(present: true, fullTunnel: full, leadsTo: nil) }
        let known = await network.addresses(hosts.sorted())
        // The tunnel can have gone or changed while the names were asked for, whether they were found or not.
        guard let after = network.read(), basis(after, tunnels) == basis(before, tunnels) else { return nil }
        guard let known else { return Others(present: true, fullTunnel: full, leadsTo: nil) }
        let found = entries.filter { !(known[$0.url.host ?? ""] ?? []).isDisjoint(with: servers) }.map(\.id)
        return Others(present: true, fullTunnel: full, leadsTo: found.isEmpty ? nil : found)
    }

    /// Routes come and go all the time. What the answer rests on must be the same.
    private static func basis(_ value: Surroundings, _ tunnels: Set<String>) -> [Set<String>] {
        [
            value.services, value.tunnels,
            Set(value.routes.filter { $0.pinned && !tunnels.contains($0.interface) }.map(\.destination)),
            value.everything(goesInto: tunnels) ? ["full"] : [],
        ]
    }
}

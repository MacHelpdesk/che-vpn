import Darwin
import Foundation
import LocalChannel
import SystemConfiguration

protocol LinkBackend: AnyObject {
    func address(_ plan: TunnelPlan) throws
    /// False when another interface holds this prefix. That route stays, and is never ours to remove. Nil when that cannot
    /// be told.
    func add(_ prefix: String) throws -> Bool?
    func remove(_ prefix: String)
    func setDNS(_ plan: TunnelPlan) throws
    func removeDNS()
}

final class NetworkLease {
    private let backend: any LinkBackend
    private var installed = [String]()
    private var hasDNS = false
    private var plan: TunnelPlan?
    init(_ backend: any LinkBackend) { self.backend = backend }

    func install(_ plan: TunnelPlan) throws {
        guard self.plan == nil else { throw PulseError.configuration }
        let prefixes = try plan.allPrefixes()
        try backend.address(plan)
        try apply(plan, prefixes)
        self.plan = plan
    }

    /// Points the routes and the DNS away from the tunnel while there is none that works. The interface keeps its
    /// address until `restore` brings the network back.
    func withdraw() {
        if hasDNS {
            backend.removeDNS()
            hasDNS = false
        }
        for route in installed.reversed() { backend.remove(route) }
        installed.removeAll()
    }

    /// Only other addresses are taken, of this computer and of the gateway: the rest is what the person authorized,
    /// whoever asks.
    func restore(_ next: TunnelPlan) throws {
        guard let plan, installed.isEmpty, !hasDNS, next.differsOnlyInAddresses(from: plan) else {
            throw PulseError.configuration
        }
        let prefixes = try next.allPrefixes()
        if next.address != plan.address { try backend.address(next) }
        self.plan = next
        try apply(next, prefixes)
    }

    private func apply(_ plan: TunnelPlan, _ prefixes: [String]) throws {
        do {
            for prefix in prefixes {
                let isThere = try backend.add(prefix)
                if isThere != false { installed.append(prefix) }
                // What is not led into the tunnel would leave past it, and the person would not know.
                if plan.outward == true, isThere != true { throw PulseError.configuration }
            }
            // Other interfaces hold every address the person asked for: nothing would go through the tunnel, and the
            // connection would still look like one.
            if plan.limited == true, installed.isEmpty { throw PulseError.configuration }
            if !plan.dns.isEmpty {
                try backend.setDNS(plan)
                hasDNS = true
            }
        } catch {
            withdraw()
            throw error
        }
    }

    func clear() {
        withdraw()
        plan = nil
    }

    deinit { clear() }
}

/// `route` ends with success also when the kernel refused, and the kernel deletes a route by its prefix, whatever
/// interface was named. So the table is asked: a route that another program or the Wi-Fi holds is not taken for ours.
enum RouteTable {
    static func isIPv6(_ prefix: String) -> Bool { prefix.contains(":") }
    /// Nil when the table could not be read, or the interface is gone.
    static func has(_ prefix: String, on interface: String) -> Bool? {
        let parts = prefix.split(separator: "/")
        var network = [UInt8](repeating: 0, count: 16)
        guard parts.count == 2, let length = Int32(parts[1]) else { return nil }
        let family = isIPv6(prefix) ? AF_INET6 : AF_INET
        guard inet_pton(family, String(parts[0]), &network) == 1 else { return nil }
        let found = cv_has_route(family, network, length, interface)
        return found < 0 ? nil : found == 1
    }
}

/// The system creates the device name. No shell or remotely supplied executable is used.
private final class MacLink: LinkBackend {
    let name: String
    let fd: Int32
    private var store: SCDynamicStore?
    private let dnsKey = "State:/Network/Service/\(UUID().uuidString)/DNS" as CFString

    init() throws {
        var device = [CChar](repeating: 0, count: 64)
        let fd = cv_open_utun(&device, device.count)
        guard fd >= 0 else { throw PulseError.configuration }
        self.fd = fd
        self.name = device.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }

    deinit { close(fd) }

    private func invoke(_ path: String, _ arguments: [String]) throws {
        let command = Process()
        command.executableURL = URL(fileURLWithPath: path)
        command.arguments = arguments
        command.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C"]
        command.currentDirectoryURL = URL(fileURLWithPath: "/", isDirectory: true)
        command.standardInput = FileHandle.nullDevice
        command.standardOutput = FileHandle.nullDevice
        command.standardError = FileHandle.nullDevice
        try command.run()
        command.waitUntilExit()
        guard command.terminationReason == .exit, command.terminationStatus == 0 else {
            throw PulseError.configuration
        }
    }

    func address(_ plan: TunnelPlan) throws {
        let ip = plan.address.ipv4
        try invoke(
            "/sbin/ifconfig",
            [name, "inet", ip, ip, "netmask", "255.255.255.255", "mtu", String(plan.mtu), "up"])
        guard cv_owns_ipv4(name, plan.address) == 1 else { throw PulseError.configuration }
    }

    private func kind(_ prefix: String) -> String { RouteTable.isIPv6(prefix) ? "-inet6" : "-net" }

    func add(_ prefix: String) throws -> Bool? {
        try invoke("/sbin/route", ["-n", "add", kind(prefix), prefix, "-interface", name])
        return RouteTable.has(prefix, on: name)
    }

    func remove(_ prefix: String) {
        guard RouteTable.has(prefix, on: name) != false else { return }
        try? invoke("/sbin/route", ["-n", "delete", kind(prefix), prefix, "-interface", name])
    }

    func setDNS(_ plan: TunnelPlan) throws {
        guard let db = SCDynamicStoreCreate(nil, "Che VPN" as CFString, nil, nil) else {
            throw PulseError.configuration
        }
        var record: [String: Any] = ["ServerAddresses": plan.dns.map(\.ipv4), "InterfaceName": name]
        if !plan.domains.isEmpty { record["SearchDomains"] = plan.domains }
        if !plan.dnsMatches.isEmpty { record["SupplementalMatchDomains"] = plan.dnsMatches }
        if plan.dnsMatches == [""] {
            record["SupplementalMatchOrders"] = [5]
            record["SearchOrder"] = 5
        }
        guard SCDynamicStoreAddTemporaryValue(db, dnsKey, record as CFDictionary) else {
            throw PulseError.configuration
        }
        store = db
    }

    func removeDNS() {
        if let store { SCDynamicStoreRemoveValue(store, dnsKey) }
        store = nil
    }
}

package enum NetworkControl {
    /// The privileged helper only receives a bounded, typed network configuration.
    /// Closing the control socket revokes this lease even if the UI exits unexpectedly.
    package static func serve(_ channel: Int32) -> Int32 {
        guard getuid() == 0, geteuid() == 0 else { return 64 }
        return serve(channel) {
            let link = try MacLink()
            return (link, link.fd)
        }
    }

    /// `open` makes the interface and gives what stands for it.
    static func serve(_ channel: Int32, open: () throws -> (any LinkBackend, Int32)) -> Int32 {
        var timeout = timeval(tv_sec: 15, tv_usec: 0)
        guard setsockopt(channel, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0
        else { return 1 }
        guard let json = settings(channel) else { return 1 }
        do {
            let plan = try TunnelSettings.read(json)
            let (link, device) = try open()
            let lease = NetworkLease(link)
            defer { lease.clear() }
            try lease.install(plan)
            guard cv_pass_interface(channel, device) == 0 else { throw PulseError.configuration }
            attend(channel, lease: lease)
            return 0
        } catch {
            say(refused, channel)
            return 1
        }
    }

    private static func settings(_ channel: Int32) -> Data? {
        var bytes = [CChar](repeating: 0, count: 32769)
        let n = cv_receive_frame(channel, &bytes, bytes.count)
        return n > 0 ? bytes.withUnsafeBytes { Data($0.prefix(Int(n))) } : nil
    }

    // One byte each way. A request the privileged program carried out is answered with the same byte.
    private static let withdrawal: UInt8 = 87
    /// The settings follow it. It was 82 while none did: a program of that time takes this one for the end, and does
    /// not put the old address back for a new one.
    static let restoration: UInt8 = 65
    private static let refused: UInt8 = 78
    private static let cleared: UInt8 = 68

    /// Serves the sign-in program until it asks for the end, says anything else, or is gone.
    static func attend(_ channel: Int32, lease: NetworkLease) {
        while true {
            var item = pollfd(fd: channel, events: Int16(POLLIN), revents: 0)
            while poll(&item, 1, -1) < 0 && errno == EINTR {}
            var request: UInt8 = 0
            switch recv(channel, &request, 1, 0) == 1 ? request : 0 {
            case withdrawal:
                lease.withdraw()
                say(withdrawal, channel)
            case restoration:
                // Without the settings nobody knows where the next request starts: that is the end, like any other.
                guard let json = settings(channel) else {
                    lease.clear()
                    say(cleared, channel)
                    return
                }
                do {
                    try lease.restore(TunnelSettings.read(json))
                    say(restoration, channel)
                } catch { say(refused, channel) }
            default:
                lease.clear()
                say(cleared, channel)
                return
            }
        }
    }

    private static func say(_ byte: UInt8, _ channel: Int32) {
        var byte = byte
        _ = send(channel, &byte, 1, 0)
    }

    /// How long the privileged program has for the set-up and for every later request. Each route takes a program of the
    /// system, for the one as for the other, so they get the same time.
    package static let patience: Duration = .seconds(60)

    /// Asks the privileged program to point the routes and the DNS away from the tunnel. True once it has.
    package static func withdraw(_ channel: Int32, within limit: Duration = patience) -> Bool {
        ask(withdrawal, channel, within: limit)
    }

    /// Asks the privileged program for the routes and the DNS of these settings, and for their address. It takes them
    /// only when they are the ones it was given, but for that address and the one of the gateway. True once they are there.
    package static func restore(_ channel: Int32, _ plan: AppliedPlan) -> Bool {
        guard let settings = try? JSONEncoder().encode(plan) else { return false }
        return ask(restoration, channel, with: settings)
    }

    private static func ask(
        _ request: UInt8, _ channel: Int32, with settings: Data? = nil, within limit: Duration = patience
    ) -> Bool {
        var byte = request
        guard send(channel, &byte, 1, 0) == 1 else { return false }
        if let settings {
            guard settings.withUnsafeBytes({ cv_send_frame(channel, $0.baseAddress, $0.count) }) == 0 else {
                return false
            }
        }
        return answer(channel, within: limit) == request
    }

    /// Asks for the end. True once the routes and the DNS are gone.
    package static func finish(_ channel: Int32) -> Bool {
        var byte: UInt8 = 120
        guard send(channel, &byte, 1, 0) == 1 else { return false }
        // The answer to a request that took too long can still come first.
        while let last = answer(channel) {
            if last == cleared { return true }
        }
        return false
    }

    /// Nil when nothing came within the time, or the other side is gone.
    private static func answer(_ channel: Int32, within limit: Duration = patience) -> UInt8? {
        let end = ContinuousClock.now + limit
        while true {
            let left = max(.zero, end - .now) / .milliseconds(1)
            var item = pollfd(fd: channel, events: Int16(POLLIN), revents: 0)
            let ready = poll(&item, 1, Int32(left.rounded(.up)))
            if ready < 0 && errno == EINTR { continue }
            var byte: UInt8 = 0
            return ready > 0 && recv(channel, &byte, 1, 0) == 1 ? byte : nil
        }
    }
}

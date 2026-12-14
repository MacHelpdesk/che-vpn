import Darwin
import Foundation
import LocalChannel
import SystemConfiguration

protocol LinkBackend: AnyObject {
    func address(_ plan: TunnelPlan) throws
    func add(_ prefix: String) throws
    func remove(_ prefix: String)
    func setDNS(_ plan: TunnelPlan) throws
    func removeDNS()
}

final class NetworkLease {
    private let backend: any LinkBackend
    private var installed = [String]()
    private var hasDNS = false
    init(_ backend: any LinkBackend) { self.backend = backend }

    func install(_ plan: TunnelPlan) throws {
        guard installed.isEmpty, !hasDNS else { throw PulseError.configuration }
        let prefixes = try plan.routePrefixes()
        do {
            try backend.address(plan)
            for prefix in prefixes {
                try backend.add(prefix)
                installed.append(prefix)
            }
            if !plan.dns.isEmpty {
                try backend.setDNS(plan)
                hasDNS = true
            }
        } catch {
            clear()
            throw error
        }
    }

    func clear() {
        if hasDNS {
            backend.removeDNS()
            hasDNS = false
        }
        for route in installed.reversed() { backend.remove(route) }
        installed.removeAll()
    }

    deinit { clear() }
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

    func add(_ prefix: String) throws {
        try invoke("/sbin/route", ["-n", "add", "-net", prefix, "-interface", name])
    }

    func remove(_ prefix: String) {
        try? invoke("/sbin/route", ["-n", "delete", "-net", prefix, "-interface", name])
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
        var timeout = timeval(tv_sec: 15, tv_usec: 0)
        guard setsockopt(channel, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0
        else { return 1 }
        var bytes = [CChar](repeating: 0, count: 32769)
        let n = cv_receive_frame(channel, &bytes, bytes.count)
        guard n > 0 else { return 1 }
        let json = bytes.withUnsafeBytes { Data($0.prefix(Int(n))) }
        do {
            let plan = try JSONDecoder().decode(TunnelPlan.self, from: json)
            try plan.validate()
            let link = try MacLink()
            let lease = NetworkLease(link)
            defer { lease.clear() }
            try lease.install(plan)
            guard cv_pass_interface(channel, link.fd) == 0 else { throw PulseError.configuration }
            var item = pollfd(fd: channel, events: Int16(POLLIN), revents: 0)
            while poll(&item, 1, -1) < 0 && errno == EINTR {}
            lease.clear()
            var done: UInt8 = 68
            _ = send(channel, &done, 1, 0)
            return 0
        } catch {
            var failed: UInt8 = 78
            _ = send(channel, &failed, 1, 0)
            return 1
        }
    }
}

import Foundation
import Testing

@testable import NativePulse

private final class OutwardLink: LinkBackend {
    var events = [String]()
    /// The prefix another interface holds, or that cannot be looked up.
    var held: (prefix: String, answer: Bool?)?
    func address(_ plan: TunnelPlan) throws { events.append("address \(plan.address.ipv4) mtu \(plan.mtu)") }
    func add(_ prefix: String) throws -> Bool? {
        if let held, held.prefix == prefix { return held.answer }
        events.append("add " + prefix)
        return true
    }
    func remove(_ prefix: String) { events.append("remove " + prefix) }
    func setDNS(_ plan: TunnelPlan) throws {
        events.append("DNS \(plan.dns.map(\.ipv4)) for \(plan.dnsMatches)")
    }
    func removeDNS() { events.append("clear DNS") }
}

private func outward() throws -> TunnelPlan {
    try TunnelPlan(outwardAddress: 0x0a18_001f, dns: [0xc633_6435], mtu: 1420, server: 0xc000_0207)
}

/// How many addresses these prefixes cover, and whether one of them covers an address.
private func cover(_ prefixes: [String], _ address: UInt32) -> Bool {
    prefixes.contains { text in
        let parts = text.split(separator: "/")
        let start = parts[0].split(separator: ".").reduce(UInt32(0)) { $0 << 8 | UInt32($1)! }
        return Int(parts[1]) == 0 || (start ^ address) >> (32 - Int(parts[1])!) == 0
    }
}

// spectra-scenario: outward-connection / The network is set up for an outward connection
// spectra-scenario: outward-connection / The network is set up for an outward connection / the set-up of an outward connection
@Test func anOutwardConnectionTakesAllTraffic() throws {
    let plan = try outward()
    // As it goes through the channel.
    let given = try TunnelSettings.read(JSONEncoder().encode(plan.applied(to: nil)))
    #expect(given == plan)
    let link = OutwardLink()
    let lease = NetworkLease(link)
    try lease.install(given)
    let four = try plan.routePrefixes()
    for address: UInt32 in [0x0100_0000, 0x0808_0808, 0xc000_0206, 0xc000_0208, 0xdfff_ffff, 0x7eff_ffff, 0x8000_0000] {
        #expect(cover(four, address), "\(address.ipv4)")
    }
    for address: UInt32 in [0xc000_0207, 0x7f00_0001, 0xe000_0001, .max] { #expect(!cover(four, address), "\(address.ipv4)") }
    let set = four.map { "add " + $0 } + ["add ::/1", "add 8000::/1"]
    let all = ["address 10.24.0.31 mtu 1420"] + set + [#"DNS ["198.51.100.53"] for [""]"#]
    #expect(link.events == all)
    lease.clear()
    #expect(link.events == all + ["clear DNS"] + set.reversed().map { $0.replacingOccurrences(of: "add", with: "remove") })
    // A connection into an institution gets none of the IPv6 routes, also when it takes all of IPv4.
    var inward = plan
    inward.outward = nil
    let other = OutwardLink()
    let second = NetworkLease(other)
    try second.install(inward)
    #expect(!other.events.contains { $0.contains("::") } && other.events.count { $0.hasPrefix("add ") } == four.count)
    withExtendedLifetime(second) {}
}

// spectra-scenario: outward-connection / A route is held by another interface
// spectra-scenario: outward-connection / A route is held by another interface / routes that must not be missing
@Test func anOutwardConnectionNeedsEveryRoute() throws {
    let plan = try outward()
    for prefix in [try plan.routePrefixes()[0], "::/1", "8000::/1"] {
        for answer in [false, nil] as [Bool?] {
            let link = OutwardLink()
            link.held = (prefix, answer)
            #expect(throws: PulseError.configuration, "\(prefix)") { try NetworkLease(link).install(plan) }
            let added = link.events.filter { $0.hasPrefix("add ") }.map { $0.dropFirst(4) }
            let removed = link.events.filter { $0.hasPrefix("remove ") }.map { $0.dropFirst(7) }
            // One that could not be looked up can be there, so it is taken away as well.
            #expect(removed == (answer == nil ? [prefix[...]] : []) + added.reversed(), "\(prefix)")
            #expect(!link.events.contains { $0.contains("DNS") }, "\(prefix)")
        }
    }
    var inward = plan
    inward.outward = nil
    let link = OutwardLink()
    link.held = (try plan.routePrefixes()[0], false)
    let lease = NetworkLease(link)
    try lease.install(inward)
    #expect(link.events.last?.hasPrefix("DNS") == true)
    withExtendedLifetime(lease) {}
}

/// Settings that would leave a way out are refused before anything is changed.
@Test func outwardSettingsWithAWayOutAreRefused() throws {
    let plan = try outward()
    var part = plan
    part.include = [AddressRange(start: 0, end: 0x7fff_ffff)]
    var hole = plan
    hole.exclude = [AddressRange(start: 0x0808_0808, end: 0x0808_0808)]
    var silent = plan
    silent.dns = []
    var lost = plan
    lost.peer = nil
    // The server is reached past the tunnel, and so would be every question to it.
    var open = plan
    open.dns = [0xc633_6435, 0xc000_0207]
    for wrong in [part, hole, silent, lost, open] { #expect(throws: PulseError.configuration) { try wrong.validate() } }
    #expect(throws: PulseError.configuration) {
        try TunnelPlan(outwardAddress: 0x7f00_0001, dns: [0xc633_6435], mtu: 1420, server: 0xc000_0207)
    }
}

/// The table of this computer: its own IPv6 address is always there, on lo0 only.
@Test func anIPv6RouteIsFoundInTheTable() {
    #expect(RouteTable.has("::1/128", on: "lo0") == true)
    #expect(RouteTable.has("::1/127", on: "lo0") == false)
    #expect(RouteTable.has("::1/128", on: "gif0") == false)
    #expect(RouteTable.has("2001:db8::/32", on: "lo0") == false)
    #expect(RouteTable.has("::1/129", on: "lo0") == nil)
    #expect(RouteTable.has("::1/128", on: "none0") == nil)
}

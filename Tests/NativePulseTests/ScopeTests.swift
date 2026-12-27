import Foundation
import Testing

@testable import NativePulse

private func range(_ first: UInt32, _ last: UInt32) -> AddressRange { AddressRange(start: first, end: last) }

private let host: ClosedRange<UInt32> = 0xc000_020a...0xc000_020a  // 192.0.2.10
private let block: ClosedRange<UInt32> = 0xc633_6400...0xc633_64ff  // 198.51.100.0/24
private let peer: UInt32 = 0xcb00_7101  // 203.0.113.1

private func gateway(_ include: [AddressRange], _ exclude: [AddressRange] = []) -> TunnelPlan {
    var plan = TunnelPlan(address: 0x0a18_001f, mtu: 1400, dns: [0x0a18_0001], domains: ["corp.example"])
    plan.include = include
    plan.exclude = exclude
    plan.peer = peer
    return plan
}

@Test func aScopeOnlyNarrowsWhatTheGatewayGives() throws {
    let lower = range(0xc633_6400, 0xc633_647f)
    let upper = range(0xc633_6480, 0xc633_64ff)
    let whole = range(0xc633_6400, 0xc633_64ff)
    let seven: ClosedRange<UInt32> = 0xc633_6407...0xc633_6407
    let high: ClosedRange<UInt32> = 0xc633_64c8...0xc633_64c8
    // The settings of the gateway, the scope, and the routes (nil: nothing is left).
    let rows: [(TunnelPlan, [ClosedRange<UInt32>], [String]?)] = [
        (gateway([]), [host], ["192.0.2.10/32"]),
        (gateway([]), [host, block], ["192.0.2.10/32", "198.51.100.0/24"]),
        (gateway([lower]), [block], ["198.51.100.0/25"]),
        (gateway([lower]), [block, host], ["198.51.100.0/25"]),
        (gateway([whole], [upper]), [block], ["198.51.100.0/25"]),
        (gateway([]), [block, seven], ["198.51.100.0/24"]),
        (gateway([whole]), [host], nil),
        (gateway([whole], [upper]), [high], nil),
        (gateway([]), [peer...peer], nil),
        (gateway([]), [], nil),
        // The gateway gives the same addresses more than once.
        (gateway([lower, whole, upper]), [block], ["198.51.100.0/24"]),
    ]
    for (given, scope, routes) in rows {
        guard let routes else {
            #expect(throws: PulseError.outsideScope, "\(scope)") { try given.applied(to: scope) }
            continue
        }
        let settings = try given.applied(to: scope)
        let applied = settings.plan
        #expect(try applied.routePrefixes() == routes, "\(scope)")
        #expect(applied.dns.isEmpty && applied.domains.isEmpty)
        #expect(applied.address == given.address && applied.mtu == given.mtu && applied.peer == given.peer)
        // The privileged program gets it as text and checks it again.
        let received = try TunnelSettings.read(JSONEncoder().encode(settings))
        #expect(received == applied)
    }
}

@Test func aGlobalConnectionAppliesWhatTheGatewayGives() throws {
    for given in [gateway([]), gateway([range(0xc633_6400, 0xc633_64ff)])] {
        #expect(try given.applied(to: nil).plan == given)
    }
}

/// Every address of random settings is routed exactly when the gateway and the scope both have it.
@Test func randomSettingsAreNeverWidened() throws {
    var state: UInt64 = 67
    func next(_ bound: UInt32) -> UInt32 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return UInt32(state >> 33) % bound
    }
    let base: UInt32 = 0xc633_6400
    func span() -> (UInt32, UInt32) {
        let first = next(64)
        return (base + first, base + min(63, first + next(16)))
    }
    for round in 0..<400 {
        let include = (0..<next(5)).map { _ in span() }
        let exclude = (0..<next(3)).map { _ in span() }
        let scope = (0...next(4)).map { _ in span() }
        let given = gateway(include.map { range($0.0, $0.1) }, exclude.map { range($0.0, $0.1) })
        let wanted = Set(
            (base..<base + 64).filter { address in
                func isIn(_ list: [(UInt32, UInt32)]) -> Bool { list.contains { ($0.0...$0.1).contains(address) } }
                return (include.isEmpty || isIn(include)) && !isIn(exclude) && isIn(scope)
            })
        // The routes as first and last address. They are compared as ranges: one that is wrong can cover everything.
        var routes = [ClosedRange<UInt32>]()
        do {
            routes = try given.applied(to: scope.map { $0.0...$0.1 }).plan.routePrefixes().map { prefix in
                let parts = prefix.split(separator: "/")
                let first = parts[0].split(separator: ".").reduce(UInt32(0)) { $0 << 8 | UInt32($1)! }
                return first...first + UInt32(truncatingIfNeeded: (UInt64(1) << (32 - UInt64(parts[1])!)) - 1)
            }
        } catch PulseError.outsideScope {}
        #expect(routes.allSatisfy { $0.lowerBound >= base && $0.upperBound < base + 64 }, "round \(round) of seed 67")
        let routed = Set((base..<base + 64).filter { address in routes.contains { $0.contains(address) } })
        #expect(routed == wanted, "round \(round) of seed 67: \(include) \(exclude) \(scope)")
        if routed != wanted { break }
    }
}

private final class ScopedLink: LinkBackend {
    var routes = [String]()
    var servers = 0
    func address(_ plan: TunnelPlan) throws {}
    func add(_ prefix: String) throws -> Bool {
        routes.append(prefix)
        return true
    }
    func remove(_ prefix: String) { routes.removeAll { $0 == prefix } }
    func setDNS(_ plan: TunnelPlan) throws { servers += 1 }
    func removeDNS() {}
}

@Test func aScopeIsTheSameAfterALoss() throws {
    let link = ScopedLink()
    let lease = NetworkLease(link)
    try lease.install(gateway([]).applied(to: [host]).plan)
    #expect(link.routes == ["192.0.2.10/32"])
    lease.withdraw()
    #expect(link.routes.isEmpty)
    try lease.restore()
    #expect(link.routes == ["192.0.2.10/32"])
    #expect(link.servers == 0)
}

/// The privileged program takes 255 ranges. Entries that overlap are the same addresses and not more ranges.
@Test func overlappingEntriesDoNotMultiplyTheRanges() throws {
    let many = (0..<200).map { index -> AddressRange in
        let first = UInt32(0x0a00_0000) + UInt32(index) * 512
        return range(first, first + 255)
    }
    let applied = try gateway(many).applied(to: [0x0a00_0000...0x0aff_ffff, 0x0a00_0000...0x0a7f_ffff]).plan
    #expect(applied.include == many)
}

/// Other interfaces hold some prefixes: `route` ends with success, and the route is not on this interface.
private final class Shared: LinkBackend {
    var held: Set<String>
    var added = [String]()
    init(held: Set<String>) { self.held = held }
    func address(_ plan: TunnelPlan) throws {}
    func add(_ prefix: String) throws -> Bool {
        if held.contains(prefix) { return false }
        added.append(prefix)
        return true
    }
    func remove(_ prefix: String) { added.removeAll { $0 == prefix } }
    func setDNS(_ plan: TunnelPlan) throws {}
    func removeDNS() {}
}

/// The same rows as the lease sees them, with a global connection next to the limited one.
@Test func aLimitedConnectionNeedsARouteOfItsOwn() throws {
    let one = "192.0.2.10/32"
    let two = "198.51.100.0/24"
    let limited = try gateway([]).applied(to: [host, block]).plan
    let whole = try gateway([range(0xc633_6400, 0xc633_64ff)]).applied(to: nil).plan
    // The settings, what is held, and the routes of the tunnel (nil: refused).
    let rows: [(TunnelPlan, Set<String>, [String]?)] = [
        (limited, [two], [one]), (limited, [one, two], nil), (whole, [two], []),
    ]
    for (plan, held, routes) in rows {
        let link = Shared(held: held)
        let lease = NetworkLease(link)
        if let routes {
            try lease.install(plan)
            #expect(link.added == routes)
        } else {
            #expect(throws: PulseError.configuration) { try lease.install(plan) }
        }
        // The same when the network comes back and others have taken the prefixes meanwhile.
        let later = Shared(held: [])
        let kept = NetworkLease(later)
        try kept.install(plan)
        kept.withdraw()
        later.held = held
        if let routes {
            try kept.restore()
            #expect(later.added == routes)
        } else {
            #expect(throws: PulseError.configuration) { try kept.restore() }
            #expect(later.added.isEmpty)
        }
    }
    // The person chose both: a prefix that is free when the network comes back is applied then.
    let link = Shared(held: [two])
    let lease = NetworkLease(link)
    try lease.install(limited)
    #expect(link.added == [one])
    lease.withdraw()
    link.held = []
    try lease.restore()
    #expect(link.added == [one, two])
}

/// Only narrowed settings may have more ranges than a gateway can send, and they always name some.
@Test func theLimitsOfAGlobalConnectionStay() throws {
    let single = (0..<256).map { range(0x0a00_0000 + $0 * 2, 0x0a00_0000 + $0 * 2) }
    try gateway(Array(single.prefix(255))).validate()
    #expect(throws: PulseError.configuration) { try gateway(single).validate() }
    var narrowed = gateway(single)
    narrowed.limited = true
    #expect(throws: PulseError.configuration, "with DNS") { try narrowed.validate() }
    narrowed.dns = []
    narrowed.domains = []
    try narrowed.validate()
    narrowed.include = []
    #expect(throws: PulseError.configuration, "all traffic") { try narrowed.validate() }
}

// spectra-scenario: connection-scope / The tunnel program is given settings
// spectra-scenario: connection-scope / The tunnel program is given settings / forms of the settings
@Test func onlySettingsOfTheSameFormAreApplied() throws {
    let limited = try gateway([]).applied(to: [host])
    let given = try JSONEncoder().encode(limited)
    #expect(try TunnelSettings.read(given) == limited.plan)
    let plan = String(decoding: try JSONEncoder().encode(limited.plan), as: UTF8.self)
    for (settings, why) in [("{\"form\":4,\"plan\":\(plan)}", "another number"), (plan, "the form before")] {
        #expect(throws: (any Error).self, "\(why)") { try TunnelSettings.read(Data(settings.utf8)) }
    }
    // A program that knows the form before does not find settings in what is given now.
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(TunnelPlan.self, from: given) }
}

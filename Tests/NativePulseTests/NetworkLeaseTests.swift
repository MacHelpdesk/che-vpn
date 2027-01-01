import Foundation
import Testing

@testable import NativePulse

private final class LocalLink: LinkBackend {
    var events = [String]()
    var fail: String?
    func action(_ value: String) throws {
        if value == fail { throw PulseError.configuration }
        events.append(value)
    }
    func address(_ plan: TunnelPlan) throws { try action("address " + plan.address.ipv4) }
    func add(_ prefix: String) throws -> Bool? {
        try action("add " + prefix)
        return true
    }
    func remove(_ prefix: String) { events.append("remove " + prefix) }
    func setDNS(_ plan: TunnelPlan) throws { try action("DNS") }
    func removeDNS() { events.append("clear DNS") }
}

@Test func networkCleanupIsOrderedAndIdempotent() throws {
    let fake = LocalLink()
    let lease = NetworkLease(fake)
    let plan = try TunnelPlan.parse(configuration())
    try lease.install(plan)
    #expect(fake.events == ["address 10.24.0.31", "add 10.24.0.0/17", "DNS"])
    lease.clear()
    lease.clear()
    #expect(
        fake.events == ["address 10.24.0.31", "add 10.24.0.0/17", "DNS", "clear DNS", "remove 10.24.0.0/17"])
}

@Test func failedRouteNeverRemovesAnExistingSystemRoute() throws {
    let fake = LocalLink()
    fake.fail = "add 192.0.2.0/24"
    let lease = NetworkLease(fake)
    var plan = try TunnelPlan.parse(configuration())
    plan.include.append(AddressRange(start: 0xc000_0200, end: 0xc000_02ff))
    #expect(throws: PulseError.configuration) { try lease.install(plan) }
    #expect(fake.events == ["address 10.24.0.31", "add 10.24.0.0/17", "remove 10.24.0.0/17"])
}

@Test func dnsFailureRollsBackOnlyTheRoutesThisSessionInstalled() throws {
    let fake = LocalLink()
    fake.fail = "DNS"
    let lease = NetworkLease(fake)
    let plan = try TunnelPlan.parse(configuration())
    #expect(throws: PulseError.configuration) { try lease.install(plan) }
    #expect(fake.events == ["address 10.24.0.31", "add 10.24.0.0/17", "remove 10.24.0.0/17"])
}

@Test func invalidConfigurationNeverTouchesTheHost() throws {
    let fake = LocalLink()
    let lease = NetworkLease(fake)
    var plan = try TunnelPlan.parse(configuration())
    plan.address = 0x7f00_0001
    #expect(throws: PulseError.configuration) { try lease.install(plan) }
    #expect(fake.events.isEmpty)
}

@Test func defaultTunnelDNSResolvesPublicAndSearchDomainsWhileSplitTunnelIsScoped() throws {
    var plan = try TunnelPlan.parse(configuration())
    #expect(plan.dnsMatches == ["corp.example"])
    plan.include = []
    #expect(plan.dnsMatches == [""])
    #expect(plan.domains == ["corp.example"])
    plan.include = [AddressRange(start: 0, end: .max)]
    #expect(plan.dnsMatches == [""])
    plan.include = [AddressRange(start: 0, end: 0x7fff_ffff), AddressRange(start: 0x8000_0000, end: .max)]
    #expect(plan.dnsMatches == [""])
}

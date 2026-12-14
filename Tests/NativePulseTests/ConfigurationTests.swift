import Foundation
import Testing

@testable import NativePulse

func configuration(_ modern: Bool = true) -> Data {
    var fields = Data([
        0, 1, 0, 4, 10, 24, 0, 31, 0, 2, 0, 4, 255, 255, 255, 255, 0, 3, 0, 4, 10, 24, 0, 1,
        0x40, 5, 0, 4, 0, 0, 5, 120, 0x40, 6, 0, 13,
    ])
    fields.append(Data("corp.example\0".utf8))
    var payload = Data(repeating: 0, count: 16)
    payload.put(UInt32(modern ? 0x2e20_f000 : 0x2c20_f000))
    payload.put(UInt32(0))
    payload.put(UInt32(0))
    if modern { payload.append(contentsOf: [46, 0, 0, 8, 3, 0, 0, 0, 44, 0, 0, 8, 3, 0, 0, 0]) }
    payload.append(contentsOf: [
        46, 0, 0, 40, 2, 0, 0, 0,
        7, 0, 0, 16, 0, 0, 255, 255, 10, 24, 0, 0, 10, 24, 255, 255,
        241, 0, 0, 16, 0, 0, 255, 255, 10, 24, 128, 0, 10, 24, 255, 255,
    ])
    payload.put(UInt32(fields.count + 8))
    payload.append(contentsOf: [3, 0, 0, 0])
    payload.append(fields)
    var count = Data()
    count.put(UInt32(payload.count))
    payload.replaceSubrange(24..<28, with: count)
    return payload
}

@Test func parsesCurrentAndLegacyConfigurationWithExclusions() throws {
    for modern in [true, false] {
        let plan = try TunnelPlan.parse(configuration(modern))
        #expect(plan.address == 0x0a18_001f)
        #expect(plan.mask == .max)
        #expect(plan.mtu == 1400)
        #expect(plan.domains == ["corp.example"])
        #expect(plan.dns == [0x0a18_0001])
        #expect(try plan.routePrefixes() == ["10.24.0.0/17"])
    }
}

@Test func incompleteConfigurationDoesNotInstallAnyRoute() {
    let d = configuration()
    for count in 0..<d.count {
        #expect(throws: PulseError.self) { try TunnelPlan.parse(d.prefix(count)) }
    }
    for index in [0, 16, 24, 28, 36, 44, 46, 48, 52, 56, 84, 88] {
        var invalid = d
        invalid[index] ^= 0xff
        #expect(throws: PulseError.self) { try TunnelPlan.parse(invalid) }
    }
}

@Test func routesAreDisjointAndExcludeTransportPeer() throws {
    var plan = TunnelPlan(address: 0x0a00_0001, mtu: 1400)
    plan.include = [
        AddressRange(start: 0x0a00_0000, end: 0x0a00_0007),
        AddressRange(start: 0x0a00_0004, end: 0x0a00_000f),
    ]
    plan.exclude = [AddressRange(start: 0x0a00_0008, end: 0x0a00_000b)]
    plan.peer = 0x0a00_000e
    #expect(try plan.routePrefixes() == ["10.0.0.0/29", "10.0.0.12/31", "10.0.0.15/32"])
    plan.include = [AddressRange(start: 0, end: .max)]
    plan.exclude = []
    plan.peer = 0xc000_0201
    let routes = try plan.routePrefixes()
    #expect(!routes.isEmpty && !routes.contains("0.0.0.0/0"))
    #expect(!routes.contains("192.0.2.1/32"))
}

@Test func refusesDangerousOrIncompleteNetworkSettings() throws {
    var plan = TunnelPlan(address: 0x0a00_0001, mtu: 1400)
    plan.domains = ["bad\nname"]
    #expect(throws: PulseError.configuration) { try plan.validate() }
    plan.domains = []
    plan.mtu = 10
    #expect(throws: PulseError.configuration) { try plan.validate() }
    plan.mtu = 1400
    plan.dns = [0x7f00_0001]
    #expect(throws: PulseError.configuration) { try plan.validate() }
    plan.dns = []
    plan.include = [AddressRange(start: 10, end: 8)]
    #expect(throws: PulseError.configuration) { try plan.validate() }
}

@Test func planRequiresEAPSuccessAndEndOfConfiguration() async throws {
    let packet = Frame(vendor: 0xa4c, type: 1, sequence: 5, payload: configuration()).encoded
    let done = Frame(vendor: 0xa4c, type: 0x8f, sequence: 6, payload: Data(repeating: 0, count: 4)).encoded
    let (session, _) = try await beforeLogin([
        issued + authSuccess + packet.prefix(16), packet.dropFirst(16) + done,
    ])
    await #expect(throws: PulseError.loginRequired) { try await session.receivePlan() }
    try await session.finishAuthentication(browserGrant: loginFixture)
    let plan = try await session.receivePlan()
    #expect(plan.mtu == 1400)
    let (incomplete, _) = try await beforeLogin([issued + authSuccess + packet])
    try await incomplete.finishAuthentication(browserGrant: loginFixture)
    await #expect(throws: PulseError.disconnected) { try await incomplete.receivePlan() }
}

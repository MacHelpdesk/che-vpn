import Testing

@testable import VPNCore

@Test func profilesHaveStableOpaqueIDsWithoutDisclosingTheirLocalKeys() {
    let key = "private-example-only"
    let first = Profile.id(for: key)
    #expect(first == Profile.id(for: key))
    #expect(first != Profile.id(for: "another-example"))
    #expect(!first.contains(key))
    #expect(first.wholeMatch(of: /vpn_[a-f0-9]{16}/) != nil)
}

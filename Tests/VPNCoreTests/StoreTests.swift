import Foundation
import Testing

@testable import VPNCore

func temporaryStore(_ body: (Store) throws -> Void) throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    try body(Store(directory: folder))
}

@Test func entryAllowsCustomHTTPSPathWithoutPuttingSecretsInTheProfile() throws {
    let entry = try Endpoint("https://vpn.example.org:4443/sso/start")
    #expect(entry.url.absoluteString == "https://vpn.example.org:4443/sso/start")
    #expect(entry.origin.absoluteString == "https://vpn.example.org:4443/")
}

@Test func rejectsSecretsAndInvalidURLs() {
    for invalid in [
        "http://vpn.example.org", "https://user:pass@vpn.example.org/a",
        "https://vpn.example.org/login?code=123", "https://vpn.example.org/#access_token",
        "https://vpn.example.org:70000/a", "https://vpn.example.org:0/a", "file:///tmp/a",
        "https://vpn.example.org/\n--script=x", "https://vpn.example.org/%0a",
        "https://-bad.example/a", "https://a..example", "https://vpn.example.org/../admin",
        "https://vpn.example.org//elsewhere", "https://example.org\\@elsewhere",
        "https://vpn.example.org/a;cmd", "https://127.1", "https://0x7f000001",
        "https://vpn.example.org:0443", "https://vpn.example.org:443evil/",
    ] {
        #expect(throws: VPNError.invalidURL) { try Endpoint(invalid) }
    }
}

@Test func privateProfileStoreSurvivesReopenAndDeduplicates() throws {
    try temporaryStore { store in
        let a = try store.add("https://vpn.example.org/SSO")
        let b = try Store(directory: store.directory).add("https://VPN.example.org:443/SSO")
        #expect(a.id == b.id)
        let c = try store.add("https://vpn.example.org/other")
        #expect(c.id != a.id)
        let records = try store.read()
        #expect(records.endpoints.map(\.id) == [a.id, c.id])
        for file in [store.directory]
            + (try FileManager.default.contentsOfDirectory(at: store.directory, includingPropertiesForKeys: nil))
        {
            let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
            let mode = try #require(attributes[.posixPermissions] as? NSNumber)
            #expect(mode.intValue & 0o077 == 0)
        }
        try store.remove(a.id)
        #expect(try store.read().endpoints.map(\.id) == [c.id])
    }
}

@Test func rejectsUnsafeStorageWithoutChangingPermissions() throws {
    try temporaryStore { store in
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: store.directory.path)
        #expect(throws: VPNError.unsafeStorage) { try store.read() }
    }
}

@Test func corruptedStateNeverGetsSilentlyOverwritten() throws {
    try temporaryStore { store in
        _ = try store.add("https://vpn.example.org")
        let file = store.directory.appendingPathComponent("state.json")
        let bad = Data(#"{"endpoints":[{"url":"http://invalid.test"}]}"#.utf8)
        try bad.write(to: file)
        #expect(throws: VPNError.invalidStorage) { try store.add("https://second.example.org") }
        #expect(try Data(contentsOf: file) == bad)
    }
}

@Test func rememberingLoginIsLocalPerProfileAndOptIn() throws {
    try temporaryStore { store in
        let one = try store.add("https://one.example.org").id
        let two = try store.add("https://two.example.org").id
        #expect(try store.read().endpoints.allSatisfy { !$0.rememberLogin })
        try store.remember(one, enabled: true)
        let saved = try Store(directory: store.directory).read()
        #expect(saved.endpoints.map(\.rememberLogin) == [true, false])
        #expect(saved.endpoints.map(\.id) == [one, two])
        #expect(throws: VPNError.busy) { try store.remove(one) }
        _ = try store.request(.connect, id: one)
        #expect(throws: VPNError.busy) { try store.remember(one, enabled: false) }
        _ = try store.request(.disconnect, id: one)
        try store.remember(one, enabled: false)
        #expect(try store.read().endpoints.allSatisfy { !$0.rememberLogin })
    }
}

@Test func firstLoginConsentIsAskedForEachProfileAndIsBoundToOneAttempt() throws {
    try temporaryStore { store in
        let one = try store.add("https://one.example.org")
        let two = try store.add("https://two.example.org")
        #expect(one.askOnFirstLogin && two.askOnFirstLogin)
        let first = try #require(try store.request(.connect, id: one.id).launch)
        do {
            let worker = try store.attach(first)
            try worker.chooseRememberLogin(false)
            #expect(throws: VPNError.busy) { try worker.chooseRememberLogin(true) }
            #expect(try store.read().endpoints.map(\.askOnFirstLogin) == [false, true])
            try worker.change(.disconnected)
        }
        let next = try #require(try store.request(.connect, id: two.id).launch)
        let worker = try store.attach(next)
        try worker.chooseRememberLogin(true)
        #expect(try store.read().endpoints.map(\.askOnFirstLogin) == [false, false])
        #expect(try store.read().endpoints.map(\.rememberLogin) == [false, true])
    }
}

@Test func explicitProtocolIsPerProfileAndCannotBeChangedDuringLogin() throws {
    try temporaryStore { store in
        let first = try store.add("https://one.example.org/login")
        let second = try store.add("https://two.example.org/")
        #expect(first.transport == .auto)
        try store.setProtocol(first.id, to: .pulse)
        try store.remember(first.id, enabled: true)
        let entries = try store.read().endpoints
        #expect(entries.map(\.transport) == [.pulse, .auto])
        #expect(entries.map(\.id) == [first.id, second.id])
        let run = try #require(try store.request(.connect, id: first.id).launch)
        #expect(try store.completeCheck(run, failure: nil))
        let worker = try store.attach(run)
        #expect(worker.entry.transport == .pulse && worker.entry.rememberLogin)
        #expect(throws: VPNError.busy) { try store.setProtocol(first.id, to: .auto) }
        try worker.change(.disconnected)
    }
}

@Test func symlinkedOrAmbiguousConfigurationCannotSelectTheWrongVPN() throws {
    try temporaryStore { store in
        _ = try store.add("https://one.example.org")
        let file = store.directory.appendingPathComponent("state.json")
        let original = store.directory.appendingPathComponent("original.json")
        try FileManager.default.moveItem(at: file, to: original)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: original)
        #expect(throws: VPNError.unsafeStorage) { try store.read() }
    }
    try temporaryStore { store in
        let item = try store.add("https://one.example.org")
        let file = store.directory.appendingPathComponent("state.json")
        let duplicate = try Endpoint(item.url.absoluteString)
        let invalid = Registry(endpoints: [item, duplicate])
        try JSONEncoder().encode(invalid).write(to: file)
        #expect(throws: VPNError.invalidStorage) { try store.read() }
    }
}

@Test func invalidSessionNeverSilentlyMapsToAnotherEntry() throws {
    try temporaryStore { store in
        let item = try store.add("https://one.example.org")
        let file = store.directory.appendingPathComponent("state.json")
        let session = Session(id: "vpn_0000000000000000", run: UUID(), created: Date(), state: .connected)
        try JSONEncoder().encode(Registry(endpoints: [item], session: session)).write(to: file)
        #expect(throws: VPNError.invalidStorage) { try store.read() }
    }
}

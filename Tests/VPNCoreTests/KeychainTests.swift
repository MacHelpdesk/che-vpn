import CryptoKit
import Foundation
import CheMCPKit
import Testing

@testable import VPNCore

private final class KeychainFixture: @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [Int32]
    private var calls: [[String]] = []
    init(_ values: [Int32]) { responses = values }
    func execute(_ args: [String]) throws -> Int32 {
        try lock.withLock {
            calls.append(args)
            guard !responses.isEmpty else { throw VPNError.invalidArguments }
            return responses.removeFirst()
        }
    }
    var arguments: [[String]] { lock.withLock { calls } }
}

@Test func keychainNamesArePerProfileAndBoundToTheLoginSite() throws {
    let uuid = try #require(UUID(uuidString: "0D27FB89-8471-4391-9A1B-400BCF175408"))
    let a = try Endpoint("https://vpn.example.org/department", key: uuid)
    let b = try Endpoint("https://vpn.example.org/other", key: uuid)
    let c = try Endpoint("https://vpn.example.org/department")
    let service = KeychainBroker.service(a)
    #expect(service.hasPrefix("org.psychquant.che-vpn." + a.id + "."))
    #expect(!service.contains("vpn.example.org") && !service.contains("department"))
    #expect(service == KeychainBroker.service(a))
    #expect(service != KeychainBroker.service(b))
    #expect(service != KeychainBroker.service(c))
}

@Test func verificationRequiresBothFieldsAndNeverConflatesDeniedWithMissing() throws {
    let entry = try Endpoint("https://vpn.example.org/login")
    for (values, expected): ([Int32], CredentialState) in [
        ([0, 0], .available), ([1, 1], .missing), ([0, 1], .incomplete), ([1, 0], .incomplete),
        ([2, 0], .incomplete), ([3, 1], .inaccessible), ([1, 3], .inaccessible), ([9, 9], .unavailable),
    ] {
        let runner = KeychainFixture(values)
        let state = KeychainBroker(run: runner.execute).status(entry)
        #expect(state == expected)
        #expect(runner.arguments.count == 2)
        #expect(runner.arguments.allSatisfy { $0.first == "has" && $0.contains("--non-empty") })
    }
}

@Test func enrollmentUsesOnlyInteractivePairAndVerifiesBothWithoutReadingContents() throws {
    let entry = try Endpoint("https://vpn.example.org/login")
    let runner = KeychainFixture([1, 1, 0, 0, 0])
    let state = KeychainBroker(run: runner.execute).save(entry, slot: 2)
    #expect(state == .available)
    try #require(runner.arguments.count == 5)
    let pair = runner.arguments[2]
    #expect(pair.first == "set-pair")
    #expect(pair.contains("username") && pair.contains("password"))
    #expect(pair.contains(KeychainBroker.service(entry)))
    #expect(!pair.contains("--stdin") && !pair.contains("--from-clipboard") && !pair.contains("--daemon"))
    #expect(!pair.contains("--replace") && !pair.joined().contains("vpn.example.org"))
}

@Test func cancellationAndExistingCredentialsAreNeverOverwritten() throws {
    let entry = try Endpoint("https://vpn.example.org/login")
    for (values, expected): ([Int32], CredentialState) in [
        ([0, 0], .available), ([1, 0], .incomplete), ([3, 3], .inaccessible), ([1, 1, 2], .cancelled),
        ([1, 1, 0, 0, 1], .incomplete), ([1, 1, 3], .inaccessible),
    ] {
        let runner = KeychainFixture(values)
        #expect(KeychainBroker(run: runner.execute).save(entry, slot: 1) == expected)
        #expect(runner.arguments.count == values.count)
        #expect(!runner.arguments.contains { $0.contains("unset") })
    }
}

@Test func keychainToolsNeverAcceptCredentialArgumentsOrChangeTheVPN() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = Store(directory: dir)
    let item = try store.add("https://vpn.example.org/signin")
    let run = try #require(try store.request(.connect, id: item.id).launch)
    let worker = try store.attach(run)
    try worker.change(.connected)
    let runner = KeychainFixture([1, 1, 0, 0, 0, 0, 0])
    let api = API(
        store: store, launch: { _ in Issue.record("不能開啟登入") }, keychain: KeychainBroker(run: runner.execute))
    for tool in ["vpn_keychain_status", "vpn_keychain_setup"] {
        for bad in [
            "username", "password", "service", "account", "helper", "token", "credential", "replace", "url",
        ] {
            let result = await api.call(tool, ["profile_id": .string(item.id), bad: "NEVER_ECHO"])
            #expect(result.structuredContent?.objectValue?["code"] == "invalidArguments")
            #expect(!String(decoding: try JSONEncoder().encode(result), as: UTF8.self).contains("NEVER_ECHO"))
        }
    }
    #expect(runner.arguments.isEmpty)
    for tool in ["vpn_keychain_setup", "vpn_keychain_status"] {
        let result = await api.call(tool, ["profile_id": .string(item.id)])
        #expect(result.structuredContent?.objectValue?["code"] == "keychain_available")
        let data = String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
        #expect(!data.contains("example.org") && !data.contains(KeychainBroker.service(item)))
        #expect(try store.status(item.id).state == .connected)
    }
    #expect(runner.arguments.filter { $0.first == "set-pair" }.count == 1)
    #expect(try worker.change(.disconnected))
}

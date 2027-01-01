import CheMCPKit
import CryptoKit
import Foundation
import Testing

@testable import VPNCore

private func scratch() -> (Store, URL) {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-outward-\(UUID().uuidString)")
    return (Store(directory: folder), folder)
}

/// Made-up keys: one byte again and again.
func madeUpKey(_ fill: UInt8) -> (secret: String, open: String) {
    let secret = Data(repeating: fill, count: 32)
    // swiftlint:disable:next force_try
    let pair = try! Curve25519.KeyAgreement.PrivateKey(rawRepresentation: secret)
    return (secret.base64EncodedString(), pair.publicKey.rawRepresentation.base64EncodedString())
}
private let own = madeUpKey(1)
private let server = madeUpKey(2)

/// A file as a provider gives it, with one change.
func wireGuardFile(_ change: (String) -> String = { $0 }) -> Data {
    Data(
        change(
            """
            [Interface]
            Address = 10.24.0.31/32
            PrivateKey = <insert your private key>
            DNS = 198.51.100.53

            [Peer]
            PublicKey = \(server.open)
            AllowedIPs = 0.0.0.0/0
            Endpoint = vpn.example.org:51820

            """
        ).utf8)
}
private func with(_ old: String, _ new: String) -> Data {
    wireGuardFile { text in
        precondition(text.contains(old))
        return text.replacingOccurrences(of: old, with: new)
    }
}

// spectra-scenario: outward-connection / A file is added
// spectra-scenario: outward-connection / A file is added / files that are accepted
@Test func aWireGuardFileIsAdded() throws {
    let plain = Outward(publicKey: server.open, address: "10.24.0.31", dns: ["198.51.100.53"], mtu: 1420)
    var larger = plain
    larger.mtu = 1380
    let rows: [(String, Data, Outward)] = [
        ("as it is", wireGuardFile(), plain),
        ("MTU", with("DNS =", "MTU = 1380\nDNS ="), larger),
        (
            "IPv6",
            wireGuardFile {
                $0.replacingOccurrences(of: "10.24.0.31/32", with: "2001:db8::2/128, 10.24.0.31/32")
                    .replacingOccurrences(of: "= 198.51.100.53", with: "= 198.51.100.53, 2001:db8::53")
                    .replacingOccurrences(of: "= 0.0.0.0/0", with: "= 0.0.0.0/0, ::/0")
            }, plain
        ),
        (
            "letters and comments",
            wireGuardFile {
                "# a file\n" + $0.replacingOccurrences(of: "Address", with: "ADDRESS").replacingOccurrences(of: "[Peer]", with: "[peer] # the server")
                    .replacingOccurrences(of: "\n", with: "\r\n")
            }, plain
        ),
        ("the own key", with("<insert your private key>", own.secret), plain),
    ]
    for (name, data, kept) in rows {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (entry, new) = try store.insertOutward(data, own: own.open, name: "出口")
        #expect(new && entry.outward == kept && entry.leadsOutward && entry.transport == .wireguard, "\(name)")
        #expect(entry.url.absoluteString == "https://vpn.example.org:51820/" && entry.name == "出口", "\(name)")
        let written = try String(contentsOf: folder.appendingPathComponent("state.json"), encoding: .utf8)
        #expect(!written.contains(own.secret.prefix(20)) && !written.contains("insert"), "\(name)")
        #expect(try store.read().endpoints[0].outward == kept, "\(name)")
    }
    // Again, with another DNS server: the same connection.
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let first = try store.insertOutward(wireGuardFile(), own: own.open).0
    let (second, new) = try store.insertOutward(with("198.51.100.53", "198.51.100.54"), own: own.open)
    #expect(!new && second.id == first.id && second.outward?.dns == ["198.51.100.54"])
    #expect(try store.read().endpoints.map { $0.outward?.dns } == [["198.51.100.54"]])
    // Not while it is in use.
    let run = try #require(try store.request(.connect, id: first.id).launch)
    #expect(throws: VPNError.busy) { try store.insertOutward(wireGuardFile(), own: own.open) }
    try store.cancelPending(run)
    // And never in the place of a connection into an institution.
    _ = try store.add("https://gate.example.org:51820/")
    #expect(throws: OutwardFlaw.server) { try store.insertOutward(with("vpn.example.org", "gate.example.org"), own: own.open) }
}

// spectra-scenario: outward-connection / A file is not accepted
// spectra-scenario: outward-connection / A file is not accepted / files that are refused
@Test func aWireGuardFileWithAFlawChangesNothing() throws {
    let peer = "\n[Peer]\nPublicKey = \(madeUpKey(3).open)\nAllowedIPs = 0.0.0.0/0\nEndpoint = other.example.org:51820\n"
    let hooks = ["PostUp", "PreUp", "PostDown", "predown"].map { (with("DNS =", "\($0) = /usr/bin/true\nDNS ="), OutwardFlaw.hook) }
    let rows: [(Data, OutwardFlaw)] = hooks + [
        (wireGuardFile { $0 + peer }, .peers),
        (wireGuardFile { String($0[..<$0.range(of: "[Peer]")!.lowerBound]) }, .peers),
        (wireGuardFile { $0 + "PresharedKey = \(server.open)\n" }, .presharedKey),
        (with("DNS = 198.51.100.53", ""), .dns), (with("198.51.100.53", "2001:db8::53"), .dns),
        (with("198.51.100.53", "198.51.100.53, dns.example.org"), .dns), (with("198.51.100.53", "127.0.0.1"), .dns),
        (wireGuardFile { $0.replacingOccurrences(of: "vpn.example.org", with: "192.0.2.7").replacingOccurrences(of: "198.51.100.53", with: "198.51.100.53, 192.0.2.7") }, .dns),
        (with("= 0.0.0.0/0", "= 198.51.100.0/24"), .allowedIPs), (with("AllowedIPs = 0.0.0.0/0", ""), .allowedIPs),
        (with("vpn.example.org", "[2001:db8::1]"), .server), (with("vpn.example.org:51820", "vpn.example.org"), .server),
        (with("51820", "0"), .server), (with("Endpoint = vpn.example.org:51820", ""), .server),
        (with("vpn.example.org:51820", "vpn.example.org/a:51820"), .server),
        (with(server.open, "AAAA"), .publicKey), (with("PublicKey = \(server.open)", ""), .publicKey),
        (with(server.open, String(repeating: "A", count: 43) + "="), .publicKey),
        (with("<insert your private key>", madeUpKey(4).secret), .otherKey),
        (with("DNS =", "Table = off\nDNS ="), .field), (with("DNS =", "what is this\nDNS ="), .field),
        (wireGuardFile { "Address = 10.24.0.31\n" + $0 }, .field), (wireGuardFile { $0 + "[Other]\n" }, .field),
        (with("DNS =", "Address = 10.24.0.33\nDNS ="), .twice), (wireGuardFile { $0 + "[Interface]\n" }, .twice),
        (with("10.24.0.31/32", "2001:db8::2/128"), .address), (with("10.24.0.31/32", "224.0.0.1"), .address),
        (with("DNS =", "MTU = 100\nDNS ="), .mtu), (with("DNS =", "MTU = x\nDNS ="), .mtu),
        (wireGuardFile { $0 + String(repeating: "#", count: 65536) }, .size), (Data([0xff, 0xfe]), .size), (Data(), .peers),
    ]
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    _ = try store.add("https://gate.example.org/")
    let before = try Data(contentsOf: folder.appendingPathComponent("state.json"))
    for (index, (data, flaw)) in rows.enumerated() {
        #expect(throws: flaw, "row \(index + 1)") { try store.insertOutward(data, own: own.open) }
    }
    #expect(throws: VPNError.invalidName) { try store.insertOutward(wireGuardFile(), own: own.open, name: "a/b") }
    #expect(try Data(contentsOf: folder.appendingPathComponent("state.json")) == before)
    // The message says what is wrong, and repeats nothing of the file.
    for flaw in OutwardFlaw.allCases { #expect(!flaw.message.isEmpty && !flaw.message.contains("example.org")) }
}

private func fields(_ result: CallTool.Result) -> [String: Value] { result.structuredContent?.objectValue ?? [:] }

// spectra-scenario: outward-connection / The connections are listed
// spectra-scenario: outward-connection / The connections are listed / direction in the list
@Test func aListSaysWhichConnectionLeadsOutward() async throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let inward = try store.add("https://gate.example.org/").id
    let outward = try store.insertOutward(wireGuardFile(), own: own.open).0.id
    let result = await API(store: store, launch: { _ in }).call("vpn_list", [:])
    let profiles = fields(result)["profiles"]?.arrayValue?.compactMap(\.objectValue) ?? []
    #expect(profiles.map { $0["id"] } == [.string(inward), .string(outward)])
    #expect(profiles.map { $0["direction"] } == [nil, "outward"])
    #expect(profiles.map { $0["transport"] } == ["auto", "wireguard"])
    for word in ["example", "10.24", "198.51", String(server.open.prefix(12))] {
        #expect(!String(describing: result).contains(word), "\(word)")
    }
}

// spectra-scenario: outward-connection / A tool that needs a sign-in page is used on an outward connection
// spectra-scenario: outward-connection / A tool that needs a sign-in page is used on an outward connection / what does not apply to an outward connection
@Test func whatNeedsASignInPageIsRefusedForAnOutwardConnection() async throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let id = try store.insertOutward(wireGuardFile(), own: own.open).0.id
    let inward = try store.add("https://gate.example.org/").id
    let state = folder.appendingPathComponent("state.json")
    let before = try Data(contentsOf: state)
    let broker = KeychainBroker { _ in
        Issue.record("the keychain was asked")
        return 1
    }
    let api = API(
        store: store, launch: { _ in }, keychain: broker,
        clear: { _, _ in Issue.record("website data was cleared") })
    let one: [String: Value] = ["profile_id": .string(id)]
    let rows: [(String, [String: Value], String, Bool)] = [
        ("vpn_check", one, "not_applicable", false), ("vpn_protocol", one, "protocol", false),
        ("vpn_protocol", ["profile_id": .string(id), "mode": "pulse"], "notApplicable", true),
        ("vpn_preference", one, "notApplicable", true), ("vpn_remember", one, "notApplicable", true),
        ("vpn_forget", one, "notApplicable", true), ("vpn_keychain_status", one, "notApplicable", true),
        ("vpn_keychain_setup", one, "notApplicable", true),
        ("vpn_protocol", ["profile_id": .string(inward), "mode": "wireguard"], "invalidArguments", true),
    ]
    for (tool, arguments, code, failed) in rows {
        let result = await api.call(tool, arguments)
        #expect(fields(result)["code"] == .string(code) && (result.isError == true) == failed, "\(tool): \(result)")
    }
    #expect(fields(await api.call("vpn_protocol", one))["protocol"] == "wireguard")
    #expect(throws: VPNError.notApplicable) { try store.setScope(id, to: ["192.0.2.10"]) }
    #expect(throws: VPNError.notApplicable) { try store.setScope(id, to: nil) }
    #expect(throws: VPNError.notApplicable) { try store.scopeText(id) }
    #expect(try Data(contentsOf: state) == before)
    // What applies goes on as for every connection.
    #expect(fields(await api.call("vpn_rename", ["profile_id": .string(id), "name": "出口"]))["code"] == "renamed")
    #expect(fields(await api.call("vpn_remove", one))["code"] == "removed")
}

/// A start opens no page, and a client is not told to look for one.
@Test func anOutwardConnectionStartsWithoutAPage() async throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let id = try store.insertOutward(wireGuardFile(), own: own.open).0.id
    let api = API(store: store, launch: { _ in }, network: Network(read: { Surroundings(services: [], routes: []) }, addresses: { _ in [:] }))
    let reply = fields(await api.call("vpn_borrow", ["profile_id": .string(id)]))
    #expect(reply["code"] == "borrow_pending" && reply["message"]?.stringValue?.contains("登入") == false)
    let worker = try store.attach(try #require(try store.read().session?.run))
    let status = try store.status(id)
    #expect(status.state == .connecting && status.phase == .tunnel && status.nextAction == .wait)
    try worker.change(.connecting, phase: .systemApproval)
    #expect(try store.status(id).nextAction == .approveNetwork)
    let asked = fields(await api.call("vpn_status", ["profile_id": .string(id)]))["message"]?.stringValue
    #expect(asked?.contains("允許這次連線") == true)
}

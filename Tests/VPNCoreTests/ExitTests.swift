import CheMCPKit
import Foundation
import Testing

@testable import VPNCore

private func way(_ interface: String, _ destination: String = "0.0.0.0", _ prefix: Int = 0) -> Route {
    Route(destination: destination, prefix: prefix, interface: interface)
}
private let plain = way("en0")
private let six = way("en0", "::")
/// What the tunnel program adds for an outward connection: everything but the server, and both halves of IPv6.
private func outward(_ tunnel: String) -> Set<Route> {
    [
        way(tunnel, "0.0.0.0", 1), way(tunnel, "128.0.0.0", 2), way(tunnel, "192.0.0.0", 3), way(tunnel, "::", 1),
        way(tunnel, "8000::", 1), plain, six,
    ]
}
private func network(_ routes: Set<Route>?, services: Set<String> = [], known: String? = "A") -> Network {
    Network(
        read: { routes.map { Surroundings(services: services, routes: $0) } }, addresses: { _ in nil },
        identity: { _ in known })
}
private func fields(_ result: CallTool.Result) -> [String: Value] { result.structuredContent?.objectValue ?? [:] }

// spectra-scenario: outward-connection / The way out is asked for
// spectra-scenario: outward-connection / The way out is asked for / ways out
@Test func theWayOutIsNamedAndNeverGuessed() async throws {
    enum Own { case none, outward, inward }
    let part = way("utun4", "198.51.100.0", 24)
    let full: Set<Route> = [way("utun4", "0.0.0.0", 1), way("utun4", "128.0.0.0", 1), plain]
    // The connection of Che VPN and its state, the network, whether it is marked, and the answer.
    let rows: [(Own, VPNState, Network, Bool, String)] = [
        (.outward, .connected, network(outward("utun4")), true, "outward_vpn"),
        (.outward, .reconnecting, network(outward("utun4")), true, "held"),
        (.inward, .connected, network(full), false, "institution_vpn"),
        (.inward, .connected, network([plain, part]), false, "unmarked_network"),
        (.inward, .connected, network([plain, part]), true, "institution_network"),
        (.inward, .reconnecting, network([plain]), false, "unmarked_network"),
        (.none, .disconnected, network(full, services: ["utun4"]), true, "other_vpn"),
        (.none, .disconnected, network([way("utun4")]), true, "other_vpn"),
        (.none, .disconnected, network([plain, six]), true, "institution_network"),
        (.none, .disconnected, network([plain, six]), false, "unmarked_network"),
        (.none, .disconnected, network(full.union([six]), services: ["utun4"]), false, "mixed"),
        (.inward, .connected, network(full.union([six])), false, "mixed"),
        // An outward connection whose routes are not there carries not everything, whatever its state says.
        (.outward, .connected, network([plain, part]), false, "unmarked_network"),
        (.outward, .connecting, network(outward("utun4")), true, "unknown"),
        (.inward, .disconnecting, network(full), true, "unknown"),
        // Two tunnels without a service: which one is of Che VPN cannot be told.
        (.outward, .connected, network(outward("utun4").union([way("utun5", "203.0.113.0", 24)])), false, "unknown"),
        (.none, .disconnected, network(nil), true, "unknown"),
        (.none, .disconnected, network([]), true, "unknown"),
        (.none, .disconnected, network([way("en0", "192.0.2.0", 24)]), true, "unknown"),
        (.none, .disconnected, network([plain], known: nil), false, "unknown"),
    ]
    for (index, (own, state, network, marked, answer)) in rows.enumerated() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(directory: folder)
        let api = API(store: store, launch: { _ in }, network: network)
        var id: String?
        var worker: Worker?
        if own != .none {
            id = own == .outward ? try store.insertOutward(wireGuardFile(), own: "").0.id : try store.add("https://vpn.example.org/").id
            let run = try #require(try store.request(.connect, id: id!).launch)
            worker = try store.attach(run)
            try worker?.change(state)
        }
        if marked, network.identity(nil) != nil { try store.mark(network, institution: true) }
        let result = await api.call("vpn_exit", [:])
        #expect(fields(result)["exit"] == .string(answer), "row \(index + 1): \(result)")
        #expect(fields(result)["code"] == "exit" && result.isError != true, "row \(index + 1)")
        #expect(fields(result)["profiles"]?.arrayValue?.compactMap { $0.objectValue?["id"] } == (id.map { [.string($0)] } ?? []))
        for word in ["utun", "en0", "192.0.2", "198.51", "example"] {
            #expect(!String(describing: result).contains(word), "row \(index + 1): \(word)")
        }
        _ = worker
    }
}

// spectra-scenario: outward-connection / A network is marked
// spectra-scenario: outward-connection / A network is marked / marking step by step
@Test func aNetworkIsMarkedByThePersonAndRemembered() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(directory: folder)
    let (a, b) = (network([plain], known: "IPv4.Gateway=192.0.2.1"), network([plain], known: "IPv4.Gateway=192.0.2.2"))
    #expect(try store.isMarked(a) == false)
    try store.mark(a, institution: true)
    try store.mark(a, institution: true)
    #expect(try store.isMarked(a) && !store.isMarked(b))
    let file = folder.appendingPathComponent("networks.json")
    #expect(!(try String(contentsOf: file, encoding: .utf8)).contains("192.0.2"))
    #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
    try store.mark(b, institution: false)
    #expect(try store.isMarked(a))
    try store.mark(a, institution: false)
    #expect(try store.isMarked(a) == false)
    #expect(throws: VPNError.noNetwork) { try store.mark(network([], known: nil), institution: true) }
    #expect(throws: VPNError.noNetwork) { try store.isMarked(network([], known: nil)) }
    // Another Mac, or a new file, has another digest for the same network.
    try store.mark(a, institution: true)
    let first = try Data(contentsOf: file)
    try FileManager.default.removeItem(at: file)
    try store.mark(a, institution: true)
    #expect(try Data(contentsOf: file) != first)
    for damaged in ["", "{}", "[]", #"{"salt":"00","institution":["x"]}"#, #"{"salt":7,"institution":[]}"#] {
        try Data(damaged.utf8).write(to: file)
        #expect(throws: VPNError.invalidStorage, "\(damaged)") { try store.isMarked(a) }
        #expect(throws: VPNError.invalidStorage, "\(damaged)") { try store.mark(a, institution: true) }
        #expect(try String(contentsOf: file, encoding: .utf8) == damaged)
    }
}

/// Nothing is said to be without a mark when the marks cannot be read.
@Test func damagedMarksAreNotTakenForNone() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(directory: folder)
    try store.mark(network([plain]), institution: true)
    try Data("x".utf8).write(to: folder.appendingPathComponent("networks.json"))
    let result = await API(store: store, launch: { _ in }, network: network([plain])).call("vpn_exit", [:])
    #expect(fields(result)["exit"] == "unknown")
}

/// The commands use the real network of this Mac, so only what does not depend on it is looked at.
@Test func theTerminalCommandsForTheNetworkTakeOnlyTheirWords() throws {
    let home = try TemporaryHome()
    let program = products.appendingPathComponent("che-vpn")
    for wrong in [["network", "other"], ["network", "institution", "x"], ["exit", "x"]] {
        #expect(try home.run(program, wrong).status == 1, "\(wrong)")
    }
    let way = try home.run(program, ["exit"])
    #expect(way.status == 0 && way.out.contains(#""code":"exit""#), "\(way)")
    let mark = try home.run(program, ["network"])
    #expect(mark.status == 1 || mark.out == "unmarked\n", "\(mark)")
}

/// The longest prefix decides, as in the kernel.
@Test func anAddressGoesWhereTheLongestPrefixLeads() {
    let value = Surroundings(
        services: [], routes: [way("a"), way("b", "192.0.0.0", 3), way("c", "192.0.2.7", 32), way("d", "::"), way("e", "2000::", 3)])
    for (address, interface) in [("8.0.0.1", "a"), ("192.0.2.8", "b"), ("192.0.2.7", "c"), ("fd00::1", "d"), ("2001:db8::1", "e")] {
        #expect(value.interface(to: address) == interface, "\(address)")
    }
    #expect(Surroundings(services: [], routes: [way("a", "192.0.2.0", 24)]).interface(to: "8.0.0.1") == nil)
}

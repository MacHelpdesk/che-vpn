import Foundation
import CheMCPKit
import Testing

@testable import VPNCore

private let server = "192.0.2.10"
private let plain = Route(destination: "0.0.0.0", prefix: 0, interface: "en0")
/// What a client adds for the server it is connected to.
private let pin = Route(destination: server, prefix: 32, interface: "en0", pinned: true)

private func into(_ tunnel: String, _ destination: String = "0.0.0.0", _ prefix: Int = 0) -> Route {
    Route(destination: destination, prefix: prefix, interface: tunnel)
}

private func network(_ services: Set<String>, _ routes: Set<Route>, names: Bool = true) -> Network {
    Network(
        read: { Surroundings(services: services, routes: routes) },
        addresses: { names ? Dictionary(uniqueKeysWithValues: $0.map { ($0, ["192.0.2.9", server]) }) : nil })
}

private let unreadable = Network(read: { nil }, addresses: { _ in nil })

private struct Place {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let store: Store
    let id: String
    init() throws {
        store = Store(directory: folder)
        id = try store.add("https://vpn.example.org/portal").id
    }
    func remove() { try? FileManager.default.removeItem(at: folder) }
}

private func fields(_ result: CallTool.Result) -> [String: Value] { result.structuredContent?.objectValue ?? [:] }

// spectra-scenario: mcp-tools / The surroundings are measured
// spectra-scenario: mcp-tools / The surroundings are measured / measuring other clients
// spec-example: mcp-tools / measuring other clients
@Test func otherClientsAreMeasuredWithoutGuessing() async throws {
    enum Leads { case here, nowhere, unknown }
    struct Row {
        let network: Network, own: VPNState?
        let present: Bool?, full: Bool?
        let leads: Leads
        init(_ network: Network, own: VPNState? = nil, _ present: Bool?, _ full: Bool?, _ leads: Leads) {
            (self.network, self.own, self.present, self.full, self.leads) = (network, own, present, full, leads)
        }
    }
    let halves = [into("utun4", "0.0.0.0", 1), into("utun4", "128.0.0.0", 1)]
    let six = [into("utun4", "::"), plain]
    let part = into("utun4", "198.51.100.0", 24)
    let rows = [
        Row(network([], [plain]), false, false, .nowhere),
        // Interfaces of the system itself: only what never leaves the computer goes there.
        Row(network([], [plain, into("utun0", "fe80::", 64), into("utun1", "ff00::", 8)]), false, false, .nowhere),
        Row(network(["utun4"], [plain, part]), true, false, .unknown),
        Row(network(["utun4"], [plain, part, pin]), true, false, .here),
        Row(network(["utun4"], [into("utun4"), pin]), true, true, .here),
        Row(network(["utun4"], [into("utun4")]), true, true, .unknown),
        // The entry is outside the tunnel, but as a part of a network: that says nothing about the server.
        Row(network(["utun4"], [into("utun4"), into("en0", "192.0.2.0", 24)]), true, true, .unknown),
        Row(network(["utun4"], [into("utun4"), pin], names: false), true, true, .unknown),
        Row(network(["utun4"], Set(halves + [plain])), true, true, .unknown),
        Row(network(["utun4"], Set(halves.dropLast() + [plain])), true, false, .unknown),
        // Both halves go elsewhere, so the default route into the tunnel is not used.
        Row(
            network(
                ["utun4"],
                [
                    into("utun4"), Route(destination: "0.0.0.0", prefix: 1, interface: "en0"),
                    Route(destination: "128.0.0.0", prefix: 1, interface: "en0"),
                ]), true, false, .unknown),
        Row(network(["utun4"], Set(six)), true, true, .unknown),
        Row(network([], [into("utun4")]), true, true, .unknown),
        Row(network(["ppp0"], [into("ppp0")]), true, true, .unknown),
        Row(network([], [into("ppp0")]), false, false, .nowhere),
        Row(network([], [into("utun4")]), own: .connected, false, false, .nowhere),
        Row(network(["utun5"], [into("utun4"), into("utun5", "10.0.0.0", 8)]), own: .connected, true, false, .unknown),
        Row(network([], [into("utun4"), into("utun5", "10.0.0.0", 8)]), own: .connected, nil, nil, .unknown),
        Row(network([], [into("utun4")]), own: .reconnecting, nil, nil, .unknown),
        Row(unreadable, nil, nil, .unknown),
    ]
    for (index, row) in rows.enumerated() {
        let place = try Place()
        defer { place.remove() }
        let api = API(store: place.store, launch: { _ in }, network: row.network)
        var worker: Worker?
        if let state = row.own {
            _ = await api.call("vpn_connect", ["profile_id": .string(place.id)])
            worker = try place.store.attach(try #require(try place.store.read().session?.run))
            try worker?.change(state)
        }
        let result = await api.call("vpn_others", [:])
        let reply = fields(result)
        #expect(reply["code"] == (row.present == nil ? "network_unknown" : "others"), "row \(index + 1)")
        #expect(result.isError == (row.present == nil), "row \(index + 1)")
        let others = reply["others"]?.objectValue ?? [:]
        #expect(others["present"] == row.present.map(Value.bool), "row \(index + 1)")
        #expect(others["full_tunnel"] == row.full.map(Value.bool), "row \(index + 1)")
        let leads: Value? =
            switch row.leads {
            case .here: [.string(place.id)]
            case .nowhere: []
            case .unknown: nil
            }
        #expect(others["leads_to"] == leads, "row \(index + 1)")
        for word in ["utun", "en0", "192.0.2", "198.51", "example"] {
            #expect(!String(describing: reply).contains(word), "row \(index + 1): \(word)")
        }
        withExtendedLifetime(worker) {}
    }
}

// spectra-scenario: mcp-tools / A connection is borrowed beside another client
// spectra-scenario: mcp-tools / A connection is borrowed beside another client / borrowing beside another client
// spec-example: mcp-tools / borrowing beside another client
@Test func aBorrowStartsNothingBesideAnotherFullTunnel() async throws {
    let part = into("utun4", "198.51.100.0", 24)
    let rows: [(Network, String, Bool, Bool)] = [
        (network([], [plain]), "borrow_pending", false, true),
        (network(["utun4"], [plain, part]), "borrow_pending", false, true),
        (network(["utun4"], [plain, part, pin]), "other_client_connected", false, false),
        (network(["utun4"], [into("utun4"), pin]), "other_client_connected", false, false),
        (network(["utun4"], [into("utun4")]), "other_vpn", true, false),
        (unreadable, "network_unknown", true, false),
    ]
    for (index, row) in rows.enumerated() {
        let place = try Place()
        defer { place.remove() }
        let api = API(store: place.store, launch: { _ in }, network: row.0)
        let args: [String: Value] = ["profile_id": .string(place.id)]
        let result = await api.call("vpn_borrow", args)
        #expect(fields(result)["code"] == .string(row.1) && result.isError == row.2, "row \(index + 1)")
        #expect((fields(result)["borrow_id"] != nil) == row.3, "row \(index + 1)")
        #expect((try place.store.read().session != nil) == row.3, "row \(index + 1)")
        // The person asks for the connection: that is not measured, and neither is a borrow of it.
        #expect(fields(await api.call("vpn_connect", args))["code"] == (row.3 ? "in_progress" : "requested"))
        #expect(fields(await api.call("vpn_borrow", args))["code"] == "borrow_pending", "row \(index + 1)")
    }
}

// spectra-scenario: mcp-tools / The command others is run
// spectra-scenario: mcp-tools / The command others is run / terminal use of others
// spec-example: mcp-tools / terminal use of others
@Test func theTerminalCommandOthersOnlyReads() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-others-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: home) }
    try FileManager.default.createDirectory(
        at: home.appendingPathComponent("Library/Application Support"), withIntermediateDirectories: true)
    for arguments in [["others"], ["others", "now"]] {
        let process = Process()
        let output = Pipe()
        process.executableURL = Bundle(for: Anchor.self).bundleURL.deletingLastPathComponent()
            .appendingPathComponent("che-vpn")
        process.arguments = arguments
        process.environment = ["HOME": home.path, "CFFIXED_USER_HOME": home.path, "PATH": "/usr/bin:/bin"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let printed = output.fileHandleForReading.readDataToEndOfFile()
        process.waitForEnd()
        if arguments.count == 1 {
            // What is measured depends on the computer. The reply and the status belong together.
            let reply = try #require(JSONSerialization.jsonObject(with: printed) as? [String: Any])
            let measured = reply["others"] is [String: Any]
            #expect(reply["code"] as? String == (measured ? "others" : "network_unknown"))
            #expect(process.terminationStatus == (measured ? 0 : 1))
        } else {
            #expect(process.terminationStatus == 1 && printed.isEmpty)
        }
    }
}

private final class Anchor {}

/// macOS lists IPv6 services for tunnels of its own, which have only a link-local address.
@Test func onlyServicesWithAnAddressOfANetworkAreTunnels() {
    func service(_ name: String, _ addresses: [String]?) -> [String: Any] {
        var value: [String: Any] = ["InterfaceName": name]
        value["Addresses"] = addresses
        return value
    }
    let found: [String: Any] = [
        "State:/Network/Service/A/IPv4": service("en0", ["192.0.2.20"]),
        "State:/Network/Service/B/IPv6": service("utun0", ["fe80::1"]),
        "State:/Network/Service/C/IPv6": service("utun1", nil),
        "State:/Network/Service/D/IPv4": service("utun4", ["192.0.2.30"]),
        "State:/Network/Service/E/IPv6": service("utun5", ["fe80::2", "2001:db8::1"]),
        "State:/Network/Service/F/IPv4": service("ppp0", ["192.0.2.40"]),
        "State:/Network/Service/G/IPv4": service("ppp1", ["192.0.2.50"]),
    ]
    #expect(Network.tunnels(in: found) { $0 == "F" ? "L2TP" : "PPPoE" } == ["utun4", "utun5", "ppp0"])
    #expect(Network.tunnels(in: found) { $0 == "F" ? "L2TP" : nil } == nil)
}

/// The table of the system can be read: every computer has the route of its loopback interface.
@Test func theRoutesAreReadFromTheSystem() throws {
    let routes = try #require(Network.readRoutes())
    #expect(routes.contains { $0.interface == "lo0" && $0.destination.hasPrefix("127.") })
    #expect(routes.allSatisfy { (0...128).contains($0.prefix) && !$0.interface.isEmpty })
    #expect(Network.system.read() != nil)
}

/// Two connections on one host: a route to that host does not say which of them the other client has.
@Test func aRouteToAHostWithTwoConnectionsNamesNeither() async throws {
    let place = try Place()
    defer { place.remove() }
    _ = try place.store.add("https://vpn.example.org/other")
    let api = API(
        store: place.store, launch: { _ in }, network: network(["utun4"], [into("utun4"), pin]))
    #expect(fields(await api.call("vpn_borrow", ["profile_id": .string(place.id)]))["code"] == "other_vpn")
}

private final class Changing: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Surroundings]
    init(_ values: [Surroundings]) { self.values = values }
    func next() -> Surroundings { lock.withLock { values.count > 1 ? values.removeFirst() : values[0] } }
}

/// The other client disconnects while the name of the entry is asked for.
@Test func aTunnelThatGoesDuringTheMeasurementIsNotReported() async throws {
    let place = try Place()
    defer { place.remove() }
    let up = Surroundings(services: ["utun4"], routes: [into("utun4"), pin])
    let gone = Surroundings(services: [], routes: [plain])
    let other = Surroundings(services: ["utun4"], routes: [into("utun4"), pin, into("en0", "192.0.2.77", 32)])
    for (later, found, code) in [
        (gone, true, "network_unknown"), (gone, false, "network_unknown"), (other, true, "others"),
        (other, false, "others"),
    ] {
        let states = Changing([up, later])
        let network = Network(read: { states.next() }, addresses: { _ in found ? ["vpn.example.org": [server]] : nil })
        let api = API(store: place.store, launch: { _ in }, network: network)
        #expect(fields(await api.call("vpn_others", [:]))["code"] == .string(code))
    }
}

/// While a borrow is measured, the person opens the connection, or the call is cancelled.
@Test func whatHappensDuringTheMeasurementCounts() async throws {
    for (opened, cancelled) in [(true, false), (true, true), (false, true)] {
        let place = try Place()
        defer { place.remove() }
        let store = place.store
        let id = place.id
        let args: [String: Value] = ["profile_id": .string(id)]
        let full = Surroundings(services: ["utun4"], routes: [into("utun4"), pin])
        let network = Network(
            read: { full },
            addresses: { _ in
                if opened { _ = try? store.request(.connect, id: id) }
                if cancelled { withUnsafeCurrentTask { $0?.cancel() } }
                return nil
            })
        let api = API(store: store, launch: { _ in }, network: network)
        let reply = await Task { fields(await api.call("vpn_borrow", args)) }.value
        #expect(reply["code"] == (cancelled ? "cancelled" : "borrow_pending"))
        #expect((reply["borrow_id"] != nil) == !cancelled)
        #expect((try store.read().session?.loan == nil) == cancelled)
    }
}

private final class Count: @unchecked Sendable {
    private let lock = NSLock()
    private var number = 0
    func add() { lock.withLock { number += 1 } }
    var value: Int { lock.withLock { number } }
}

/// A call that is cancelled before anything is started opens no window, whoever asks.
@Test func aCallThatIsAlreadyCancelledOpensNoWindow() async throws {
    for tool in ["vpn_connect", "vpn_borrow"] {
        let place = try Place()
        defer { place.remove() }
        let opened = Count()
        let api = API(store: place.store, launch: { _ in opened.add() }, network: network([], [plain]))
        let args: [String: Value] = ["profile_id": .string(place.id)]
        let reply = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return fields(await api.call(tool, args))
        }.value
        #expect(reply["code"] == "cancelled" && reply["borrow_id"] == nil, "\(tool)")
        #expect(opened.value == 0, "\(tool)")
        #expect(try place.store.read().session?.loan == nil, "\(tool)")
    }
}

// spectra-scenario: mcp-tools / A connection that failed is borrowed
// spectra-scenario: mcp-tools / A connection that failed is borrowed / borrowing after a failed attempt
// spec-example: mcp-tools / borrowing after a failed attempt
@Test func aBorrowAfterAFailedAttemptLooksForAnotherClientFirst() async throws {
    let rows: [(Network, String, Bool)] = [
        (network(["utun4"], [into("utun4"), pin]), "other_client_connected", false),
        (network(["utun4"], [into("utun4")]), "retry_required", true),
        (network([], [plain]), "retry_required", true),
        (unreadable, "retry_required", true),
    ]
    for (index, row) in rows.enumerated() {
        let place = try Place()
        defer { place.remove() }
        let args: [String: Value] = ["profile_id": .string(place.id)]
        // The window cannot be opened: the attempt has failed.
        _ = await API(store: place.store, launch: { _ in throw VPNError.unavailable }).call("vpn_connect", args)
        #expect(try place.store.status(place.id).state == .failed)
        let opened = Count()
        let api = API(store: place.store, launch: { _ in opened.add() }, network: row.0)
        let result = await api.call("vpn_borrow", args)
        #expect(fields(result)["code"] == .string(row.1) && result.isError == row.2, "row \(index + 1)")
        #expect(fields(result)["borrow_id"] == nil && opened.value == 0, "row \(index + 1)")
        #expect(try place.store.status(place.id).state == .failed, "row \(index + 1)")
    }
}

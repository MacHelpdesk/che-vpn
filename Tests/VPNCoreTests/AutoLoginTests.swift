import Foundation
import CheMCPKit
import Testing

@testable import VPNCore

private func scratch() -> (Store, URL) {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-auto-\(UUID().uuidString)")
    return (Store(directory: folder), folder)
}
private func next(_ store: Store, _ id: String) throws -> Worker {
    try store.attach(try #require(try store.request(.connect, id: id).launch))
}
private let site = "https://login.example.org"

/// A login that did not lead to a sign-in pauses it. The person can have it sent once more. When it was not sent after
/// all, the pause is there as before.
@Test func thePersonCanHaveItSentOnceMore() async throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let id = try store.add("https://vpn.example.org/").id
    let (one, two) = ("https://login.example.org", "https://sso.example.org")
    let first = try next(store, id)
    for site in [one, two] { try first.allowAutoLogin(on: site) }
    try first.startAutoLogin(on: one)
    try first.change(.disconnected)
    #expect(try store.status(id).autoLogin == .paused)
    let second = try next(store, id)
    #expect(!second.maySendLogin)
    #expect(throws: VPNError.busy) { try second.startAutoLogin(on: one) }
    #expect(second.isAutoLoginPaused && !first.isAutoLoginPaused)
    try second.allowAutoLogin(on: one)
    #expect(second.isAutoLoginPaused && second.autoLoginSites == [two, one])
    let earlier = try second.startAutoLogin(on: one, confirmed: true)
    #expect(earlier != nil && second.maySendLogin)
    try second.withdrawAutoLogin(to: earlier)
    #expect(second.isAutoLoginPaused)
    try second.startAutoLogin(on: one, confirmed: true)
    try second.change(.disconnected)
    #expect(try store.status(id).autoLogin == .paused)
}

// spectra-scenario: auto-login / The choice is stored / what is read as no choice
@Test func aChoiceThatCannotBeReadIsNoChoice() throws {
    let rows: [(String, Bool)] = [
        (#"{"sites":["https://login.example.org"]}"#, true),
        (#"{"sites":["https://login.example.org:8443"],"unproven":"00000000-0000-0000-0000-000000000000"}"#, true),
        (#"{"sites":[]}"#, false), (#"{"sites":["http://login.example.org"]}"#, false),
        (#"{"sites":["https://login.example.org/path"]}"#, false), (#"{"sites":["https://a@login.example.org"]}"#, false),
        (#"{"sites":["https://a.example","https://b.example","https://c.example","https://d.example","https://e.example"]}"#, false),
        (#""yes""#, false), ("true", false), ("null", false),
    ]
    for (text, on) in rows {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = try store.add("https://vpn.example.org/").id
        let file = store.directory.appendingPathComponent("state.json")
        let old = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        let mark = try #require(old.range(of: #""key""#))
        try Data(old.replacingCharacters(in: mark, with: #""autoLogin":"# + text + #","key""#).utf8).write(to: file)
        #expect((try store.status(id).autoLogin != nil) == on, "\(text)")
    }
}

// spectra-scenario: auto-login / The choice is stored
@Test func onlyTheWindowSwitchesItOnAndClearingSwitchesItOff() async throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let id = try store.add("https://vpn.example.org/").id
    try store.remember(id, enabled: true)
    #expect(try store.autoLoginText(id) == "off")
    let worker = try next(store, id)
    // Not allowed: nothing is sent.
    #expect(throws: VPNError.busy) { try worker.startAutoLogin(on: site) }
    try worker.allowAutoLogin(on: site)
    try worker.allowAutoLogin(on: site)
    #expect(worker.autoLoginSites == [site])
    for text in ["http://login.example.org", "https://login.example.org/x", "login.example.org"] {
        #expect(throws: VPNError.invalidArguments) { try worker.allowAutoLogin(on: text) }
    }
    // The one that was confirmed first makes room.
    for number in 1...AutoLogin.limit { try worker.allowAutoLogin(on: "https://s\(number).example.org") }
    #expect(worker.autoLoginSites == (1...AutoLogin.limit).map { "https://s\($0).example.org" })
    try worker.allowAutoLogin(on: site)
    #expect(worker.autoLoginSites.count == AutoLogin.limit && worker.autoLoginSites.last == site)
    #expect(throws: VPNError.busy) { try worker.startAutoLogin(on: "https://s1.example.org") }
    try worker.startAutoLogin(on: site)
    // After the sign-in the choice cannot be changed by this connection.
    try worker.change(.connecting, phase: .eapConfirm)
    #expect(throws: VPNError.busy) { try worker.startAutoLogin(on: site) }
    try worker.signedIn()
    try worker.change(.disconnected)
    #expect(try store.autoLoginText(id) == "on")
    // The reply says it, and never where.
    let api = API(store: store, launch: { _ in })
    let reply = await api.call("vpn_status", ["profile_id": .string(id)])
    guard case .text(let text, _, _)? = reply.content.first else { throw VPNError.unavailable }
    #expect(text.contains(#""auto_login":"on""#) && !text.contains("login.example.org"))
    try store.stopAutoLogin(id)
    #expect(try store.autoLoginText(id) == "off")
    #expect(!String(decoding: try JSONEncoder().encode(try store.status(id)), as: UTF8.self).contains("auto_login"))
    let again = try next(store, id)
    try again.allowAutoLogin(on: site)
    try again.change(.disconnected)
    try store.remember(id, enabled: false)
    #expect(try store.autoLoginText(id) == "off")
}

// spectra-scenario: auto-login / A connection starts / who has to allow it
@Test func whoAskedIsKeptWithTheConnection() async throws {
    for person in [true, false] {
        for name in ["vpn_connect", "vpn_reconnect", "vpn_borrow"] {
            let (store, folder) = scratch()
            defer { try? FileManager.default.removeItem(at: folder) }
            let id = try store.add("https://vpn.example.org/").id
            let alone = Network(read: { Surroundings(services: [], routes: []) }, addresses: { _ in [:] })
            let api = API(store: store, launch: { _ in }, preflight: { _, _ in }, network: alone, person: person)
            _ = await api.call(name, ["profile_id": .string(id)])
            let session = try #require(try store.read().session, "\(name)")
            #expect((session.byPerson == true) == person, "\(name)")
        }
    }
}

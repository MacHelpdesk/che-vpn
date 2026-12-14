import Foundation
import Testing

@testable import CheVPNLogin
@testable import VPNCore

@MainActor
@Test func administratorPromptIsValidAppleScriptWithoutExecutingIt() throws {
    let compiled = try #require(NSAppleScript(source: Tunnel.authorizationScript))
    var error: NSDictionary?
    #expect(compiled.compileAndReturnError(&error))
    #expect(error == nil)
}

@Test func quittingLoginCannotCancelAnUnrelatedProfile() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(directory: folder)
    let one = try store.add("https://first.example.org/").id
    let two = try store.add("https://second.example.org/").id
    let run = try #require(try store.request(.connect, id: one).launch)
    let worker = try store.attach(run)
    #expect(try store.request(.disconnect, id: two).status.state == .disconnected)
    #expect(try !worker.shouldStop())
    #expect(try store.request(.disconnect, id: one).status.state == .disconnecting)
    #expect(try worker.shouldStop())
    #expect(try !worker.change(.connected))
}

@Test func sessionSeparatesEAPFromWebsiteAndNetworkApproval() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(directory: root)
    let id = try store.add("https://vpn.example.org").id
    let run = try #require(try store.request(.connect, id: id).launch)
    let worker = try store.attach(run)
    try worker.chooseRememberLogin(false)
    try worker.change(.connecting, phase: .eapStart)
    #expect(try store.status(id).phase == .eapStart)
    #expect(try store.status(id).nextAction == .wait)
    try worker.change(.authenticationRequired)
    #expect(try store.status(id).nextAction == .finishLogin)
    try worker.change(.connecting, phase: .eapConfirm)
    #expect(try store.status(id).phase == .eapConfirm)
    #expect(try store.status(id).nextAction == .wait)
    try worker.change(.connecting, phase: .systemApproval)
    #expect(try store.status(id).nextAction == .approveNetwork)
    try worker.change(.connecting, phase: .tunnelSetup)
    #expect(try store.status(id).phase == .tunnelSetup)
    try worker.change(.connected)
    #expect(try store.status(id).state == .connected)
    _ = try store.request(.disconnect, id: id)
    #expect(try worker.shouldStop())
    #expect(try !worker.change(.connected))
    try worker.change(.disconnected)
}

@Test func stopDuringHandshakeCancelsTheNetworkWork() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(directory: root)
    let id = try store.add("https://vpn.example.org").id
    let run = try #require(try store.request(.connect, id: id).launch)
    let worker = try store.attach(run)
    let start = ContinuousClock.now
    let task = Task {
        try await Tunnel.whileActive(worker, seconds: 5) {
            try await Task.sleep(for: .seconds(3))
        }
    }
    _ = try store.request(.disconnect, id: id)
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(start.duration(to: .now) < .seconds(2))
}

import Foundation
import CheMCPKit
import Testing
import os

@testable import VPNCore

private func setup() throws -> (Store, Endpoint) {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let store = Store(directory: dir)
    let entry = try store.add("https://vpn.example.org/PrivateLogin")
    try store.setProtocol(entry.id, to: .pulse)
    return (store, entry)
}

@Test func pulseCannotStartWebLoginBeforeProtocolApproval() throws {
    let (store, entry) = try setup()
    defer { try? FileManager.default.removeItem(at: store.directory) }
    let request = try store.request(.connect, id: entry.id)
    let run = try #require(request.launch)
    #expect(request.status.phase == .checkingPulse)
    #expect(throws: VPNError.busy) { try store.attach(run) }
    #expect(try store.completeCheck(run, failure: nil) != nil)
    #expect(try store.status(entry.id).phase == .openingLogin)
    let worker = try store.attach(run)
    #expect(try store.status(entry.id).phase == .consent)
    try worker.chooseRememberLogin(false)
    #expect(try store.status(entry.id).phase == .webLogin)
    try worker.change(.connecting, phase: .systemApproval)
    #expect(try store.status(entry.id).phase == .systemApproval)
    try worker.change(.connecting, phase: .tunnel)
    #expect(try store.status(entry.id).phase == .tunnel)
    try worker.change(.failed, failure: .sessionRejected)
    #expect(try store.status(entry.id).phase == .tunnel)
}

@Test func failedNegotiationDoesNotLaunchWebKitOrAskForCredentials() async throws {
    let (store, entry) = try setup()
    defer { try? FileManager.default.removeItem(at: store.directory) }
    try store.remember(entry.id, enabled: true)
    let args: [String: Value] = ["profile_id": .string(entry.id)]
    let api = API(
        store: store, launch: { _ in Issue.record("交握失敗不應開啟登入視窗") },
        preflight: { _, _ in throw Failure.pulseNegotiation })
    for name in ["vpn_connect", "vpn_reconnect"] {
        let response = await api.call(name, args)
        #expect(response.isError == true)
        let fields = response.structuredContent?.objectValue
        #expect(fields?["code"] == "failed")
        let status = fields?["profiles"]?.arrayValue?.first?.objectValue
        #expect(status?["state"] == "failed")
        #expect(status?["phase"] == "checking_pulse")
        #expect(status?["failure"] == "pulseNegotiation")
        #expect(status?["next_action"] == "check_compatibility")
        #expect(status?["transport"] == "pulse")
        #expect(try store.read().endpoints.first?.rememberLogin == true)
        let text = String(decoding: try JSONEncoder().encode(response), as: UTF8.self)
        #expect(!text.contains("PrivateLogin") && !text.contains("example.org"))
    }
}

@Test func passingNegotiationStartsExactlyOneLoginAndNeverClaimsATunnel() async throws {
    let (store, entry) = try setup()
    defer { try? FileManager.default.removeItem(at: store.directory) }
    let args: [String: Value] = ["profile_id": .string(entry.id)]
    let api = API(
        store: store,
        launch: { run in
            guard try store.status(entry.id).phase == .openingLogin else { throw VPNError.unavailable }
            #expect(try store.read().session?.run == run)
        },
        preflight: { target, cancelled in
            #expect(target.id == entry.id)
            #expect(target.transport == .pulse)
            #expect(!cancelled())
            #expect(try store.status(entry.id).phase == .checkingPulse)
            let duplicate = try store.request(.reconnect, id: entry.id)
            #expect(duplicate.launch == nil)
        })
    let response = await api.call("vpn_connect", args)
    #expect(response.structuredContent?.objectValue?["code"] == "requested")
    #expect(try store.status(entry.id).state == .connecting)
    #expect(try store.status(entry.id).phase == .openingLogin)
}

@Test func disconnectDuringCheckCannotOpenOrDamageALaterSession() async throws {
    let (store, entry) = try setup()
    defer { try? FileManager.default.removeItem(at: store.directory) }
    let api = API(
        store: store, launch: { _ in Issue.record("已取消的交握不該開啟視窗") },
        preflight: { _, cancelled in
            _ = try store.request(.disconnect, id: entry.id)
            #expect(cancelled())
            let next = try store.request(.connect, id: entry.id)
            #expect(next.launch != nil)
            throw Failure.timeout
        })
    let reply = await api.call("vpn_connect", ["profile_id": .string(entry.id)])
    #expect(reply.structuredContent?.objectValue?["code"] == "cancelled")
    #expect(try store.status(entry.id).phase == .checkingPulse)
    #expect(try store.status(entry.id).failure == nil)
}

@Test func invalidOrUnexpectedErrorsStopSafely() async throws {
    let (store, entry) = try setup()
    defer { try? FileManager.default.removeItem(at: store.directory) }
    let api = API(
        store: store, launch: { _ in Issue.record("檢查失敗不應開啟視窗") },
        preflight: { _, _ in throw NSError(domain: "SECRET", code: 5) })
    let reply = await api.call("vpn_connect", ["profile_id": .string(entry.id)])
    #expect(reply.isError == true)
    #expect(try store.status(entry.id).phase == .checkingPulse)
    #expect(try store.status(entry.id).failure == .helperUnavailable)
    #expect(!String(decoding: try JSONEncoder().encode(reply), as: UTF8.self).contains("SECRET"))
}

@Test func changingProtocolDropsOnlyAStaleFailureForThatProfile() throws {
    try temporaryStore { store in
        let entry = try store.add("https://vpn.example.org/one")
        let other = try store.add("https://other.example.org/two")
        try store.remember(entry.id, enabled: true)
        try store.setProtocol(entry.id, to: .pulse)
        let run = try #require(try store.request(.connect, id: entry.id).launch)
        _ = try store.completeCheck(run, failure: .pulseNegotiation)
        try store.setProtocol(other.id, to: .pulse)
        try store.setProtocol(entry.id, to: .pulse)
        #expect(try store.status(entry.id).failure == .pulseNegotiation)
        try store.setProtocol(entry.id, to: .auto)
        let updated = try store.status(entry.id)
        #expect(updated.state == .disconnected)
        #expect(updated.transport == .auto)
        #expect(updated.failure == nil)
        #expect(try store.read().endpoints.first?.rememberLogin == true)
    }
}

@Test func lateSuccessfulCheckNeverBypassesTheDeadline() throws {
    try temporaryStore { store in
        let id = try store.add("https://vpn.example.org/one").id
        try store.setProtocol(id, to: .pulse)
        let start = Date()
        let run = try #require(try store.request(.connect, id: id, now: start).launch)
        _ = try store.completeCheck(run, failure: nil, now: start.addingTimeInterval(35))
        #expect(try store.status(id).failure == .timeout)
        #expect(throws: VPNError.busy) { try store.attach(run) }
        #expect(try store.completeCheck(run, failure: nil) == nil)
    }
}

@Test func legacySettingsLoadWithoutGuessingWhetherLoginHappened() throws {
    try temporaryStore { store in
        let item = try store.add("https://vpn.example.org/legacy")
        try store.remember(item.id, enabled: true)
        try store.setProtocol(item.id, to: .pulse)
        let registry = try store.read()
        let old = Registry(
            endpoints: registry.endpoints,
            session: Session(
                id: item.id, run: UUID(), created: .now,
                attached: true, state: .failed, failure: .pulseNegotiation))
        let file = store.directory.appendingPathComponent("state.json")
        try JSONEncoder().encode(old).write(to: file)
        let result = try Store(directory: store.directory).status(item.id)
        #expect(result.failure == .pulseNegotiation)
        #expect(result.phase == .unknown)
        #expect(result.nextAction == .checkCompatibility)
        #expect(try store.read().endpoints.first?.rememberLogin == true)
    }
}

@Test func cancelTaskStopsTheCheckAndLeavesNoLaunchReservation() async throws {
    let (store, entry) = try setup()
    defer { try? FileManager.default.removeItem(at: store.directory) }
    let api = API(
        store: store, launch: { _ in Issue.record("已取消的工作不應開啟登入視窗") },
        preflight: { _, _ in throw CancellationError() })
    let response = await api.call("vpn_connect", ["profile_id": .string(entry.id)])
    #expect(response.structuredContent?.objectValue?["code"] == "cancelled")
    #expect(try store.status(entry.id).state == .disconnected)
    #expect(try store.status(entry.id).phase == .idle)
    #expect(try store.request(.connect, id: entry.id).launch != nil)
}

// spectra-scenario: connection-scope / A connection of each protocol is asked for
// spectra-scenario: connection-scope / A connection of each protocol is asked for / an unreadable scope by protocol
@Test func aScopeThatCannotBeReadIsReportedBeforeTheGatewayIsAsked() async throws {
    for (mode, scope, asked, code) in [
        (.pulse, Scope(stored: .array([])), 0, "scopeUnavailable"),
        (.pulse, try Scope(["192.0.2.10"]), 1, "pulseNegotiation"),
        (.pulse, nil, 1, "pulseNegotiation"),
        (.auto, Scope(stored: .array([])), 0, "scopeUnavailable"),
    ] as [(VPNProtocol, Scope?, Int, String)] {
        let (store, entry) = try setup()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        try store.setProtocol(entry.id, to: mode)
        try store.update { $0.endpoints[0].scope = scope }
        let checks = OSAllocatedUnfairLock(initialState: 0)
        let api = API(
            store: store, launch: { _ in Issue.record("不應開啟登入視窗") },
            preflight: { _, _ in
                checks.withLock { $0 += 1 }
                throw Failure.pulseNegotiation
            })
        let reply = await api.call("vpn_connect", ["profile_id": .string(entry.id)])
        let status = reply.structuredContent?.objectValue?["profiles"]?.arrayValue?.first?.objectValue
        #expect(reply.isError == true && status?["failure"] == .string(code))
        #expect(checks.withLock { $0 } == asked)
        // The next request is not kept waiting by the one that failed.
        #expect(try store.status(entry.id).state == .failed)
    }
}

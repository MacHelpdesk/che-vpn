import Foundation
import CheMCPKit
import Testing

@testable import VPNCore

@Test func checkOnlyDoesNotCreateASessionOrOpenTheLoginWindow() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = Store(directory: dir)
    let id = try store.add("https://vpn.example.org/private-login").id
    try store.setProtocol(id, to: .pulse)
    let args: [String: Value] = ["profile_id": .string(id)]
    let api = API(
        store: store, launch: { _ in Issue.record("單次檢查不應開啟登入視窗") },
        preflight: { entry, cancelled in
            #expect(!cancelled() && entry.id == id)
            #expect(throws: VPNError.busy) { try store.request(.connect, id: id) }
        })
    let answer = await api.call("vpn_check", args)
    #expect(answer.structuredContent?.objectValue?["code"] == "pulse_check_passed")
    #expect(answer.isError == false)
    #expect(try store.read().session == nil)
    #expect(try store.read().endpoints.first?.askOnFirstLogin == true)
    #expect(try store.status(id).state == .disconnected)
    #expect(try store.request(.connect, id: id).launch != nil)
}

@Test func checkingDoesNotOverrideAFailedConnectionOrLeakAnyEndpoint() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = Store(directory: dir)
    let id = try store.add("https://vpn.example.org/private-login").id
    try store.setProtocol(id, to: .pulse)
    let run = try #require(try store.request(.connect, id: id).launch)
    _ = try store.completeCheck(run, failure: .httpForbidden)
    let api = API(
        store: store, launch: { _ in Issue.record("檢查失敗不應開啟視窗") },
        preflight: { _, _ in throw Failure.pulseNegotiation })
    let response = await api.call("vpn_check", ["profile_id": .string(id)])
    let fields = response.structuredContent?.objectValue
    #expect(fields?["code"] == "pulse_check_failed")
    #expect(fields?["check"]?.objectValue?["failure"] == "pulseNegotiation")
    #expect(fields?["check"]?.objectValue?["next_action"] == "check_compatibility")
    #expect(try store.status(id).failure == .httpForbidden)
    let text = String(decoding: try JSONEncoder().encode(response), as: UTF8.self)
    #expect(!text.contains("example.org") && !text.contains("private-login"))
}

@Test func automaticAndActiveProfilesAreNeverProbed() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = Store(directory: dir)
    let id = try store.add("https://vpn.example.org").id
    let api = API(
        store: store, launch: { _ in Issue.record("不得啟動登入") },
        preflight: { _, _ in Issue.record("不得送出連線要求") })
    let args: [String: Value] = ["profile_id": .string(id)]
    let auto = await api.call("vpn_check", args)
    #expect(auto.structuredContent?.objectValue?["code"] == "not_applicable")
    try store.setProtocol(id, to: .pulse)
    _ = try store.request(.connect, id: id)
    let active = await api.call("vpn_check", args)
    #expect(active.structuredContent?.objectValue?["code"] == "busy")
    for extra in ["url", "endpoint", "password", "protocol", "host", "force"] {
        let rejected = await api.call("vpn_check", ["profile_id": .string(id), extra: "NO_ECHO"])
        #expect(rejected.structuredContent?.objectValue?["code"] == "invalidArguments")
        #expect(!String(decoding: try JSONEncoder().encode(rejected), as: UTF8.self).contains("NO_ECHO"))
    }
}

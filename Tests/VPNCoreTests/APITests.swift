import Foundation
import CheMCPKit
import Testing

@testable import VPNCore

@Test func onlyKnownProfilesAndAllowlistedArgumentsAreAccepted() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = Store(directory: dir)
    let item = try store.add("https://vpn.example.org/SENSITIVE")
    let api = API(store: store, launch: { _ in Issue.record("拒絕的要求不該開啟登入視窗") })
    let id = Value.string(item.id)
    for (tool, args): (String, [String: Value]) in [
        ("vpn_connect", [:]), ("vpn_connect", ["profile_id": .int(1)]),
        ("vpn_connect", ["profile_id": "vpn_0000000000000000"]),
        ("vpn_connect", ["profile_id": id, "password": "DO_NOT_ECHO"]),
        ("vpn_connect", ["profile_id": id, "endpoint": "https://other.invalid"]),
        ("vpn_list", ["anything": .bool(true)]), ("vpn_status", ["profile_id": "1"]),
        ("vpn_wait", ["profile_id": id, "timeout_seconds": .int(0)]),
        ("vpn_wait", ["profile_id": id, "timeout_seconds": .int(60)]),
        ("vpn_wait", ["profile_id": id, "timeout_seconds": .string("1")]),
        ("vpn_wait", ["profile_id": id, "target": .string("other")]),
        ("vpn_execute", ["script": "DO_NOT_ECHO"]),
    ] {
        let result = await api.call(tool, args)
        #expect(result.isError == true)
        #expect(!String(decoding: try JSONEncoder().encode(result), as: UTF8.self).contains("DO_NOT_ECHO"))
    }
    #expect(try store.status(item.id).state == .disconnected)
}

@Test func mcpResponseNeverContainsTheLoginURLAndDoesNotClaimPrematureSuccess() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = Store(directory: dir)
    let item = try store.add("https://vpn.example.org/SENSITIVE")
    let api = API(store: store, launch: { _ in })
    let args: [String: Value] = ["profile_id": .string(item.id)]
    let list = await api.call("vpn_list", [:])
    let started = await api.call("vpn_connect", args)
    let again = await api.call("vpn_reconnect", args)
    #expect(started.structuredContent?.objectValue?["code"] == "requested")
    #expect(again.structuredContent?.objectValue?["code"] == "in_progress")
    let run = try #require(try store.read().session?.run)
    let worker = try store.attach(run)
    let waitLogin = await api.call("vpn_connect", args)
    #expect(waitLogin.structuredContent?.objectValue?["code"] == "authentication_required")
    try worker.change(.connected)
    let online = await api.call("vpn_wait", args)
    #expect(online.structuredContent?.objectValue?["code"] == "target_reached")
    let down = await api.call("vpn_disconnect", args)
    #expect(down.structuredContent?.objectValue?["code"] == "disconnect_requested")
    #expect(try worker.shouldStop())
    for result in [list, started, again, waitLogin, online, down] {
        #expect(result.isError != true)
        let data = String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
        #expect(data.contains(item.id))
        #expect(!data.contains("SENSITIVE"))
        #expect(!data.contains("example.org"))
        #expect(!data.contains(item.key.uuidString))
    }
}

@Test func launchFailureIsSanitizedAndWaitTimeoutDoesNotStartAConnection() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = Store(directory: dir)
    let entry = try store.add("https://vpn.example.org")
    let api = API(store: store, launch: { _ in throw NSError(domain: "PRIVATE", code: 100) })
    let id = Value.string(entry.id)
    let wait = await api.call("vpn_wait", ["profile_id": id, "timeout_seconds": 1])
    #expect(wait.structuredContent?.objectValue?["code"] == "timeout")
    #expect(try store.read().session == nil)
    let response = await api.call("vpn_connect", ["profile_id": id])
    #expect(response.isError == true)
    #expect(!String(decoding: try JSONEncoder().encode(response), as: UTF8.self).contains("PRIVATE"))
    #expect(try store.status(entry.id).failure == .launchFailed)
}

// spectra-scenario: session-termination / A failed session is reported with its error type
// spec-example: session-termination / status field for the gateway error type
@Test func statusToolReturnsTheGatewayErrorType() async throws {
    // The four rows of the Example, then one more for the replaced-session code and its next action.
    for (failure, errorType, action): (Failure, UInt32?, String) in [
        (.sessionEnded, 7, "retry"), (.sessionTimedOut, 8, "retry"), (.sessionEnded, nil, "retry"),
        (.gatewayDenied, nil, "check_policy"), (.sessionReplaced, 6, "review_failure"),
    ] {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = Store(directory: dir)
        let item = try store.add("https://vpn.example.org/portal")
        let api = API(store: store, launch: { _ in })
        let args: [String: Value] = ["profile_id": .string(item.id)]
        _ = await api.call("vpn_connect", args)
        let run = try #require(try store.read().session?.run)
        try store.attach(run).change(.failed, failure: failure, gatewayErrorType: errorType)
        let response = await api.call("vpn_status", args)
        let profile = try #require(
            response.structuredContent?.objectValue?["profiles"]?.arrayValue?.first?.objectValue)
        #expect(profile["failure"] == .string(failure.rawValue))
        #expect(profile["next_action"] == .string(action))
        if let errorType {
            #expect(profile["gateway_error_type"] == .int(Int(errorType)))
        } else {
            #expect(profile["gateway_error_type"] == nil)
        }
    }
}

// spectra-scenario: session-termination / The status of a failed clean-up is produced
// spectra-scenario: session-termination / A reply explains a failed clean-up
// spectra-scenario: session-termination / A reply explains a failed clean-up / replies that explain a failed clean-up
@Test func statusOfAFailedCleanUpNamesTheEndedSession() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = Store(directory: dir)
    let item = try store.add("https://vpn.example.org/portal")
    let api = API(store: store, launch: { _ in })
    let args: [String: Value] = ["profile_id": .string(item.id)]
    _ = await api.call("vpn_connect", args)
    let run = try #require(try store.read().session?.run)
    try store.attach(run).change(.failed, failure: .networkCleanup, gatewayErrorType: 8, endedBy: .sessionTimedOut)
    let response = await api.call("vpn_status", args)
    let reply = try #require(response.structuredContent?.objectValue)
    let profile = try #require(reply["profiles"]?.arrayValue?.first?.objectValue)
    #expect(profile["failure"] == .string("networkCleanup"))
    #expect(profile["ended_by"] == .string("sessionTimedOut"))
    #expect(profile["gateway_error_type"] == .int(8))
    #expect(profile["next_action"] == .string("review_failure"))
    // The reply text: the clean-up that needs attention, then why the session had ended.
    let both = Failure.networkCleanup.message + "\n\n在這之前，閘道已經結束這次連線：工作階段已逾時。"
    #expect(reply["message"] == .string(both))
    // spec-example: session-termination / replies that explain a failed clean-up
    // Every reply that explains the failed status begins with the same text.
    for (tool, code) in [
        ("vpn_status", "failed"), ("vpn_wait", "failed"), ("vpn_connect", "retry_required"),
        ("vpn_disconnect", "unchanged"),
    ] {
        let other = try #require((await api.call(tool, args)).structuredContent?.objectValue)
        #expect(other["code"] == .string(code))
        let text = other["message"]?.stringValue ?? ""
        #expect(text.hasPrefix(both) == (code != "unchanged"), "\(tool): \(text)")
    }
}

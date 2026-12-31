import Foundation
import Testing

@testable import VPNCore

@Test func oneReservationAcrossClientsAndOnlyWorkerCanDeclareSuccess() throws {
    try temporaryStore { store in
        let id = try store.add("https://one.example.org").id
        let other = try store.add("https://two.example.org").id
        let first = try store.request(.connect, id: id)
        let run = try #require(first.launch)
        #expect(first.status.state == .connecting)
        #expect(try store.request(.connect, id: id).launch == nil)
        #expect(throws: VPNError.busy) { try store.request(.connect, id: other) }
        #expect(throws: VPNError.busy) { try store.remove(id) }
        let worker = try store.attach(run)
        try withExtendedLifetime(worker) { () throws -> Void in
            #expect(throws: VPNError.busy) { try store.attach(run) }
            #expect(try store.status(id).state == .authenticationRequired)
            #expect(try store.request(.reconnect, id: id).decision == .checkLogin)
            #expect(try worker.change(.connecting))
            #expect(try worker.change(.connected))
            #expect(try store.status(id).state == .connected)
            #expect(try store.request(.reconnect, id: id).decision == .unchanged)
            #expect(try store.request(.disconnect, id: other).decision == .unchanged)
            #expect(try store.status(id).state == .connected)
            #expect(try store.request(.disconnect, id: id).status.state == .disconnecting)
            #expect(try worker.shouldStop())
            #expect(try !worker.change(.connected))
            #expect(try worker.change(.disconnected))
        }
        #expect(try store.status(id).state == .disconnected)
    }
}

@Test func missingWorkerIsNeverReportedOnlineAndRequiresExplicitRetry() throws {
    try temporaryStore { store in
        let id = try store.add("https://one.example.org").id
        let run = try #require(try store.request(.connect, id: id).launch)
        do {
            let worker = try store.attach(run)
            #expect(try worker.change(.connected))
            withExtendedLifetime(worker) {}
        }
        #expect(try store.status(id).state == .failed)
        #expect(try store.request(.connect, id: id).decision == .retryRequired)
        let new = try #require(try store.request(.reconnect, id: id).launch)
        #expect(run != new)
        #expect(throws: VPNError.notFound) { try store.attach(run) }
        #expect(try store.status(id).state == .connecting)
    }
}

@Test func startDeadlineAndUnknownIDsFailClosed() throws {
    try temporaryStore { store in
        let id = try store.add("https://one.example.org").id
        #expect(throws: VPNError.notFound) { try store.request(.connect, id: "vpn_deadbeefdeadbeef") }
        _ = try store.request(.connect, id: id, now: Date.distantPast)
        #expect(try store.status(id).state == .failed)
        #expect(try store.status(id).failure == .workerStopped)
    }
}

@Test func failedLaunchCanOnlyFinishItsOwnReservation() throws {
    try temporaryStore { store in
        let id = try store.add("https://one.example.org").id
        let run = try #require(try store.request(.connect, id: id).launch)
        try store.launchFailed(run)
        #expect(try store.status(id).failure == .launchFailed)
        let next = try #require(try store.request(.reconnect, id: id).launch)
        try store.launchFailed(run)
        #expect(try store.status(id).state == .connecting)
        let worker = try store.attach(next)
        #expect(try worker.change(.failed, failure: .notAuthorized))
        #expect(try store.status(id).failure == .notAuthorized)
    }
}

@Test func cancelledLaunchCannotOpenALateLoginWindow() throws {
    try temporaryStore { store in
        let id = try store.add("https://vpn.example.org/").id
        let run = try #require(try store.request(.connect, id: id).launch)
        #expect(try store.request(.disconnect, id: id).status.state == .disconnected)
        #expect(throws: VPNError.busy) { try store.attach(run) }
    }
}

@Test func concurrentRequestsHaveExactlyOneLoginOwner() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = Store(directory: directory)
    let item = try store.add("https://one.example.org")
    let launches = try await withThrowingTaskGroup(of: Bool.self) { group in
        for _ in 0..<12 {
            group.addTask {
                try Store(directory: directory).request(.connect, id: item.id).launch != nil
            }
        }
        var count = 0
        for try await launched in group where launched { count += 1 }
        return count
    }
    #expect(launches == 1)
}

@Test func showingAnErrorDoesNotPreventAnExplicitRetryAfterTheTunnelHasExited() throws {
    try temporaryStore { store in
        let item = try store.add("https://one.example.org")
        let run = try #require(try store.request(.connect, id: item.id).launch)
        let worker = try store.attach(run)
        try worker.change(.failed, failure: .httpForbidden)
        let retry = try store.request(.reconnect, id: item.id)
        let new = try #require(retry.launch)
        #expect(new != run)
        #expect(try !worker.change(.connected))
        #expect(try store.status(item.id).state == .connecting)
    }
}

// spectra-scenario: session-termination / A failed session is reported with its error type
// spectra-scenario: session-termination / A failed session is reported with its error type / status field for the gateway error type
// spec-example: session-termination / status field for the gateway error type
@Test func gatewayErrorTypeIsKeptWithTheFailure() throws {
    let rows: [(Failure, UInt32?)] = [
        (.sessionEnded, 7), (.sessionTimedOut, 8), (.sessionEnded, nil), (.gatewayDenied, nil),
    ]
    for (failure, errorType) in rows {
        try temporaryStore { store in
            let item = try store.add("https://one.example.org")
            let run = try #require(try store.request(.connect, id: item.id).launch)
            let worker = try store.attach(run)
            try worker.change(.failed, failure: failure, gatewayErrorType: errorType)
            let status = try store.status(item.id)
            #expect(status.failure == failure)
            #expect(status.gatewayErrorType == errorType)
            let encoded = try #require(
                try JSONSerialization.jsonObject(with: JSONEncoder().encode(status)) as? [String: Any])
            if let errorType {
                #expect(encoded["gateway_error_type"] as? Int == Int(errorType))
            } else {
                #expect(encoded["gateway_error_type"] == nil)
            }
        }
    }
    // A failure that is not an ended session never carries a number, even when the caller passes one.
    try temporaryStore { store in
        let item = try store.add("https://one.example.org")
        let run = try #require(try store.request(.connect, id: item.id).launch)
        try store.attach(run).change(.failed, failure: .gatewayDenied, gatewayErrorType: 9)
        #expect(try store.status(item.id).gatewayErrorType == nil)
    }
}

// spectra-scenario: session-termination / The status of a failed clean-up is produced
// spectra-scenario: session-termination / The status of a failed clean-up is produced / status fields for a failed clean-up
// spec-example: session-termination / status fields for a failed clean-up
@Test func failedCleanUpStatusCarriesTheEndedByCode() throws {
    // (recorded failure, ended-by code passed, error type passed, ended_by, gateway_error_type, next_action)
    let rows: [(Failure, Failure?, UInt32?, Failure?, UInt32?, NextAction)] = [
        (.networkCleanup, .sessionTimedOut, 8, .sessionTimedOut, 8, .review),
        (.networkCleanup, .sessionEnded, nil, .sessionEnded, nil, .review),
        (.networkCleanup, nil, 9, nil, nil, .review),
        (.networkCleanup, .gatewayDenied, 9, nil, nil, .review),
        (.gatewayDenied, .sessionTimedOut, 8, nil, nil, .checkPolicy),
        (.sessionTimedOut, .sessionTimedOut, 8, nil, 8, .retry),
    ]
    for (failure, passed, errorType, endedBy, reported, action) in rows {
        try temporaryStore { store in
            let item = try store.add("https://one.example.org")
            let run = try #require(try store.request(.connect, id: item.id).launch)
            try store.attach(run).change(.failed, failure: failure, gatewayErrorType: errorType, endedBy: passed)
            let status = try store.status(item.id)
            #expect(status.failure == failure)
            #expect(status.endedBy == endedBy)
            #expect(status.gatewayErrorType == reported)
            #expect(status.nextAction == action)
            let encoded = try #require(
                try JSONSerialization.jsonObject(with: JSONEncoder().encode(status)) as? [String: Any])
            #expect(encoded["ended_by"] as? String == endedBy?.rawValue)
            #expect(encoded.keys.contains("ended_by") == (endedBy != nil))
            #expect(encoded.keys.contains("gateway_error_type") == (reported != nil))
            // What is written: the stored session holds the code and the number only in the same cases,
            // whatever the reader would filter out afterwards.
            let stored = try #require(try store.read().session)
            #expect(stored.endedCode == endedBy?.rawValue)
            #expect(stored.gatewayErrorType == reported)
        }
    }
}

// spectra-scenario: session-termination / The status of a failed clean-up is produced
@Test func statusReportsAnEndedByCodeOnlyForAFailedCleanUp() throws {
    // What is read: a state file that holds an ended-by code where the writer would never put one.
    // (stored failure, stored ended-by text, stored error type, ended_by, gateway_error_type)
    let rows: [(Failure, String, UInt32?, Failure?, UInt32?)] = [
        (.networkCleanup, "sessionReplaced", 6, .sessionReplaced, 6),
        (.gatewayDenied, "sessionTimedOut", 8, nil, nil),
        (.networkCleanup, "gatewayDenied", 9, nil, nil),
        (.networkCleanup, "codeFromANewerVersion", 9, nil, nil),
        (.sessionTimedOut, "sessionTimedOut", 8, nil, 8),
    ]
    for (failure, text, errorType, endedBy, reported) in rows {
        try temporaryStore { store in
            let item = try store.add("https://one.example.org")
            var session = Session(id: item.id, run: UUID(), created: Date(), state: .failed, failure: failure)
            session.endedCode = text
            session.gatewayErrorType = errorType
            let registry = Registry(endpoints: try store.read().endpoints, session: session)
            try JSONEncoder().encode(registry).write(to: store.directory.appendingPathComponent("state.json"))
            let status = try store.status(item.id)
            #expect(status.failure == failure)
            #expect(status.endedBy == endedBy)
            #expect(status.gatewayErrorType == reported)
        }
    }
}

@Test func anEndOfSessionIsKeptOnlyWithAFailure() throws {
    try temporaryStore { store in
        let item = try store.add("https://one.example.org")
        let run = try #require(try store.request(.connect, id: item.id).launch)
        try store.attach(run).change(
            .disconnected, failure: .networkCleanup, gatewayErrorType: 8, endedBy: .sessionTimedOut)
        let stored = try #require(try store.read().session)
        #expect(stored.endedCode == nil && stored.gatewayErrorType == nil)
    }
}

// spectra-scenario: session-termination / The gateway ends the session before the connection was there
// spectra-scenario: session-termination / The gateway ends the session before the connection was there / phase of the failure
@Test func theRepliesSayWhetherAConnectionHadBeenThere() async throws {
    // The state and the phase before the failure, whether the record keeps the phase, and the text.
    let rows: [(VPNState, Phase?, Bool, Bool)] = [
        (.connecting, .eapConfirm, true, false), (.connecting, .tunnelSetup, true, false),
        (.connecting, .systemApproval, true, false), (.connecting, .tunnel, true, false), (.connected, nil, true, true),
        (.reconnecting, nil, true, true), (.reconnecting, nil, false, true),
    ]
    for (state, phase, kept, established) in rows {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-end-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(directory: folder)
        let id = try store.add("https://one.example.org").id
        let worker = try store.attach(try #require(try store.request(.connect, id: id).launch))
        try worker.change(state, phase: phase)
        try worker.change(.failed, failure: .sessionEnded, gatewayErrorType: 7)
        #expect(try store.status(id).established == established)
        let text = established ? Failure.sessionEnded.message : try #require(Failure.sessionEnded.endedEarly)
        let api = API(store: store, launch: { _ in Issue.record("nothing is started") })
        if !kept {
            // A record of a version that did not write the phase says nothing about it.
            try store.update { $0.session?.phase = nil }
            #expect(try store.status(id).phase == .unknown && store.status(id).established)
        }
        for tool in ["vpn_status", "vpn_wait", "vpn_connect"] {
            let reply = await api.call(tool, ["profile_id": .string(id)]).structuredContent?.objectValue
            guard case .string(let message)? = reply?["message"] else {
                Issue.record("no message")
                continue
            }
            #expect(message.hasPrefix(text), "\(tool) \(state) \(String(describing: phase))")
        }
    }
}

// spectra-scenario: session-termination / The failure dialog is shown / messages of failures that come before and after
@Test func aMessageDoesNotSayWhetherTheConnectionHadBeenThere() {
    for failure in [
        Failure.pulseNegotiation, .gatewayRedirect, .protocolMismatch, .networkCleanup, .transportError,
        .unsupportedGateway,
    ] {
        for word in ["尚未", "沒有建立", "未提供", "連線已結束", "連線中斷", "斷了"] { #expect(!failure.message.contains(word), "\(failure)") }
    }
}

/// The background service is not taken away from a connection.
@Test func aConnectionThatIsThereIsSeen() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(directory: folder)
    let id = try store.add("https://vpn.example.org/").id
    #expect(try !store.hasConnection())
    let worker = try store.attach(try #require(try store.request(.connect, id: id).launch))
    #expect(try store.hasConnection())
    for state in [VPNState.connected, .reconnecting, .disconnecting] {
        #expect(try worker.change(state))
        #expect(try store.hasConnection(), "\(state)")
    }
    #expect(try worker.change(.disconnected))
    #expect(try !store.hasConnection())
}

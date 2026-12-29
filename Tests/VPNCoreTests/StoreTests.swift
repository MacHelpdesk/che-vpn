import Foundation
import Testing

@testable import VPNCore

func temporaryStore(_ body: (Store) throws -> Void) throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    try body(Store(directory: folder))
}

@Test func entryAllowsCustomHTTPSPathWithoutPuttingSecretsInTheProfile() throws {
    let entry = try Endpoint("https://vpn.example.org:4443/sso/start")
    #expect(entry.url.absoluteString == "https://vpn.example.org:4443/sso/start")
    #expect(entry.origin.absoluteString == "https://vpn.example.org:4443/")
}

@Test func rejectsSecretsAndInvalidURLs() {
    for invalid in [
        "http://vpn.example.org", "https://user:pass@vpn.example.org/a",
        "https://vpn.example.org/login?code=123", "https://vpn.example.org/#access_token",
        "https://vpn.example.org:70000/a", "https://vpn.example.org:0/a", "file:///tmp/a",
        "https://vpn.example.org/\n--script=x", "https://vpn.example.org/%0a",
        "https://-bad.example/a", "https://a..example", "https://vpn.example.org/../admin",
        "https://vpn.example.org//elsewhere", "https://example.org\\@elsewhere",
        "https://vpn.example.org/a;cmd", "https://127.1", "https://0x7f000001",
        "https://vpn.example.org:0443", "https://vpn.example.org:443evil/",
    ] {
        #expect(throws: VPNError.invalidURL) { try Endpoint(invalid) }
    }
}

@Test func privateProfileStoreSurvivesReopenAndDeduplicates() throws {
    try temporaryStore { store in
        let a = try store.add("https://vpn.example.org/SSO")
        let b = try Store(directory: store.directory).add("https://VPN.example.org:443/SSO")
        #expect(a.id == b.id)
        let c = try store.add("https://vpn.example.org/other")
        #expect(c.id != a.id)
        let records = try store.read()
        #expect(records.endpoints.map(\.id) == [a.id, c.id])
        for file in [store.directory]
            + (try FileManager.default.contentsOfDirectory(at: store.directory, includingPropertiesForKeys: nil))
        {
            let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
            let mode = try #require(attributes[.posixPermissions] as? NSNumber)
            #expect(mode.intValue & 0o077 == 0)
        }
        try store.remove(a.id)
        #expect(try store.read().endpoints.map(\.id) == [c.id])
    }
}

@Test func rejectsUnsafeStorageWithoutChangingPermissions() throws {
    try temporaryStore { store in
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: store.directory.path)
        #expect(throws: VPNError.unsafeStorage) { try store.read() }
    }
}

@Test func corruptedStateNeverGetsSilentlyOverwritten() throws {
    try temporaryStore { store in
        _ = try store.add("https://vpn.example.org")
        let file = store.directory.appendingPathComponent("state.json")
        let bad = Data(#"{"endpoints":[{"url":"http://invalid.test"}]}"#.utf8)
        try bad.write(to: file)
        #expect(throws: VPNError.invalidStorage) { try store.add("https://second.example.org") }
        #expect(try Data(contentsOf: file) == bad)
    }
}

@Test func rememberingLoginIsLocalPerProfileAndOptIn() throws {
    try temporaryStore { store in
        let one = try store.add("https://one.example.org").id
        let two = try store.add("https://two.example.org").id
        #expect(try store.read().endpoints.allSatisfy { !$0.rememberLogin })
        try store.remember(one, enabled: true)
        let saved = try Store(directory: store.directory).read()
        #expect(saved.endpoints.map(\.rememberLogin) == [true, false])
        #expect(saved.endpoints.map(\.id) == [one, two])
        #expect(throws: VPNError.busy) { try store.remove(one) }
        _ = try store.request(.connect, id: one)
        #expect(throws: VPNError.busy) { try store.remember(one, enabled: false) }
        _ = try store.request(.disconnect, id: one)
        try store.remember(one, enabled: false)
        #expect(try store.read().endpoints.allSatisfy { !$0.rememberLogin })
    }
}

@Test func firstLoginConsentIsAskedForEachProfileAndIsBoundToOneAttempt() throws {
    try temporaryStore { store in
        let one = try store.add("https://one.example.org")
        let two = try store.add("https://two.example.org")
        #expect(one.askOnFirstLogin && two.askOnFirstLogin)
        let first = try #require(try store.request(.connect, id: one.id).launch)
        do {
            let worker = try store.attach(first)
            try worker.chooseRememberLogin(false)
            #expect(throws: VPNError.busy) { try worker.chooseRememberLogin(true) }
            #expect(try store.read().endpoints.map(\.askOnFirstLogin) == [false, true])
            try worker.change(.disconnected)
        }
        let next = try #require(try store.request(.connect, id: two.id).launch)
        let worker = try store.attach(next)
        try worker.chooseRememberLogin(true)
        #expect(try store.read().endpoints.map(\.askOnFirstLogin) == [false, false])
        #expect(try store.read().endpoints.map(\.rememberLogin) == [false, true])
    }
}

@Test func explicitProtocolIsPerProfileAndCannotBeChangedDuringLogin() throws {
    try temporaryStore { store in
        let first = try store.add("https://one.example.org/login")
        let second = try store.add("https://two.example.org/")
        #expect(first.transport == .auto)
        try store.setProtocol(first.id, to: .pulse)
        try store.remember(first.id, enabled: true)
        let entries = try store.read().endpoints
        #expect(entries.map(\.transport) == [.pulse, .auto])
        #expect(entries.map(\.id) == [first.id, second.id])
        let run = try #require(try store.request(.connect, id: first.id).launch)
        #expect(try store.completeCheck(run, failure: nil) != nil)
        let worker = try store.attach(run)
        #expect(worker.entry.transport == .pulse && worker.entry.rememberLogin)
        #expect(throws: VPNError.busy) { try store.setProtocol(first.id, to: .auto) }
        try worker.change(.disconnected)
    }
}

@Test func symlinkedOrAmbiguousConfigurationCannotSelectTheWrongVPN() throws {
    try temporaryStore { store in
        _ = try store.add("https://one.example.org")
        let file = store.directory.appendingPathComponent("state.json")
        let original = store.directory.appendingPathComponent("original.json")
        try FileManager.default.moveItem(at: file, to: original)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: original)
        #expect(throws: VPNError.unsafeStorage) { try store.read() }
    }
    try temporaryStore { store in
        let item = try store.add("https://one.example.org")
        let file = store.directory.appendingPathComponent("state.json")
        let duplicate = try Endpoint(item.url.absoluteString)
        let invalid = Registry(endpoints: [item, duplicate])
        try JSONEncoder().encode(invalid).write(to: file)
        #expect(throws: VPNError.invalidStorage) { try store.read() }
    }
}

@Test func invalidSessionNeverSilentlyMapsToAnotherEntry() throws {
    try temporaryStore { store in
        let item = try store.add("https://one.example.org")
        let file = store.directory.appendingPathComponent("state.json")
        let session = Session(id: "vpn_0000000000000000", run: UUID(), created: Date(), state: .connected)
        try JSONEncoder().encode(Registry(endpoints: [item], session: session)).write(to: file)
        #expect(throws: VPNError.invalidStorage) { try store.read() }
    }
}

/// Writes a state file whose failed session carries `code` as its failure code. The text is patched after
/// encoding, because a code this version does not know cannot be produced by the encoder.
private func stateFile(
    _ store: Store, failure code: String, errorType: UInt32?, second: Bool = false
) throws -> Endpoint {
    let item = try store.add("https://one.example.org")
    if second { _ = try store.add("https://two.example.org") }
    var session = Session(id: item.id, run: UUID(), created: Date(), state: .failed)
    session.failure = .gatewayDenied
    session.gatewayErrorType = errorType
    let registry = Registry(endpoints: try store.read().endpoints, session: session)
    let text = String(decoding: try JSONEncoder().encode(registry), as: UTF8.self)
        .replacingOccurrences(of: "\"failure\":\"gatewayDenied\"", with: "\"failure\":\"\(code)\"")
    #expect(text.contains("\"failure\":\"\(code)\""))
    try Data(text.utf8).write(to: store.directory.appendingPathComponent("state.json"))
    return item
}

// spectra-scenario: stored-state / The state file holds a failure code this version does not know
// spectra-scenario: stored-state / The state file holds a failure code this version does not know / reading a stored failure code
// spec-example: stored-state / reading a stored failure code
@Test func unknownStoredFailureCodeIsReadAsAGenericFailure() throws {
    let rows: [(String, UInt32?, Failure, NextAction, UInt32?)] = [
        ("codeFromANewerVersion", nil, .unrecognized, .review, nil),
        ("codeFromANewerVersion", 8, .unrecognized, .review, nil),
        ("sessionTimedOut", 8, .sessionTimedOut, .retry, 8),
        ("gatewayDenied", nil, .gatewayDenied, .checkPolicy, nil),
    ]
    for (stored, errorType, failure, action, reported) in rows {
        try temporaryStore { store in
            let item = try stateFile(store, failure: stored, errorType: errorType)
            let status = try store.status(item.id)
            #expect(status.state == .failed)
            #expect(status.failure == failure)
            #expect(status.nextAction == action)
            #expect(status.gatewayErrorType == reported)
        }
    }
    // The generic code tells the person what to do, and is not the message of a refused sign-in. It does not say which
    // of the versions is the newer one: it cannot know.
    let message = Failure.unrecognized.message
    #expect(message.contains("重新啟動") && message.contains("另一個版本"))
    for word in ["較新", "較舊", "新版", "舊版"] { #expect(!message.contains(word)) }
    #expect(Failure.unrecognized.message != Failure.gatewayDenied.message)
}

// spectra-scenario: stored-state / Other connections stay readable
// spectra-scenario: stored-state / Other connections stay readable / two connections and one unknown code
// spec-example: stored-state / two connections and one unknown code
@Test func otherConnectionsStayReadableBesideAnUnknownFailureCode() throws {
    try temporaryStore { store in
        let first = try stateFile(store, failure: "codeFromANewerVersion", errorType: nil, second: true)
        let list = try store.snapshot(store.read())
        #expect(list.count == 2)
        #expect(list[0].id == first.id)
        #expect(list[0].failure == .unrecognized)
        #expect(list[1].state == .disconnected)
        #expect(list[1].failure == nil)
    }
}

// spectra-scenario: stored-state / The state file is written back by a version that does not know the code
// spectra-scenario: stored-state / The state file is written back by a version that does not know the code / write-back keeps the stored code
// spec-example: stored-state / write-back keeps the stored code
@Test func writeBackKeepsAStoredFailureCodeThisVersionDoesNotKnow() throws {
    try temporaryStore { store in
        let item = try stateFile(store, failure: "codeFromANewerVersion", errorType: 8)
        // Any update rewrites the whole file, also one that does not touch the session.
        _ = try store.add("https://three.example.org")
        let file = store.directory.appendingPathComponent("state.json")
        let text = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        #expect(text.contains("\"failure\":\"codeFromANewerVersion\""))
        #expect(!text.contains("unrecognized"))
        #expect(text.contains("\"gatewayErrorType\":8"))
        #expect(try store.status(item.id).failure == .unrecognized)
        #expect(try store.snapshot(store.read()).count == 2)
    }
}

// spectra-scenario: stored-state / A failure that was read is given back
// spectra-scenario: stored-state / A failure that was read is given back / the generic code is not stored
@Test func theGenericCodeIsNeverStored() throws {
    try temporaryStore { store in
        let item = try stateFile(store, failure: "codeFromANewerVersion", errorType: nil)
        try store.update { value in
            let read = value.session?.failure
            value.session?.failure = read
            value.session?.state = .connecting
        }
        #expect(try store.read().session?.failureCode == "codeFromANewerVersion")
        let made = Session(id: item.id, run: UUID(), created: Date(), state: .failed, failure: .unrecognized)
        #expect(made.failureCode == nil)
        // Any other code, and none, is stored as before.
        var session = try #require(try store.read().session)
        session.failure = .timeout
        #expect(session.failureCode == "timeout")
        session.failure = nil
        #expect(session.failureCode == nil)
    }
}

// spectra-scenario: stored-state / The state file holds a failure code this version does not know / status as it is sent
// spec-example: stored-state / status as it is sent
@Test func statusOfAnUnknownFailureCodeIsSentWithoutAGatewayErrorType() throws {
    try temporaryStore { store in
        let item = try stateFile(store, failure: "codeFromANewerVersion", errorType: 8)
        let sent = try JSONSerialization.jsonObject(with: JSONEncoder().encode(store.status(item.id)))
        let fields = try #require(sent as? [String: Any])
        #expect(fields["failure"] as? String == "unrecognized")
        #expect(fields["next_action"] as? String == "review_failure")
        #expect(fields["gateway_error_type"] == nil)
        #expect(fields.keys.contains("gateway_error_type") == false)
    }
}

// spectra-scenario: stored-state / Two requests ask at the same time whether the sign-in program runs
// spectra-scenario: stored-state / Two requests ask at the same time whether the sign-in program runs / who holds the lock
@Test func askingWhetherTheSignInProgramRunsDoesNotAnswerItself() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(directory: folder)
    let id = try store.add("https://one.example.org").id
    let run = try #require(try store.request(.connect, id: id).launch)
    var worker: Worker? = try store.attach(run)
    let lock = folder.appendingPathComponent("worker.lock")
    func answers() async throws -> Set<VPNState> {
        // Not through `status`: reading the file takes turns, and the question comes after it.
        let read = try store.read()
        return try await withThrowingTaskGroup(of: Set<VPNState>.self) { group in
            for _ in 0..<8 {
                group.addTask { Set(try (0..<2000).map { _ in try store.snapshot(read)[0].state }) }
            }
            return try await group.reduce(into: Set()) { $0.formUnion($1) }
        }
    }
    #expect(try Lease.isHeld(lock))
    #expect(try await answers() == [.authenticationRequired])
    // The program is gone without a word.
    worker = nil
    #expect(worker == nil)
    #expect(try !Lease.isHeld(lock))
    #expect(try await answers() == [.failed])
    #expect(try store.status(id).failure == .workerStopped)
    // The program gets its lock at every moment, also while the others ask.
    let read = try store.read()
    try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask { for _ in 0..<2000 { try Lease(lock, wait: false).release() } }
        for _ in 0..<8 { group.addTask { for _ in 0..<2000 { _ = try store.snapshot(read) } } }
        try await group.waitForAll()
    }
}

/// A state file in which `key` of the session, or of the first connection, has the text `value`.
private func planted(_ store: Store, _ key: String, _ value: String) throws -> Endpoint {
    let item = try store.add("https://one.example.org")
    try store.setProtocol(item.id, to: .pulse)
    try store.update {
        $0.session = Session(
            id: item.id, run: UUID(), created: Date(), attached: true, state: .connected, phase: .online, transport: .pulse)
    }
    let file = store.directory.appendingPathComponent("state.json")
    let known = ["state": "connected", "phase": "online", "transport": "pulse", "selectedProtocol": "pulse"]
    let old = "\"\(key)\":\"\(try #require(known[key]))\""
    let text = String(decoding: try Data(contentsOf: file), as: UTF8.self)
    try #require(text.contains(old))
    try Data(text.replacingOccurrences(of: old, with: "\"\(key)\":\"\(value)\"").utf8).write(to: file)
    return item
}

// spectra-scenario: stored-state / The state file holds another value this version does not know
// spectra-scenario: stored-state / The state file holds another value this version does not know / values of a newer version
@Test func otherValuesOfAnotherVersionAreReadAndKept() throws {
    let rows: [(String, VPNState, Phase, VPNProtocol)] = [
        ("state", .unknown, .online, .pulse), ("phase", .connected, .unknown, .pulse),
        ("transport", .connected, .online, .pulse), ("selectedProtocol", .connected, .online, .pulse),
    ]
    for (key, state, phase, transport) in rows {
        try temporaryStore { store in
            let item = try planted(store, key, "fromANewerVersion")
            // The program that runs the connection is there.
            let running = try Lease(store.directory.appendingPathComponent("worker.lock"), wait: false)
            let status = try withExtendedLifetime(running) { try store.status(item.id) }
            #expect(status.state == state && status.phase == phase && status.transport == transport, "\(key)")
            if key == "selectedProtocol" { #expect(try store.read().endpoints[0].transport == .auto) }
            // A write keeps the text, whatever it is about.
            _ = try store.add("https://two.example.org")
            let file = store.directory.appendingPathComponent("state.json")
            let text = String(decoding: try Data(contentsOf: file), as: UTF8.self)
            #expect(text.contains("\"\(key)\":\"fromANewerVersion\""), "\(key)")
            #expect(try store.read().endpoints.count == 2)
        }
    }
}

// spectra-scenario: stored-state / The state file holds another value this version does not know
@Test func aConnectionInAStateOfAnotherVersionIsNotTouched() throws {
    try temporaryStore { store in
        let item = try planted(store, "state", "fromANewerVersion")
        let running = try Lease(store.directory.appendingPathComponent("worker.lock"), wait: false)
        let borrow = Loan.identifier()
        try store.update {
            var loan = Loan(opened: true)
            loan.ids.append(borrow)
            $0.session?.loan = loan
        }
        try withExtendedLifetime(running) {
            for intent in [Intent.connect, .reconnect, .disconnect] {
                #expect(throws: VPNError.unavailable) { try store.request(intent, id: item.id) }
            }
            #expect(throws: VPNError.unavailable) { try store.giveBack(borrow) }
        }
        #expect(try store.read().session?.stateCode == "fromANewerVersion")
        #expect(try store.read().session?.loan?.ids == [borrow])
    }
}

// spectra-scenario: stored-state / The program of an unknown state is gone
@Test func anUnknownStateWithoutItsProgramIsAFailure() throws {
    try temporaryStore { store in
        let item = try planted(store, "state", "fromANewerVersion")
        let status = try store.status(item.id)
        #expect(status.state == .failed && status.failure == .workerStopped)
        #expect(try store.request(.reconnect, id: item.id).decision == .start)
    }
}

// spectra-scenario: connection-scope / A write would make the file too large
@Test func valuesOfAnyLengthDoNotKeepTheFileFull() throws {
    for key in ["state", "phase", "transport", "selectedProtocol"] {
        try temporaryStore { store in
            _ = try planted(store, key, String(repeating: "x", count: Store.largest - 600))
            for n in 1...6 { _ = try store.add("https://more\(n).example.org/a/long/enough/path/to/fill/the/rest") }
            #expect(try store.read().endpoints.count == 7, "\(key)")
            let file = store.directory.appendingPathComponent("state.json")
            #expect(try Data(contentsOf: file).count < 5000, "\(key)")
        }
    }
}

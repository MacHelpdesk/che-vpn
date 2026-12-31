import Foundation
import NativePulse
import Testing

@testable import VPNCore

@testable import CheVPNLogin

private let gateway = URL(string: "https://vpn.example.org/portal")!

private func session(
    _ host: String = "vpn.example.org", value: String = "demo-only",
    name: String = "DSID", secure: Bool = true, path: String = "/",
    expires: Date? = nil
) throws -> HTTPCookie {
    var props: [HTTPCookiePropertyKey: Any] = [
        .domain: host, .path: path, .name: name, .value: value,
    ]
    if secure { props[.secure] = "TRUE" }
    if let expires { props[.expires] = expires }
    return try #require(HTTPCookie(properties: props))
}

@Test func grantRequiresExactHTTPSOriginWithMatchingPort() throws {
    let gate = LoginGate(endpoint: try Endpoint("https://vpn.example.org/sign-in"))
    #expect(gate.matches(gateway))
    #expect(gate.matches(URL(string: "https://VPN.example.org:443/portal")!))
    #expect(!gate.matches(URL(string: "https://vpn.example.org.evil.test")!))
    #expect(!gate.matches(URL(string: "https://vpn.example.org:4433/login")!))
    #expect(!gate.matches(URL(string: "http://vpn.example.org/login")!))
    #expect(!gate.matches(URL(string: "https://user@vpn.example.org/login")!))
}

@Test func onlyFreshSecureSingleGatewaySessionPasses() throws {
    let gate = LoginGate(endpoint: try Endpoint(gateway.absoluteString))
    let cookie = try session()
    let good = gate.grant(for: gateway, cookies: [try session("id.example.org"), cookie])
    #expect(good == Data("DSID=demo-only".utf8))
    let bad: [[HTTPCookie]] = [
        [], [cookie, cookie], [try session(".example.org")], [try session("id.example.org")],
        [try session(name: "unrelated")], [try session(secure: false)], [try session(path: "/unrelated")],
        [try session(value: "bad;extra=1")], [try session(expires: Date(timeIntervalSince1970: 1))],
        [try session(value: String(repeating: "a", count: 3000))],
    ]
    for cookies in bad {
        #expect(gate.grant(for: gateway, cookies: cookies) == nil)
    }
    #expect(gate.grant(for: URL(string: "https://sso.example.org/")!, cookies: [cookie]) == nil)
}

@Test func privilegedCommandKeepsPathsOutOfScriptSource() {
    let path = "/private/tmp/che-vpn.abcdefghijkl/session"
    let helper = URL(fileURLWithPath: "/private/tmp/A'B $HOME/Che VPN.app/Contents/MacOS/che-vpn-tunnel")
    let args = Tunnel.authorizationArguments(helper: helper, path: path)
    #expect(args.suffix(4).first == helper.path)
    #expect(args.last == path)
    #expect(!args.dropLast(4).joined().contains(helper.path))
    #expect(!args.dropLast(4).joined().contains(path))
}

@Test func refusesNonHTTPSOrEmbeddedLoginCredentials() throws {
    let login = LoginGate(endpoint: try Endpoint(gateway.absoluteString))
    #expect(login.permitsNavigation(URL(string: "https://id.example.org/sign-in?redirect=ok")!))
    for value in [
        "file:///tmp/file", "http://vpn.example.org", "javascript:alert(1)",
        "https://user:password@id.example.org", "pulsesecureclient://connect",
    ] {
        #expect(!login.permitsNavigation(URL(string: value)!))
    }
}

@Test func nativeErrorsAreMappedWithoutReturningAnyServerContent() {
    #expect(Tunnel.failure(PulseError.certificate) == .certificateInvalid)
    #expect(Tunnel.failure(PulseError.denied) == .gatewayDenied)
    #expect(Tunnel.failure(PulseError.invalidVersion) == .pulseNegotiation)
    #expect(Tunnel.failure(PulseError.additionalAuthentication) == .additionalAuthentication)
    #expect(Tunnel.failure(PulseError.deviceCheck) == .hostCheckRequired)
    #expect(Tunnel.failure(PulseError.configuration) == .configurationFailed)
    #expect(Tunnel.failure(PulseError.timeout) == .timeout)
    #expect(Tunnel.failure(PulseError.malformedFrame) == .protocolMismatch)
    #expect(Tunnel.failure(NSError(domain: "do-not-echo", code: 1)) == .transportError)
}

// spectra-scenario: session-termination / An ended session is reported
// spectra-scenario: session-termination / An ended session is reported / failure codes and next actions for ended sessions
// spec-example: session-termination / failure codes and next actions for ended sessions
@Test func endedSessionsMapToTheirOwnFailureCodesAndNextActions() {
    let rows: [(UInt32?, Failure, NextAction)] = [
        (8, .sessionTimedOut, .retry),
        (6, .sessionReplaced, .review),
        (7, .sessionEnded, .retry),
        (42, .sessionEnded, .retry),
        (nil, .sessionEnded, .retry),
    ]
    for (errorType, code, action) in rows {
        let failure = Tunnel.failure(PulseError.sessionEnded(errorType: errorType))
        #expect(failure == code, "error type: \(String(describing: errorType))")
        #expect(NextAction.forStatus(.failed, phase: .online, failure: failure) == action)
    }
    let messages = [Failure.sessionTimedOut, .sessionReplaced, .sessionEnded].map(\.message)
    #expect(Set(messages).count == 3)
    #expect(!messages.contains(Failure.gatewayDenied.message))
}

// spectra-scenario: session-termination / The gateway refuses during sign-in
// spectra-scenario: session-termination / The gateway refuses during sign-in / sign-in refusal is unchanged
// spec-example: session-termination / sign-in refusal is unchanged
@Test func signInRefusalKeepsGatewayDenied() {
    let failure = Tunnel.failure(PulseError.denied)
    #expect(failure == .gatewayDenied)
    #expect(NextAction.forStatus(.failed, phase: .eapConfirm, failure: failure) == .checkPolicy)
}

// spectra-scenario: session-termination / The failure dialog is shown
// spectra-scenario: session-termination / The failure dialog is shown / dialog title by failure code
// spec-example: session-termination / dialog title by failure code
@Test func failureDialogTitleSaysWhetherAConnectionHasEnded() {
    let codes: [Failure] = [
        .sessionTimedOut, .sessionReplaced, .sessionEnded, .settingsChanged, .networkCleanup, .transportError, .timeout,
        .gatewayDenied,
    ]
    for code in codes {
        for (established, title) in [(true, "Che VPN 連線已結束"), (false, "Che VPN 無法完成連線")] {
            #expect(FailureAlert.report(.failed(code, established: established), transport: .pulse)?.title == title, "\(code)")
        }
    }
}

// spectra-scenario: session-termination / The gateway ends the session before the connection was there
// spectra-scenario: session-termination / The gateway ends the session before the connection was there / text of an early end
@Test func anEndBeforeTheConnectionWasThereIsSaidAsSuch() {
    let start = "登入之後、連線建立之前，閘道就結束了工作階段"
    let again = "請重新連線並登入。每次都停在這裡時，請向服務單位確認這個帳號能不能用這種方式連線。"
    let rows: [(Failure, String)] = [
        (.sessionTimedOut, start + "：工作階段已逾時。" + again),
        (.sessionReplaced, start + "：同一個帳號在別處建立了新的連線。重新連線可能中斷另一邊，請先確認。"),
        (.sessionEnded, start + "。" + again),
        (.gatewayDenied, Failure.gatewayDenied.message),
    ]
    for (code, text) in rows {
        #expect(FailureAlert.report(.failed(code, established: false), transport: .pulse)?.text == text)
        #expect(FailureAlert.report(.failed(code, established: true), transport: .pulse)?.text == code.message)
    }
}

// spectra-scenario: session-termination / A failure is recorded with whether the session was established
// spectra-scenario: session-termination / A failure is recorded with whether the session was established / established flag of the tunnel event
// spec-example: session-termination / established flag of the tunnel event
@Test func tunnelEventRecordsWhetherTheSessionWasEstablished() {
    let replaced = PulseError.sessionEnded(errorType: 6)
    #expect(
        Tunnel.failed(replaced, established: true) == .failed(.sessionReplaced, gatewayErrorType: 6, established: true))
    #expect(
        Tunnel.failed(replaced, established: false)
            == .failed(.sessionReplaced, gatewayErrorType: 6, established: false))
    #expect(Tunnel.failed(PulseError.denied, established: false) == .failed(.gatewayDenied, gatewayErrorType: nil, established: false))
    // A step before the data transfer (signing in, the plan request, the network set-up) is never established. That
    // `runSession` and `run` use these two functions is tested in ScopeTests.
    #expect(
        Tunnel.abandon(setupError: replaced) == .failed(.sessionReplaced, gatewayErrorType: 6, established: false))
    #expect(
        Tunnel.abandon(setupError: PulseError.denied)
            == .failed(.gatewayDenied, gatewayErrorType: nil, established: false))
    #expect(Tunnel.abandon(setupError: CancellationError()) == .disconnected)
    // The data transfer is the one caller that says "established": its errors reach the dialog with the flag.
    #expect(
        Tunnel.conclude(transferError: replaced, restored: true, established: true)
            == .failed(.sessionReplaced, gatewayErrorType: 6, established: true))
    #expect(Tunnel.conclude(transferError: nil, restored: true, established: true) == .disconnected)
    #expect(Tunnel.conclude(transferError: CancellationError(), restored: true, established: true) == .disconnected)
    // When restoring the network settings fails, that failure is the code that is reported.
    #expect(Tunnel.conclude(transferError: nil, restored: false, established: true) == .failed(.networkCleanup, established: true))
    // The person stopped it before the first data was carried, and the settings were not restored.
    #expect(
        Tunnel.conclude(transferError: CancellationError(), restored: false, established: false)
            == .failed(.networkCleanup, established: false))
    // The two events differ: the dialog reads the flag, so it must not be dropped on the way.
    #expect(Tunnel.failed(replaced, established: true) != Tunnel.failed(replaced, established: false))
}

// spectra-scenario: session-termination / A failed session is reported with its error type / diagnostic line of the failure dialog
// spec-example: session-termination / diagnostic line of the failure dialog
@Test func failureDialogDiagnosticLineShowsTheGatewayErrorType() {
    #expect(FailureAlert.diagnostic(for: .sessionEnded, errorType: 7, transport: .pulse) == "sessionEnded (7) · pulse")
    let timedOut = FailureAlert.diagnostic(for: .sessionTimedOut, errorType: 8, transport: .pulse)
    #expect(timedOut == "sessionTimedOut (8) · pulse")
    #expect(FailureAlert.diagnostic(for: .sessionEnded, errorType: nil, transport: .pulse) == "sessionEnded · pulse")
    #expect(FailureAlert.diagnostic(for: .gatewayDenied, errorType: nil, transport: .auto) == "gatewayDenied · auto")
    // The number travels from the tunnel error to the dialog and the stored state.
    #expect(Tunnel.gatewayErrorType(PulseError.sessionEnded(errorType: 7)) == 7)
    #expect(Tunnel.gatewayErrorType(PulseError.sessionEnded(errorType: nil)) == nil)
    #expect(Tunnel.gatewayErrorType(PulseError.denied) == nil)
    // The event that reaches the dialog and the stored state carries both the code and the number.
    #expect(Tunnel.failed(PulseError.sessionEnded(errorType: 6), established: false) == .failed(.sessionReplaced, gatewayErrorType: 6, established: false))
    #expect(Tunnel.failed(PulseError.sessionEnded(errorType: nil), established: false) == .failed(.sessionEnded, gatewayErrorType: nil, established: false))
    #expect(Tunnel.failed(PulseError.denied, established: false) == .failed(.gatewayDenied, gatewayErrorType: nil, established: false))
}

// spectra-scenario: session-termination / The gateway ends a session and the network settings are not restored
// spectra-scenario: session-termination / The gateway ends a session and the network settings are not restored / tunnel event after the data transfer
// spec-example: session-termination / tunnel event after the data transfer
@Test func failedCleanUpKeepsTheReasonTheGatewayEndedTheSession() {
    func ended(_ errorType: UInt32?) -> Error { PulseError.sessionEnded(errorType: errorType) }
    #expect(
        Tunnel.conclude(transferError: ended(6), restored: false, established: true)
            == .failed(.networkCleanup, gatewayErrorType: 6, established: true, endedBy: .sessionReplaced))
    #expect(
        Tunnel.conclude(transferError: ended(8), restored: false, established: true)
            == .failed(.networkCleanup, gatewayErrorType: 8, established: true, endedBy: .sessionTimedOut))
    #expect(
        Tunnel.conclude(transferError: ended(nil), restored: false, established: true)
            == .failed(.networkCleanup, gatewayErrorType: nil, established: true, endedBy: .sessionEnded))
    // The transfer ended in another way: there is no reason of the gateway to keep.
    let plain = TunnelEvent.failed(.networkCleanup, gatewayErrorType: nil, established: true, endedBy: nil)
    #expect(Tunnel.conclude(transferError: nil, restored: false, established: true) == plain)
    #expect(Tunnel.conclude(transferError: PulseError.transport, restored: false, established: true) == plain)
    // The settings were restored: the event is the one of the ended session, as before.
    #expect(
        Tunnel.conclude(transferError: ended(6), restored: true, established: true)
            == .failed(.sessionReplaced, gatewayErrorType: 6, established: true, endedBy: nil))
}

// spectra-scenario: session-termination / The failure dialog of a failed clean-up is shown
// spectra-scenario: session-termination / The failure dialog of a failed clean-up is shown / diagnostic line with an ended-by code
// spec-example: session-termination / diagnostic line with an ended-by code
@Test func failureDialogOfAFailedCleanUpNamesBothCodes() {
    func line(_ endedBy: Failure?, _ errorType: UInt32?, _ transport: VPNProtocol) -> String {
        FailureAlert.diagnostic(for: .networkCleanup, errorType: errorType, transport: transport, endedBy: endedBy)
    }
    #expect(line(.sessionTimedOut, 8, .pulse) == "networkCleanup · sessionTimedOut (8) · pulse")
    #expect(line(.sessionEnded, nil, .pulse) == "networkCleanup · sessionEnded · pulse")
    #expect(line(nil, nil, .auto) == "networkCleanup · auto")
    // The text: the message of the failure, an empty line, the sentence for the ended-by code.
    let both = Failure.networkCleanup.message + "\n\n在這之前，閘道已經結束這次連線：工作階段已逾時。"
    func text(_ endedBy: Failure?) -> String? {
        FailureAlert.report(.failed(.networkCleanup, established: true, endedBy: endedBy), transport: .pulse)?.text
    }
    #expect(text(.sessionTimedOut) == both)
    #expect(text(nil) == Failure.networkCleanup.message)
}

// spectra-scenario: session-termination / The failure dialog of a failed clean-up is shown / sentence for the ended-by code
// spec-example: session-termination / sentence for the ended-by code
@Test func endedBySentenceGivesTheReasonWithoutAnInstruction() {
    let rows: [(Failure, String)] = [
        (.sessionTimedOut, "在這之前，閘道已經結束這次連線：工作階段已逾時。"),
        (.sessionReplaced, "在這之前，閘道已經結束這次連線：同一個帳號在別處建立了新的連線。"),
        (.sessionEnded, "在這之前，閘道已經結束這次連線。"),
    ]
    for (code, sentence) in rows {
        let text = Failure.networkCleanup.explanation(endedBy: code, established: true)
        #expect(text == Failure.networkCleanup.message + "\n\n" + sentence)
        // The clean-up is what the person acts on: the added sentence does not tell them to reconnect.
        #expect(!text.contains("請重新連線"))
    }
    // A code that is not an ended session adds nothing.
    #expect(Failure.networkCleanup.explanation(endedBy: .gatewayDenied, established: true) == Failure.networkCleanup.message)
}

// spectra-scenario: session-termination / A tunnel event becomes the stored failure and the dialog
// spectra-scenario: session-termination / A tunnel event becomes the stored failure and the dialog / report of a tunnel event
// spec-example: session-termination / report of a tunnel event
@Test func tunnelEventBecomesTheStoredFailureAndTheDialog() throws {
    let cleanUp = try #require(
        FailureAlert.report(
            .failed(.networkCleanup, gatewayErrorType: 8, established: true, endedBy: .sessionTimedOut),
            transport: .pulse))
    #expect(cleanUp.failure == .networkCleanup)
    #expect(cleanUp.endedBy == .sessionTimedOut)
    #expect(cleanUp.gatewayErrorType == 8)
    #expect(cleanUp.title == "Che VPN 連線已結束")
    #expect(cleanUp.diagnostic == "networkCleanup · sessionTimedOut (8) · pulse")
    #expect(cleanUp.text == Failure.networkCleanup.explanation(endedBy: .sessionTimedOut, established: true))
    let replaced = try #require(
        FailureAlert.report(.failed(.sessionReplaced, gatewayErrorType: 6, established: true), transport: .pulse))
    #expect(replaced.failure == .sessionReplaced)
    #expect(replaced.endedBy == nil)
    #expect(replaced.gatewayErrorType == 6)
    #expect(replaced.title == "Che VPN 連線已結束")
    #expect(replaced.diagnostic == "sessionReplaced (6) · pulse")
    #expect(replaced.text == Failure.sessionReplaced.message)
    // The same code before the session was established: title and text say so, the rest is the same.
    let early = try #require(
        FailureAlert.report(.failed(.sessionReplaced, gatewayErrorType: 6, established: false), transport: .pulse))
    #expect(early.title == "Che VPN 無法完成連線")
    #expect(early.failure == .sessionReplaced)
    #expect(early.endedBy == nil)
    #expect(early.gatewayErrorType == 6)
    #expect(early.diagnostic == "sessionReplaced (6) · pulse")
    #expect(early.text == Failure.sessionReplaced.explanation(endedBy: nil, established: false))
    #expect(early.text != replaced.text)
    let refused = try #require(
        FailureAlert.report(.failed(.gatewayDenied, established: false), transport: .auto))
    #expect(refused.failure == .gatewayDenied)
    #expect(refused.endedBy == nil)
    #expect(refused.gatewayErrorType == nil)
    #expect(refused.title == "Che VPN 無法完成連線")
    #expect(refused.diagnostic == "gatewayDenied · auto")
    #expect(refused.text == Failure.gatewayDenied.message)
    // What does not go together is left out, as it is when it is stored.
    for (failure, endedBy) in [(Failure.gatewayDenied, Failure.sessionTimedOut), (.networkCleanup, .gatewayDenied)] {
        let odd = try #require(
            FailureAlert.report(
                .failed(failure, gatewayErrorType: 8, established: true, endedBy: endedBy), transport: .pulse))
        #expect(odd.endedBy == nil && odd.gatewayErrorType == nil)
        #expect(odd.diagnostic == "\(failure.rawValue) · pulse" && odd.text == failure.message)
    }
    // A session that was disconnected has no failure to store or show.
    #expect(FailureAlert.report(.disconnected, transport: .pulse) == nil)
}

/// Not the text of a set-up that failed: the interface is fine, and the person has to connect again.
@Test func aChangeOfTheSettingsIsSaidAsSuch() {
    #expect(Tunnel.failure(PulseError.settingsChanged) == .settingsChanged)
    let message = Failure.settingsChanged.message
    #expect(message.contains("網路設定") && message.contains("重新連線"))
    #expect(!message.contains("介面"))
    #expect(NextAction.forStatus(.failed, phase: .unknown, failure: .settingsChanged) == .retry)
}

import Foundation
import Testing
import VPNCore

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

@Test func unknownEventsNeverDeclareSuccess() {
    #expect(TunnelEvent(code: 67) == .connected)
    #expect(TunnelEvent(code: 68) == .disconnected)
    #expect(TunnelEvent(code: 82) == .recovering)
    #expect(TunnelEvent(code: 69) == .failed(.certificateInvalid))
    #expect(TunnelEvent(code: 78) == .failed(.configurationFailed))
    #expect(TunnelEvent(code: 84) == .failed(.tunnelRejected))
    for other: UInt8 in [0, 32, 255, 70] { #expect(TunnelEvent(code: other) == .failed(.transportError)) }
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

@Test func actionableFailureCategoriesReachTheAppWithoutServerMessages() {
    #expect(TunnelEvent(code: 65) == .failed(.gatewayDenied))
    #expect(TunnelEvent(code: 66) == .failed(.httpForbidden))
    #expect(TunnelEvent(code: 73) == .failed(.sessionRejected))
    #expect(TunnelEvent(code: 74) == .failed(.deviceNegotiation))
    #expect(TunnelEvent(code: 76) == .failed(.loginExpired))
    #expect(TunnelEvent(code: 80) == .failed(.pulseNegotiation))
    #expect(TunnelEvent(code: 72) == .failed(.hostCheckRequired))
    #expect(TunnelEvent(code: 85) == .failed(.unsupportedGateway))
    #expect(TunnelEvent(code: 71) == .failed(.gatewayRedirect))
    #expect(TunnelEvent(code: 77) == .failed(.protocolMismatch))
}

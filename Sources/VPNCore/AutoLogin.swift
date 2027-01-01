import Foundation

/// On which sites the sign-in window may fill in and send the login by itself. The person allows a site in that window.
package struct AutoLogin: Codable, Sendable, Equatable {
    /// More than a sign-in goes through. It also keeps the state file small.
    static let limit = 4
    package var sites: [String]
    /// The connection that sent a login and has not been signed in yet. While it is there, another connection sends
    /// nothing: the account or the password can be wrong, and a site locks an account after a few wrong ones.
    var unproven: UUID?

    /// Nil when it is not what this version writes. Then nothing is sent, and the person can allow it again.
    func legible() -> AutoLogin? {
        guard (1...Self.limit).contains(sites.count), sites.allSatisfy(Self.isSite) else { return nil }
        return self
    }

    static func isSite(_ text: String) -> Bool {
        text.utf8.count <= 300 && text.wholeMatch(of: /https:\/\/[a-z0-9.-]+(:[0-9]{1,5})?/) != nil
    }

    /// Whether the connection `run` may send a login.
    func mayStart(_ run: UUID) -> Bool { unproven == nil || unproven == run }
}

enum AutoLoginState: String, Codable, Sendable { case on, paused }

extension Endpoint {
    /// `run` is the connection in use. The login it has sent is not one that failed.
    func autoLoginState(during run: UUID?) -> AutoLoginState? {
        autoLogin.map { $0.unproven == nil || $0.unproven == run ? .on : .paused }
    }
}

extension Store {
    /// What `che-vpn autologin` shows.
    func autoLoginText(_ id: String) throws -> String {
        let status = try status(id)
        guard status.direction == nil else { throw VPNError.notApplicable }
        return status.autoLogin?.rawValue ?? "off"
    }

    /// There is no way to switch it on here: that takes the person, in the sign-in window.
    func stopAutoLogin(_ id: String) throws {
        try update { value in
            guard let index = value.endpoints.firstIndex(where: { $0.id == id }) else { throw VPNError.notFound }
            try value.endpoints[index].needsGateway()
            value.endpoints[index].autoLogin = nil
        }
    }
}

extension Worker {
    /// The choice as it is now: a terminal or the window can have changed it since the connection began.
    private var autoLogin: AutoLogin? {
        (try? store.read())?.endpoints.first { $0.key == entry.key }?.autoLogin
    }
    package var autoLoginSites: [String] { autoLogin?.sites ?? [] }
    /// Whether the logins sent so far leave this connection free to send one.
    package var maySendLogin: Bool { autoLogin?.mayStart(run) == true }
    /// A login of an earlier connection has not led to a sign-in yet.
    package var isAutoLoginPaused: Bool { autoLogin?.mayStart(run) == false }

    private func changing(_ change: (inout Endpoint) throws -> Void) throws {
        try store.update { value in
            guard value.session?.run == run, value.session?.state == .authenticationRequired,
                let index = value.endpoints.firstIndex(where: { $0.key == entry.key })
            else { throw VPNError.busy }
            try change(&value.endpoints[index])
        }
    }

    /// The person confirmed the site in the window. When there are too many, the one that was confirmed first is asked about
    /// again.
    package func allowAutoLogin(on site: String) throws {
        guard AutoLogin.isSite(site) else { throw VPNError.invalidArguments }
        try changing { entry in
            let others = (entry.autoLogin?.sites ?? []).filter { $0 != site }
            entry.autoLogin = AutoLogin(
                sites: others.suffix(AutoLogin.limit - 1) + [site], unproven: entry.autoLogin?.unproven)
        }
    }

    /// Recorded before the login is sent, so that nothing that happens afterwards lets another connection send it again.
    /// Throws when it is not allowed any more, or paused. `confirmed`: the person said so for this login, also when it is
    /// paused. Returns the record that was there, for `withdrawAutoLogin`.
    @discardableResult
    package func startAutoLogin(on site: String, confirmed: Bool = false) throws -> UUID? {
        var earlier: UUID?
        try changing { entry in
            guard let allowed = entry.autoLogin, allowed.sites.contains(site), confirmed || allowed.mayStart(run) else {
                throw VPNError.busy
            }
            earlier = allowed.unproven
            entry.autoLogin?.unproven = run
        }
        return earlier
    }

    /// Nothing was sent after all. The login of an earlier connection, if there was one, has still not led to a sign-in.
    package func withdrawAutoLogin(to earlier: UUID?) throws {
        try changing { entry in
            if entry.autoLogin?.unproven == run { entry.autoLogin?.unproven = earlier }
        }
    }

    /// The person is signed in, whoever sent the login: the next connection may send it again.
    package func signedIn() throws {
        try store.update { value in
            guard value.session?.run == run, let index = value.endpoints.firstIndex(where: { $0.key == entry.key })
            else { return }
            value.endpoints[index].autoLogin?.unproven = nil
        }
    }
}

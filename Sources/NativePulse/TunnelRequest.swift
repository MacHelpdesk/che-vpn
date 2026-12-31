import Foundation
import Security

/// What the sign-in program asks the background service for, over XPC. There is nothing else to ask for.
@objc(CheVPNTunnelServing) package protocol TunnelServing {
    /// `socket` is where the sign-in program waits for the tunnel program. `helper` is the tunnel program it expects
    /// there: a service of another version is another one, and refuses. Who asks is read from the connection.
    func connect(to socket: String, helper: String, reply: @escaping @Sendable (Bool) -> Void)
}

/// Which programs talk to each other: those with the team of this program and one of the names of Che VPN.
package enum CodeRule {
    package static let login = "org.psychquant.che-vpn.login"
    package static let tunnel = "org.psychquant.che-vpn.tunnel"

    static func rule(team: String, identifier: String) -> String {
        "anchor apple generic and certificate leaf[subject.OU] = \"\(team)\" and identifier \"\(identifier)\""
    }

    /// The rule for the other program of Che VPN. Nil when this one is none of them, or has no signature of a
    /// developer, as after a plain `make install`: then nobody could be told apart.
    package static func sibling(_ identifier: String) -> String? { sibling(identifier, team: ownTeam()) }

    static func sibling(_ identifier: String, team: String?) -> String? {
        guard let team, team.wholeMatch(of: /[A-Z0-9]{10}/) != nil else { return nil }
        return rule(team: team, identifier: identifier)
    }

    private static func ownTeam() -> String? {
        var code: SecCode?
        var file: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
            SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
            SecCodeCopySigningInformation(file, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
            let values = info as? [CFString: Any], let name = values[kSecCodeInfoIdentifier] as? String,
            [login, tunnel].contains(name)
        else { return nil }
        return values[kSecCodeInfoTeamIdentifier] as? String
    }
}

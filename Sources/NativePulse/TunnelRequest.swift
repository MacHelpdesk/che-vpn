import Foundation
import Security

/// What the sign-in program asks the background service for, over XPC. There is nothing else to ask for.
@objc(CheVPNTunnelServing) package protocol TunnelServing {
    /// `channel` is one end of the channel over which the sign-in program gives the network settings. `helper` is the
    /// tunnel program it expects: a service of another version is another one, and refuses. Who asks is read from the
    /// connection. The answer is the number of a `TunnelAnswer`.
    func connect(over channel: FileHandle, helper: String, reply: @escaping @Sendable (Int) -> Void)
    /// Whether a connection is there. It would end when the service is registered again or removed.
    func isBusy(reply: @escaping @Sendable (Bool) -> Void)
}

package enum TunnelAnswer: Int, Sendable {
    case taken, refused
    /// Refused, and a connection is there that would end with the service.
    case busy
}

/// Which programs talk to each other: those with the team of this program and one of the names of Che VPN.
package enum CodeRule {
    package static let login = "org.psychquant.che-vpn.login"
    package static let tunnel = "org.psychquant.che-vpn.tunnel"
    package static let engine = "org.psychquant.che-vpn.wireguard"

    /// Whether the program that runs under this number satisfies the rule. Not the file: another one can be put there.
    package static func isRunning(_ process: pid_t, _ rule: String) -> Bool {
        var code: SecCode?
        var requirement: SecRequirement?
        guard
            SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid: process] as CFDictionary, [], &code) == errSecSuccess,
            let code, SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess, let requirement
        else { return false }
        return SecCodeCheckValidity(code, [], requirement) == errSecSuccess
    }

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

    private static func ownTeam() -> String? { ownTeam(as: [login, tunnel]) }

    /// The team that signed this program, when it is one of `names`. What a signature says is read from the file, and the
    /// person's account can put another file there after the start. So the system is asked whether the program that runs
    /// is one of that team and that name.
    static func ownTeam(as names: [String]) -> String? {
        var code: SecCode?
        var file: SecStaticCode?
        var info: CFDictionary?
        var rule: SecRequirement?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
            SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
            SecCodeCopySigningInformation(file, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
            let values = info as? [CFString: Any], let name = values[kSecCodeInfoIdentifier] as? String,
            names.contains(name), let team = values[kSecCodeInfoTeamIdentifier] as? String,
            let text = sibling(name, team: team),
            SecRequirementCreateWithString(text as CFString, [], &rule) == errSecSuccess, let rule,
            SecCodeCheckValidity(code, [], rule) == errSecSuccess
        else { return nil }
        return team
    }
}

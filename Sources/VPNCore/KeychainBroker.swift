import CryptoKit
import Foundation
import Security

package enum CredentialState: String, Sendable {
    case available, missing, incomplete, inaccessible, unavailable, cancelled
}

package struct KeychainBroker: Sendable {
    typealias Runner = @Sendable ([String]) throws -> Int32
    let run: Runner
    init(run: @escaping Runner = KeychainBroker.signedTool) { self.run = run }
    static func signedTool(_ args: [String]) throws -> Int32 {
        guard getuid() != 0, getuid() == geteuid() else { throw VPNError.unavailable }
        let candidate = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("bin/che-keychain").resolvingSymlinksInPath()
        guard FileManager.default.isExecutableFile(atPath: candidate.path) else { throw VPNError.unavailable }
        let policy = """
            anchor apple generic and identifier "CheKeychain" and
            certificate 1[field.1.2.840.113635.100.6.2.6] exists and
            certificate leaf[field.1.2.840.113635.100.6.1.13] exists and
            certificate leaf[subject.OU] = "6W377FS7BS"
            """
        let flags = SecCSFlags(rawValue: 0)
        var app: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(candidate as CFURL, flags, &app) == errSecSuccess, let app,
            SecRequirementCreateWithString(policy as CFString, flags, &requirement) == errSecSuccess,
            let requirement,
            SecStaticCodeCheckValidity(app, flags, requirement) == errSecSuccess
        else { throw VPNError.unavailable }
        let process = Process()
        process.executableURL = candidate
        process.arguments = args
        let permitted = ["HOME", "TMPDIR", "USER", "LOGNAME", "LANG", "__CF_USER_TEXT_ENCODING"]
        process.environment = ProcessInfo.processInfo.environment.filter { permitted.contains($0.key) }
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationReason == .exit else { throw VPNError.unavailable }
        return process.terminationStatus
    }

    /// The random profile identifier separates accounts even when two VPNs share a portal.
    /// A change to the configured URL must not silently reuse the previous pair.
    package static func service(_ entry: Endpoint) -> String {
        let binding = SHA256.hash(data: Data(entry.url.absoluteString.utf8)).prefix(6)
            .map { String(format: "%02x", $0) }.joined()
        return "org.psychquant.che-vpn.\(entry.id).\(binding)"
    }

    package static func verifiedPair(_ entry: Endpoint) -> CredentialState { KeychainBroker().status(entry) }

    func status(_ entry: Endpoint) -> CredentialState {
        do {
            let codes = try ["username", "password"].map {
                try run(["has", "--service", Self.service(entry), "--account", $0, "--non-empty"])
            }
            if codes == [0, 0] { return .available }
            if codes == [1, 1] { return .missing }
            if codes.contains(3) { return .inaccessible }
            if !codes.allSatisfy({ (0...2).contains($0) }) { return .unavailable }
            return .incomplete
        } catch { return .unavailable }
    }

    func save(_ entry: Endpoint, slot: Int) -> CredentialState {
        let previous = status(entry)
        guard previous == .missing else { return previous }
        do {
            let code = try run([
                "set-pair", "--service", Self.service(entry),
                "--visible-account", "username", "--secure-account", "password",
                "--visible-label", "VPN 帳號", "--secure-label", "VPN 密碼",
                "--title", "Che VPN · 第 \(slot) 組",
                "--explain", "請核對服務識別碼。只儲存帳號和固定密碼到本機登入鑰匙圈，請勿填入一次性驗證碼。",
            ])
            switch code {
            case 0: return status(entry)
            case 2: return .cancelled
            case 3, 4: return .inaccessible
            default: return .unavailable
            }
        } catch { return .unavailable }
    }
}

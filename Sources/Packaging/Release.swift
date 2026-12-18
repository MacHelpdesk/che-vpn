import CryptoKit
import Foundation

/// The archive of a release, as the launcher of the plugin (plugin/scripts/serve.sh) accepts it: `che-vpn` and
/// `Che VPN.app` at the top, each program signed under its own name with the Developer ID of the publisher, and
/// notarized.
package enum Release {
    package static let team = "6W377FS7BS"

    package static func name(_ version: String) -> String { "che-vpn-\(version)-macos.zip" }

    package static func version(_ root: URL) throws -> String {
        let data = try Data(contentsOf: Layout.application(root).appendingPathComponent("Contents/Info.plist"))
        let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        guard let version = info?["CFBundleShortVersionString"] as? String,
            version.wholeMatch(of: /[0-9]+\.[0-9]+\.[0-9]+/) != nil
        else { throw Refusal("應用程式沒有三段數字的版本。") }
        return version
    }

    /// The contents of `root` at the top of the archive, without attributes of this Mac.
    package static func pack(_ root: URL, to archive: URL) throws {
        try? FileManager.default.removeItem(at: archive)
        try Tool.run("/usr/bin/ditto", ["-c", "-k", "--norsrc", "--noextattr", "--noqtn", root.path, archive.path])
    }

    /// The names the launcher accepts: only the two items, and no way out of the directory.
    package static func accepted(names: [String]) -> Bool {
        let allowed = /che-vpn|Che VPN\.app(\/[A-Za-z0-9._+-][A-Za-z0-9 ._+-]*)*\/?/
        let folded = names.map { ($0.hasSuffix("/") ? String($0.dropLast()) : $0).lowercased() }
        return !names.isEmpty && Set(folded).count == folded.count
            && names.allSatisfy { name in
                name.wholeMatch(of: allowed) != nil && !name.hasPrefix("/")
                    && !name.split(separator: "/", omittingEmptySubsequences: false).contains { $0 == "." || $0 == ".." }
            }
    }

    package static func names(in archive: URL) throws -> [String] {
        try Tool.run("/usr/bin/zipinfo", ["-1", archive.path]).text.split(separator: "\n").map(String.init)
    }

    /// The requirement the launcher states for each program.
    package static func requirement(_ identifier: String, team: String = team) -> String {
        "=anchor apple generic and identifier \"\(identifier)\""
            + " and certificate 1[field.1.2.840.113635.100.6.2.6] exists"
            + " and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
            + " and certificate leaf[subject.OU] = \"\(team)\""
    }

    /// Signed by the publisher, each program under its own name. The same commands as the launcher runs.
    package static func verifySigned(_ root: URL, team: String = team) throws {
        let app = Layout.application(root)
        let items = [
            (root.appendingPathComponent("che-vpn"), Identity.cli), (app, Identity.login),
            (app.appendingPathComponent("Contents/MacOS/che-vpn-tunnel"), Identity.tunnel),
        ]
        for (item, identifier) in items {
            try Tool.run(
                "/usr/bin/codesign", ["--verify", "--strict", "--deep", "-R", requirement(identifier, team: team), item.path])
        }
    }

    package static func verifyNotarized(_ root: URL) throws {
        for item in [root.appendingPathComponent("che-vpn"), Layout.application(root)] {
            try Tool.run("/usr/bin/codesign", ["--verify", "--strict", "--check-notarization", "-R", "=notarized", item.path])
        }
    }

    /// Unpacks the archive as it will be downloaded and checks what the launcher checks.
    package static func verify(archive: URL, version: String, team: String = team) throws {
        guard accepted(names: try names(in: archive)) else { throw Refusal("發布檔裡有啟動程式不接受的名稱。") }
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-release-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        try Tool.run("/usr/bin/unzip", ["-q", archive.path, "-d", scratch.path])
        guard try self.version(scratch) == version else { throw Refusal("發布檔裡的版本不是 \(version)。") }
        try BundleCheck.run(scratch)
        try verifySigned(scratch, team: team)
        try verifyNotarized(scratch)
    }

    package static func digest(_ file: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: file)).map { String(format: "%02x", $0) }.joined()
    }

    /// Signs with the Developer ID and writes the archive that is sent to the notary service. Nothing leaves this
    /// Mac here, apart from the time stamp codesign asks Apple for.
    package static func sign(project: URL, products: URL, identity: String, team: String = team) throws -> URL {
        let files = FileManager.default
        let work = project.appendingPathComponent(".build/release-work")
        try? files.removeItem(at: work)
        let root = work.appendingPathComponent("package")
        try files.createDirectory(at: work, withIntermediateDirectories: true)
        try Layout.assemble(project: project, products: products, into: root, signing: .developerID(identity))
        for program in ["che-vpn", "che-vpn-login", "che-vpn-tunnel"] {
            let path = program == "che-vpn" ? root.appendingPathComponent(program)
                : Layout.application(root).appendingPathComponent("Contents/MacOS").appendingPathComponent(program)
            let parts = try Tool.run("/usr/bin/lipo", ["-archs", path.path]).text.split(whereSeparator: \.isWhitespace)
            guard Set(parts.map(String.init)) == ["arm64", "x86_64"] else {
                throw Refusal("\(program) 不是 arm64 加 x86_64 的通用執行檔。請用 make release-signed 建置。")
            }
        }
        try BundleCheck.run(root)
        if identity != "-" { try verifySigned(root, team: team) }
        try pack(root, to: work.appendingPathComponent("submission.zip"))
        return work
    }

    /// Sends the archive to the notary service of Apple and waits for the answer. This uploads the programs.
    package static func notarize(work: URL, profile: String) throws {
        let answer = try Tool.result(
            "/usr/bin/xcrun",
            ["notarytool", "submit", work.appendingPathComponent("submission.zip").path, "--keychain-profile", profile, "--wait"],
            limit: 3600)
        guard answer.status == 0, answer.text.contains("status: Accepted") else {
            throw Refusal("公證沒有通過。\n" + answer.text + answer.messages)
        }
    }

    /// Attaches the ticket to the application, packs again, and checks the archive that will be published.
    package static func finish(project: URL, work: URL, team: String = team) throws -> URL {
        let root = work.appendingPathComponent("package")
        try Tool.run("/usr/bin/xcrun", ["stapler", "staple", Layout.application(root).path])
        let version = try self.version(root)
        let output = project.appendingPathComponent(".build/dist")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let archive = output.appendingPathComponent(name(version))
        try pack(root, to: archive)
        try verify(archive: archive, version: version, team: team)
        try Data((try digest(archive) + "  " + archive.lastPathComponent + "\n").utf8)
            .write(to: output.appendingPathComponent(archive.lastPathComponent + ".sha256"))
        return archive
    }
}

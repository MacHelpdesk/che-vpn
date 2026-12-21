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

    /// For the tools that read the archive: none of the person's own settings for them, as in the launcher.
    static let plain = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]

    package static func names(in archive: URL) throws -> [String] {
        try Tool.run("/usr/bin/zipinfo", ["-1", archive.path], environment: plain).text
            .split(separator: "\n").map(String.init)
    }

    /// True when the directory holds only files and directories: no link, and nothing else.
    package static func plainItems(_ root: URL) throws -> Bool {
        let found = FileManager.default.enumerator(atPath: root.path)
        while let name = found?.nextObject() as? String {
            let kind = try FileManager.default.attributesOfItem(atPath: root.path + "/" + name)[.type] as? FileAttributeType
            if kind != .typeRegular && kind != .typeDirectory { return false }
        }
        return true
    }

    /// The architectures of a program.
    package static func architectures(_ program: URL) throws -> Set<String> {
        Set(try Tool.run("/usr/bin/lipo", ["-archs", program.path]).text.split(whereSeparator: \.isWhitespace).map(String.init))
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

    /// Unpacks the archive as it will be downloaded and hands on the directory. Nothing in it is run here.
    static func unpacked(_ archive: URL, _ body: (URL) throws -> Void) throws {
        guard accepted(names: try names(in: archive)) else { throw Refusal("發布檔裡有啟動程式不接受的名稱。") }
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-release-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: scratch, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: scratch) }
        try Tool.run("/usr/bin/unzip", ["-q", archive.path, "-d", scratch.path], environment: plain)
        guard try plainItems(scratch) else { throw Refusal("發布檔裡有連結或其他不是檔案的項目。") }
        try body(scratch)
    }

    /// Checks an archive as it will be downloaded. Needs the network, but no certificate: a published release can be
    /// checked by anybody.
    package static func verify(
        archive: URL, version: String, signed: (URL) throws -> Void = { try verifySigned($0) },
        notarized: (URL) throws -> Void = verifyNotarized
    ) throws {
        try unpacked(archive) { root in
            guard try self.version(root) == version else { throw Refusal("發布檔裡的版本不是 \(version)。") }
            // Who signed it comes first: nothing in it is run before that, as in the launcher.
            try signed(root)
            try notarized(root)
            try BundleCheck.run(root)
        }
    }

    package static func digest(_ file: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: file)).map { String(format: "%02x", $0) }.joined()
    }

    /// Signs with the Developer ID and writes the archive that is sent to the notary service. Nothing leaves this
    /// Mac here, apart from the time stamp codesign asks Apple for.
    package static func sign(project: URL, products: URL, identity: String, team: String = team) throws -> URL {
        let files = FileManager.default
        // Before anything is signed: a time stamp is not asked for programs that cannot be released.
        for program in ["che-vpn", "che-vpn-login", "che-vpn-tunnel"] {
            guard try architectures(products.appendingPathComponent(program)) == ["arm64", "x86_64"] else {
                throw Refusal("\(program) 不是 arm64 加 x86_64 的通用執行檔。請用 make release-sign 建置。")
            }
        }
        let work = project.appendingPathComponent(".build/release-work")
        try? files.removeItem(at: work)
        let root = work.appendingPathComponent("package")
        try files.createDirectory(at: work, withIntermediateDirectories: true)
        try Layout.assemble(project: project, products: products, into: root, signing: .developerID(identity))
        try BundleCheck.run(root)
        // "-" signs for this Mac only, to try this step without the certificate. Such a layout is no release, and
        // both steps that follow refuse it.
        if identity != "-" { try verifySigned(root, team: team) }
        try pack(root, to: work.appendingPathComponent("submission.zip"))
        return work
    }

    /// Uploads the programs to the notary service of Apple and waits for the answer.
    package static func submit(_ archive: URL, profile: String) throws -> Tool.Output {
        try Tool.result(
            "/usr/bin/xcrun", ["notarytool", "submit", archive.path, "--keychain-profile", profile, "--wait"], limit: 3600)
    }

    /// Has the archive notarized. What would be sent is unpacked and checked first: programs that the publisher did
    /// not sign never leave this Mac. The tests stand in for the publisher and for Apple.
    package static func notarize(
        work: URL, profile: String, signed: (URL) throws -> Void = { try verifySigned($0) },
        submit: (URL, String) throws -> Tool.Output = Release.submit
    ) throws {
        // A copy of its own: what is checked is what is sent, also when the program that uploads it lives longer than
        // this one and its lock.
        let own = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-submission-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: own, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: own) }
        let archive = own.appendingPathComponent("submission.zip")
        // The bytes, not a copy of what may be a link.
        try Data(contentsOf: work.appendingPathComponent("submission.zip")).write(to: archive)
        try unpacked(archive, signed)
        let answer = try submit(archive, profile)
        guard answer.status == 0, accepted(answer: answer.text) else {
            throw Refusal("公證沒有通過。\n" + answer.text + answer.messages)
        }
    }

    /// What notarytool prints for an archive that passed.
    package static func accepted(answer: String) -> Bool {
        answer.split(separator: "\n").contains { $0.trimmingCharacters(in: .whitespaces) == "status: Accepted" }
    }

    package static func staple(_ app: URL) throws {
        try Tool.run("/usr/bin/xcrun", ["stapler", "staple", app.path])
    }

    /// Attaches the ticket to the application, packs again, and checks the archive that will be published. Only one
    /// that passed gets the name of a release and comes into the directory of the releases. The tests stand in for
    /// Apple.
    package static func finish(
        project: URL, work: URL, staple: (URL) throws -> Void = Release.staple,
        check: (URL, String) throws -> Void = { try verify(archive: $0, version: $1) }
    ) throws -> URL {
        let root = work.appendingPathComponent("package")
        try staple(Layout.application(root))
        let version = try self.version(root)
        // Under a name of its own: a tool that a killed step left running writes to another one.
        let archive = work.appendingPathComponent("unchecked-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: archive) }
        try pack(root, to: archive)
        try check(archive, version)
        return try publish(archive, as: name(version), into: project.appendingPathComponent(".build/dist"))
    }

    /// Moves an archive that passed into the directory of the releases, with its SHA-256 beside it. The sum of an
    /// earlier archive goes first and the new one comes last: at no moment does one lie beside another archive. When the
    /// archive cannot take its place, the earlier pair is there again.
    static func publish(_ archive: URL, as name: String, into output: URL) throws -> URL {
        let files = FileManager.default
        try files.createDirectory(at: output, withIntermediateDirectories: true)
        let target = output.appendingPathComponent(name)
        let sum = output.appendingPathComponent(name + ".sha256")
        let own = "." + name + "." + UUID().uuidString
        let before = output.appendingPathComponent(own + ".before")
        let next = output.appendingPathComponent(own + ".next")
        defer { for item in [before, next] { try? files.removeItem(at: item) } }
        // Everything that can go wrong with the new sum goes wrong here, while nothing has changed.
        try Data((try digest(archive) + "  " + name + "\n").utf8).write(to: next)
        let kept = rename(sum.path, before.path) == 0
        guard kept || errno == ENOENT else { throw Refusal("無法換掉 \(sum.path)") }
        guard rename(archive.path, target.path) == 0 else {
            if kept { _ = rename(before.path, sum.path) }
            throw Refusal("無法放到 \(target.path)")
        }
        guard rename(next.path, sum.path) == 0 else { throw Refusal("無法寫出 \(sum.path)") }
        return target
    }

    /// Runs one step of a release while no other one runs in the same project. They share a directory, and what one
    /// has just checked must not be exchanged by another before it is sent or published.
    package static func alone<T>(in project: URL, _ step: () throws -> T) throws -> T {
        let build = project.appendingPathComponent(".build")
        try FileManager.default.createDirectory(at: build, withIntermediateDirectories: true)
        let lock = open(build.appendingPathComponent(".che-vpn-release.lock").path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard lock >= 0 else { throw Refusal("無法鎖定發版的工作目錄。") }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw Refusal("另一個發版的步驟正在執行，請等它結束再試。") }
        return try step()
    }
}

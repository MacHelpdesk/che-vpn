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
        let own = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-release-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: own, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: own) }
        // One copy for both tools that read it.
        let copy = own.appendingPathComponent("release.zip")
        guard let bytes = try? Data(contentsOf: archive) else { throw Refusal("無法讀取 \(archive.path)") }
        try bytes.write(to: copy)
        guard accepted(names: try names(in: copy)) else { throw Refusal("發布檔裡有啟動程式不接受的名稱。") }
        let scratch = own.appendingPathComponent("contents")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
        try Tool.run("/usr/bin/unzip", ["-q", copy.path, "-d", scratch.path], environment: plain)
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

    /// Puts an archive that passed, with its SHA-256 beside it, in the place of an earlier pair. The earlier sum goes
    /// first and the new one comes last: at no moment does one lie beside another archive. When a step fails, the
    /// earlier pair is there again.
    static func publish(_ archive: URL, as name: String, into output: URL) throws -> URL {
        let files = FileManager.default
        let target = output.appendingPathComponent(name)
        let sum = output.appendingPathComponent(name + ".sha256")
        func move(_ from: URL, to: URL) -> Bool { rename(from.path, to.path) == 0 }
        func kind(_ item: URL) -> FileAttributeType? {
            (try? files.attributesOfItem(atPath: item.path))?[.type] as? FileAttributeType
        }
        for item in [target, sum] where kind(item) != nil && kind(item) != .typeRegular {
            throw Refusal("保留原有項目，未覆寫 \(item.path)")
        }
        // Everything new is written on the disk of the output before anything there changes.
        let own = output.appendingPathComponent("." + name + "." + UUID().uuidString)
        try files.createDirectory(at: own, withIntermediateDirectories: true)
        var tidy = true
        defer { if tidy { try? files.removeItem(at: own) } }
        let new = ["archive", "sum"].map { own.appendingPathComponent($0) }
        let old = ["archive.before", "sum.before"].map { own.appendingPathComponent($0) }
        try files.copyItem(at: archive, to: new[0])
        try Data((try digest(new[0]) + "  " + name + "\n").utf8).write(to: new[1])
        let hadSum = move(sum, to: old[1])
        let hadArchive = move(target, to: old[0])
        // What could not be moved away is still there, and stops this.
        if kind(sum) == nil, kind(target) == nil, move(new[0], to: target), move(new[1], to: sum) { return target }
        if hadArchive { tidy = move(old[0], to: target) } else if kind(new[0]) == nil { try? files.removeItem(at: target) }
        if hadSum, tidy { tidy = move(old[1], to: sum) }
        throw Refusal(tidy ? "無法放到 \(target.path)，原有的檔案沒有改變。" : "無法放到 \(target.path)，原有的檔案在 \(own.path)。")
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

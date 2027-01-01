import CryptoKit
import Foundation
import Installing

/// The archive of a release, as the launcher of the plugin (plugin/scripts/serve.sh) accepts it: `Che VPN.app` at the
/// top, each program in it signed under its own name with the Developer ID of the publisher, and the application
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

    /// The names the launcher accepts: only the application, and no way out of the directory.
    package static func accepted(names: [String]) -> Bool {
        let allowed = /Che VPN\.app(\/[A-Za-z0-9._+-][A-Za-z0-9 ._+-]*)*\/?/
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
        lines(try Tool.run("/usr/bin/zipinfo", ["-1", archive.path], environment: plain).text)
    }
    /// Each line ends with a newline. An empty one is a name as well, and one the launcher does not accept.
    static func lines(_ text: String) -> [String] {
        (text.hasSuffix("\n") ? text.dropLast() : text[...])
            .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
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
            (Layout.command(root), Identity.cli), (app, Identity.login),
            (app.appendingPathComponent("Contents/MacOS/che-vpn-tunnel"), Identity.tunnel),
            (app.appendingPathComponent("Contents/MacOS").appendingPathComponent(Layout.engine), Identity.engine),
        ]
        for (item, identifier) in items {
            try Tool.run(
                "/usr/bin/codesign", ["--verify", "--strict", "--deep", "-R", requirement(identifier, team: team), item.path])
        }
    }

    package static func verifyNotarized(_ root: URL) throws {
        // The programs one by one as well: the application says of them only who made them.
        let app = Layout.application(root)
        let programs = ["Contents/MacOS/che-vpn-tunnel", "Contents/MacOS/" + Layout.engine, Installer.command].map { app.appendingPathComponent($0) }
        for item in [app] + programs {
            try Tool.run("/usr/bin/codesign", ["--verify", "--strict", "--check-notarization", "-R", "=notarized", item.path])
        }
    }

    /// The same check for an archive that Apple has just accepted. It asks Apple also when the ticket is attached, and
    /// there the ticket can be missing for some minutes after the answer.
    package static func awaitNotarized(
        _ root: URL, every interval: TimeInterval = 30, patience: TimeInterval = 900,
        check: (URL) throws -> Void = verifyNotarized, clock: Clock = Clock()
    ) throws {
        let end = clock.now() + patience
        var told = false
        while true {
            do { return try check(root) } catch let refusal as Refusal {
                let (each, most) = (Int(interval), Int(patience / 60))
                guard clock.now() < end else {
                    throw Refusal("等了 \(most) 分鐘，還是查不到公證。確認網路之後，可以再執行一次 make release-finish。\n" + refusal.description)
                }
                if !told {
                    clock.say(
                        "還不能確認公證：\(refusal.description.trimmingCharacters(in: .whitespacesAndNewlines))\n"
                            + "公證剛通過時，要過幾分鐘才查得到。每 \(each) 秒再查一次，最多等 \(most) 分鐘。")
                    told = true
                }
                clock.sleep(interval)
            }
        }
    }

    /// The time, and what is said while it passes. The tests have their own.
    package struct Clock {
        var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
        var sleep: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }
        var say: (String) -> Void = { FileHandle.standardError.write(Data(($0 + "\n").utf8)) }
        package init() {}
    }

    /// Hands on a copy of the archive that nothing else can reach. The bytes, not a copy of what may be a link.
    static func copied(_ archive: URL, _ body: (URL) throws -> Void) throws {
        let own = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-archive-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: own, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: own) }
        let copy = own.appendingPathComponent(archive.lastPathComponent)
        guard let bytes = try? Data(contentsOf: archive) else { throw Refusal("無法讀取 \(archive.path)") }
        try bytes.write(to: copy)
        try body(copy)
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
        try copied(archive) { copy in
            try unpacked(copy) { root in
                guard try self.version(root) == version else { throw Refusal("發布檔裡的版本不是 \(version)。") }
                // Who signed it comes first: nothing in it is run before that, as in the launcher.
                try signed(root)
                try notarized(root)
                try BundleCheck.run(root)
            }
        }
    }

    package static func digest(_ file: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: file)).map { String(format: "%02x", $0) }.joined()
    }

    /// Signs with the Developer ID and writes the archive that is sent to the notary service. Nothing leaves this
    /// Mac here, apart from the time stamp codesign asks Apple for.
    package static func sign(
        project: URL, products: URL, identity: String, team: String = team, check: (URL) throws -> Void = BundleCheck.run
    ) throws -> URL {
        let files = FileManager.default
        // Before anything is signed: a time stamp is not asked for programs that cannot be released.
        for program in ["che-vpn", "che-vpn-login", "che-vpn-tunnel", Layout.engine] {
            guard try architectures(products.appendingPathComponent(program)) == ["arm64", "x86_64"] else {
                throw Refusal("\(program) 不是 arm64 加 x86_64 的通用執行檔。請用 make release-sign 建置。")
            }
        }
        let build = project.appendingPathComponent(".build")
        let work = build.appendingPathComponent("release-work")
        try? files.removeItem(at: work)
        for left in (try? files.contentsOfDirectory(atPath: build.path)) ?? [] where left.hasPrefix("release-work-") {
            try? files.removeItem(at: build.appendingPathComponent(left))
        }
        // Under a name of its own until it is complete: a codesign that a killed step left running works on another one.
        let own = build.appendingPathComponent("release-work-\(UUID().uuidString)")
        defer { try? files.removeItem(at: own) }
        let root = own.appendingPathComponent("package")
        try files.createDirectory(at: own, withIntermediateDirectories: true)
        try Layout.assemble(project: project, products: products, into: root, signing: .developerID(identity))
        try check(root)
        // "-" signs for this Mac only, to try this step without the certificate. Such a layout is no release, and
        // both steps that follow refuse it.
        if identity != "-" { try verifySigned(root, team: team) }
        try pack(root, to: own.appendingPathComponent("submission.zip"))
        try files.moveItem(at: own, to: work)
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
        // What is checked is what is sent, also when the program that uploads it lives longer than this one and its lock.
        try copied(work.appendingPathComponent("submission.zip")) { archive in
            try unpacked(archive, signed)
            let answer = try submit(archive, profile)
            guard answer.status == 0, accepted(answer: answer.text) else {
                throw Refusal("公證沒有通過。\n" + answer.text + answer.messages)
            }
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
        signed: (URL) throws -> Void = { try verifySigned($0) }, notarized: (URL) throws -> Void = verifyNotarized,
        clock: Clock = Clock(), check: ((URL, String) throws -> Void)? = nil
    ) throws -> URL {
        let made = work.appendingPathComponent("package")
        let version = try self.version(made)
        let output = project.appendingPathComponent(".build/dist")
        try isFree(name(version), in: output)
        // In a directory of its own: a tool that a killed step left running writes to another one.
        let own = work.appendingPathComponent("finish-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: own) }
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: false)
        let root = own.appendingPathComponent("package")
        try FileManager.default.copyItem(at: made, to: root)
        try staple(Layout.application(root))
        let archive = own.appendingPathComponent("unchecked.zip")
        try pack(root, to: archive)
        if let check { try check(archive, version) } else {
            try verify(
                archive: archive, version: version, signed: signed,
                notarized: { try awaitNotarized($0, check: notarized, clock: clock) })
        }
        return try publish(archive, as: name(version), into: output)
    }

    /// Refuses when something is where the archive of this version or its sum would go. An earlier release is never
    /// exchanged here: a sum would for a moment lie beside another archive, and there would be a pair to put back.
    static func isFree(_ name: String, in output: URL) throws {
        for item in [name, name + ".sha256"].map({ output.appendingPathComponent($0) }) {
            var info = stat()
            if lstat(item.path, &info) == 0 { throw Refusal("\(item.path) 已經存在，沒有覆寫。請先移走再試。") }
            guard errno == ENOENT else { throw Refusal("無法確認 \(item.path)") }
        }
    }

    /// Puts an archive that passed, with its SHA-256 beside it, into the directory of the releases. When the sum cannot
    /// follow the archive, the archive is taken away again.
    static func publish(_ archive: URL, as name: String, into output: URL) throws -> URL {
        let files = FileManager.default
        try files.createDirectory(at: output, withIntermediateDirectories: true)
        let target = output.appendingPathComponent(name)
        let sum = output.appendingPathComponent(name + ".sha256")
        // Written on the disk of the output first, and put in place under their names only when those are free.
        let own = "." + name + "." + UUID().uuidString
        let new = [own, own + ".sha256"].map { output.appendingPathComponent($0) }
        defer { for item in new { unlink(item.path) } }
        try files.copyItem(at: archive, to: new[0])
        try Data((try digest(new[0]) + "  " + name + "\n").utf8).write(to: new[1])
        try isFree(name, in: output)
        guard renamex_np(new[0].path, target.path, UInt32(RENAME_EXCL)) == 0 else { throw Refusal("無法放到 \(target.path)") }
        guard renamex_np(new[1].path, sum.path, UInt32(RENAME_EXCL)) == 0 else {
            guard unlink(target.path) == 0 else {
                throw Refusal("無法放到 \(sum.path)，也無法收回 \(target.path)。這個檔案沒有摘要，請移走再試。")
            }
            throw Refusal("無法放到 \(sum.path)")
        }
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

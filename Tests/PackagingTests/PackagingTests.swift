import Foundation
import Testing

@testable import Installing
@testable import Packaging

private let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

/// A directory of its own for one test.
private final class Scratch {
    let url: URL
    init() throws {
        // Without a link in the path: links are compared as they are written.
        url = URL(fileURLWithPath: "/private/tmp/che-vpn-packaging-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: url) }
    func directory(_ name: String) throws -> URL {
        let made = url.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        return made
    }
    func remains(_ name: String) -> Bool { FileManager.default.fileExists(atPath: url.appendingPathComponent(name).path) }
}

private final class ThisBuild {}
/// Where the programs of this build are: beside the tests that run now, whatever the configuration.
private let built = Bundle(for: ThisBuild.self).bundleURL.deletingLastPathComponent()

/// The sources that packaging asks for, without their contents, and older than any program.
private func project(_ scratch: Scratch) throws -> URL {
    let files = FileManager.default
    let project = try scratch.directory("project")
    for module in Set(Layout.programs.values.joined()) {
        let source = try scratch.directory("project/" + module).appendingPathComponent("a.swift")
        try Data().write(to: source)
        try files.setAttributes([.modificationDate: Date(timeIntervalSince1970: 0)], ofItemAtPath: source.path)
    }
    _ = try scratch.directory("project/Resources")
    for item in ["Resources/CheVPN.icns", "LICENSE"] {
        try files.copyItem(at: repository.appendingPathComponent(item), to: project.appendingPathComponent(item))
    }
    try pinned(project, ["Alpha": ["LICENSE": "The licence of Alpha"]])
    try required(project, "require example.org/one v1.0.0\n", ["example.org/one@v1.0.0": ["LICENSE": "The licence of one"]])
    return project
}

/// Writes the list of the Go modules, and puts their sources where Go does.
private func required(_ project: URL, _ list: String, _ modules: [String: [String: String]]) throws {
    let files = FileManager.default
    var texts = ["wireguard/go.mod": list, "Resources/notices/go/LICENSE": "The licence of Go"]
    for (module, files) in modules { for (file, text) in files { texts[".build/go/pkg/mod/\(module)/\(file)"] = text } }
    for (file, text) in texts {
        let target = project.appendingPathComponent(file)
        try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: target)
        try files.setAttributes([.modificationDate: Date(timeIntervalSince1970: 0)], ofItemAtPath: target.path)
    }
}

/// Pins packages with these files, and puts their sources where SwiftPM does.
private func pinned(_ project: URL, _ packages: [String: [String: String]]) throws {
    let revision = String(repeating: "a", count: 40)
    var pins: [[String: Any]] = []
    for (name, files) in packages {
        pins.append([
            "identity": name.lowercased(), "location": "https://example.org/someone/\(name).git",
            "state": ["revision": revision, "version": "1.2.3"],
        ])
        for (file, text) in files.merging([".git/HEAD": revision + "\n"], uniquingKeysWith: { $1 }) {
            let target = project.appendingPathComponent(".build/checkouts/\(name)/\(file)")
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: target)
        }
    }
    try JSONSerialization.data(withJSONObject: ["pins": pins, "version": 3])
        .write(to: project.appendingPathComponent("Package.resolved"))
}

/// A layout whose four programs only leave the file `ran` behind when they are run. Signed like a release, but for this
/// Mac only.
private func markedLayout(_ scratch: Scratch, signing: Signing = .local) throws -> URL {
    let products = try markedPrograms(scratch)
    let root = scratch.url.appendingPathComponent("package")
    try Layout.assemble(project: try project(scratch), products: products, into: root, signing: signing)
    // Assembling asks che-vpn for its version.
    try FileManager.default.removeItem(at: scratch.url.appendingPathComponent("ran"))
    return root
}
private func markedPrograms(_ scratch: Scratch, for kinds: [String] = []) throws -> URL {
    let source = scratch.url.appendingPathComponent("marked.c")
    try Data(
        """
        #include <stdio.h>
        int main(void) {
            FILE *file = fopen("\(scratch.url.path)/ran", "w");
            if (file) fclose(file);
            puts("che-vpn 9.8.7");
            return 0;
        }
        """.utf8
    ).write(to: source)
    let products = try scratch.directory("products")
    for program in Layout.programs.keys {
        try Tool.run("/usr/bin/cc", kinds.flatMap { ["-arch", $0] } + ["-o", products.appendingPathComponent(program).path, source.path])
    }
    return products
}

/// What codesign says about the signature of an item.
private func signature(_ item: URL) throws -> String {
    try Tool.run("/usr/bin/codesign", ["--display", "--verbose=4", item.path]).messages
}

// spectra-scenario: packaging / The programs are staged
// spectra-scenario: packaging / The programs are staged / what is staged
// spec-example: packaging / what is staged
@Test func theProgramsAreStagedCheckedAndInstalled() throws {
    let scratch = try Scratch()
    let files = FileManager.default
    let project = try project(scratch)
    // The real programs: the check runs them.
    let artifact = try Layout.stage(project: project, products: built)
    #expect(Links.isBuild(artifact.lastPathComponent))
    #expect(artifact.lastPathComponent == "che-vpn-build-" + (try Layout.digest(artifact)))
    let build = project.appendingPathComponent(".build")
    #expect(try files.destinationOfSymbolicLink(atPath: build.path + "/package") == artifact.path)
    #expect(Set(try files.contentsOfDirectory(atPath: build.path)) == ["checkouts", "go", "package", artifact.lastPathComponent])
    let app = "Che VPN.app/Contents/"
    let parts = try files.subpathsOfDirectory(atPath: artifact.path).filter {
        var directory: ObjCBool = false
        return files.fileExists(atPath: artifact.path + "/" + $0, isDirectory: &directory) && !directory.boolValue
    }
    #expect(
        Set(parts) == [
            app + "Helpers/che-vpn", app + "Info.plist", app + "MacOS/che-vpn-login", app + "MacOS/che-vpn-tunnel",
            app + "MacOS/che-vpn-wireguard", app + "Resources/CheVPN.icns", app + "Resources/LICENSE", app + "Resources/THIRD-PARTY-NOTICES.txt",
            app + "Library/LaunchDaemons/org.psychquant.che-vpn.service.plist", app + "_CodeSignature/CodeResources",
        ])
    #expect(
        try Data(contentsOf: artifact.appendingPathComponent(app + "Resources/LICENSE"))
            == Data(contentsOf: repository.appendingPathComponent("LICENSE")))
    #expect(
        try String(contentsOf: artifact.appendingPathComponent(app + "Resources/THIRD-PARTY-NOTICES.txt"), encoding: .utf8)
            == Notices.text(project: project))
    // What the system reads: macOS 15 at least, and the tunnel program of this application as the service.
    func described(_ item: String) throws -> [String: Any] {
        let data = try Data(contentsOf: artifact.appendingPathComponent(app + item))
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }
    #expect(try described("Info.plist")["LSMinimumSystemVersion"] as? String == "15.0")
    let service = try described("Library/LaunchDaemons/org.psychquant.che-vpn.service.plist")
    #expect(service["BundleProgram"] as? String == "Contents/MacOS/che-vpn-tunnel")
    #expect(service["ProgramArguments"] as? [String] == ["che-vpn-tunnel", "--service"])
    #expect(service["Label"] as? String == Identity.service && service["MachServices"] as? [String: Bool] == [Identity.service: true])
    // Only when it is asked for.
    #expect(service.count == 4)
    // Each under its own name, for this Mac only.
    for (item, name) in [
        (app + "Helpers/che-vpn", Identity.cli), ("Che VPN.app", Identity.login), (app + "MacOS/che-vpn-tunnel", Identity.tunnel),
        (app + "MacOS/che-vpn-wireguard", Identity.engine),
    ] {
        let said = try signature(artifact.appendingPathComponent(item))
        #expect(said.contains("\nIdentifier=\(name)\n") && said.contains("Signature=adhoc"), "\(said)")
    }
    // Another name or another content: another digest.
    for change in ["name", "content"] {
        let other = scratch.url.appendingPathComponent("other-" + change)
        try files.copyItem(at: artifact, to: other)
        let licence = other.appendingPathComponent(app + "Resources/LICENSE")
        if change == "name" {
            try files.moveItem(at: licence, to: licence.deletingLastPathComponent().appendingPathComponent("LICENCE"))
        } else {
            var bytes = try Data(contentsOf: licence)
            bytes[0] ^= 1
            try bytes.write(to: licence)
        }
        #expect(try Layout.digest(other) != Layout.digest(artifact), "\(change)")
    }
    // The same programs again: the same directory.
    #expect(try Layout.stage(project: project, products: built).path == artifact.path)

    // Installed as make install does it: the path that stage prints is the program that installs. It asks for the sources
    // by their Package.swift.
    try Data().write(to: project.appendingPathComponent("Package.swift"))
    let said = try Tool.run(
        built.appendingPathComponent("che-vpn-package").path, ["stage", "--products", built.path], directory: project)
    #expect(said.text == artifact.path + "/Che VPN.app/Contents/Helpers/che-vpn\n")
    let source = try #require(Installer.application(holding: String(said.text.dropLast())))
    let home = try scratch.directory("home").path
    let shared = try scratch.directory("Applications").path
    #expect(try Installer(source: source, home: home, shared: shared).run() == .installed(shared + "/Che VPN.app"))
    try BundleCheck.run(URL(fileURLWithPath: shared))
    let version = try Tool.run(built.appendingPathComponent("che-vpn").path, ["--version"]).text
    #expect(try Tool.run(home + "/.local/bin/che-vpn", ["--version"]).text == version)
    // Without a home directory nothing is installed, and a program that is in no application cannot install itself.
    for (program, messages) in [
        (String(said.text.dropLast()), "沒有設定家目錄。\n"),
        (built.appendingPathComponent("che-vpn").path, "這個程式不在 Che VPN.app 裡，不能安裝。\n"),
    ] {
        let refused = try Tool.result(program, ["install"], directory: project, environment: ["HOME": "", "PATH": "/usr/bin:/bin"])
        #expect(refused.status == 1 && refused.messages == messages && refused.text.isEmpty, "\(refused.messages)")
    }
    #expect(!files.fileExists(atPath: project.path + "/.local"))
    // Signed with an identity, as make install does with DEVELOPER_ID. "-" is the one that needs no certificate.
    let arguments = ["stage", "--identity", "-", "--products", built.path]
    try Tool.run(built.appendingPathComponent("che-vpn-package").path, arguments, directory: project)
    let hardened = try signature(build.appendingPathComponent("package/" + app + "MacOS/che-vpn-tunnel"))
    #expect(hardened.contains(/flags=0x[0-9a-f]+\([a-z,]*runtime/), "\(hardened)")
}

// spectra-scenario: packaging / What was put together does not work / a layout that does not pass its check
// spec-example: packaging / a layout that does not pass its check
@Test func whatDoesNotPassTheCheckIsNotKept() throws {
    let scratch = try Scratch()
    let project = try project(scratch)
    #expect {
        try Layout.stage(project: project, products: try markedPrograms(scratch))
    } throws: {
        ($0 as? Refusal)?.description.hasPrefix("版面檢查沒有通過：") == true
    }
    #expect(Set(try FileManager.default.contentsOfDirectory(atPath: project.path + "/.build")) == ["checkouts", "go"])
}

// spectra-scenario: packaging / A source is newer than its program
// spectra-scenario: packaging / A source is newer than its program / programs older than their sources
// spec-example: packaging / programs older than their sources
@Test func programsOlderThanTheirSourcesAreNotPackaged() throws {
    let scratch = try Scratch()
    let files = FileManager.default
    let products = try scratch.directory("products")
    for module in ["VPNCore", "CheVPN", "CheVPNLogin", "CheVPNTunnel", "NativePulse", "LocalChannel", "Installing", "Version"] {
        try Data().write(to: try scratch.directory("Sources/" + module).appendingPathComponent("a.swift"))
    }
    try Data().write(to: try scratch.directory("wireguard").appendingPathComponent("main.go"))
    let old = Date(timeIntervalSinceNow: -600)
    try files.setAttributes([.modificationDate: old], ofItemAtPath: scratch.url.path + "/wireguard/main.go")
    func refusal(_ program: String) -> Refusal { Refusal("請先用 make build 建置：\(program) 不在，或比原始碼舊。") }
    for source in files.enumerator(at: scratch.url.appendingPathComponent("Sources"), includingPropertiesForKeys: nil)! {
        try files.setAttributes([.modificationDate: old], ofItemAtPath: (source as! URL).path)
    }
    #expect(throws: refusal("che-vpn")) { try Layout.fresh(project: scratch.url, products: products) }
    for program in ["che-vpn", "che-vpn-login", "che-vpn-tunnel", "che-vpn-wireguard"] {
        try Data().write(to: products.appendingPathComponent(program))
    }
    try Layout.fresh(project: scratch.url, products: products)
    // One of the engine alone.
    let engine = scratch.url.appendingPathComponent("wireguard/main.go")
    try files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 600)], ofItemAtPath: engine.path)
    #expect(throws: refusal("che-vpn-wireguard")) { try Layout.fresh(project: scratch.url, products: products) }
    try files.setAttributes([.modificationDate: old], ofItemAtPath: engine.path)
    // A source of the helper is changed after the build: none of the programs that contain it is packaged.
    let changed = scratch.url.appendingPathComponent("Sources/NativePulse/a.swift")
    try files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 600)], ofItemAtPath: changed.path)
    #expect(throws: refusal("che-vpn-login")) { try Layout.fresh(project: scratch.url, products: products) }
    // Without sources there is nothing to compare with.
    try files.removeItem(at: changed)
    #expect(throws: Refusal("找不到 Sources/NativePulse 的原始碼。")) { try Layout.fresh(project: scratch.url, products: products) }
    try files.createDirectory(at: changed, withIntermediateDirectories: false)
    #expect(throws: Refusal("找不到 Sources/NativePulse 的原始碼。")) { try Layout.fresh(project: scratch.url, products: products) }
    try files.removeItem(at: changed.deletingLastPathComponent())
    #expect(throws: Refusal("找不到 Sources/NativePulse 的原始碼。")) { try Layout.fresh(project: scratch.url, products: products) }
}

// spectra-scenario: packaging / The programs are signed
// spectra-scenario: packaging / The programs are signed / how the programs are signed
// spec-example: packaging / how the programs are signed
@Test func aReleaseIsSignedWithTheHardenedRuntime() throws {
    #expect(Signing.local.arguments("a.b") == ["--force", "--sign", "-", "--identifier", "a.b"])
    #expect(
        Signing.developerID("ABC").arguments("a.b")
            == ["--force", "--sign", "ABC", "--identifier", "a.b", "--options", "runtime", "--timestamp"])
    // And so are the programs in the layout.
    for (signing, hardened) in [(Signing.local, false), (Signing.developerID("-"), true)] {
        let scratch = try Scratch()
        let root = try markedLayout(scratch, signing: signing)
        for item in ["Che VPN.app/Contents/Helpers/che-vpn", "Che VPN.app", "Che VPN.app/Contents/MacOS/che-vpn-tunnel", "Che VPN.app/Contents/MacOS/che-vpn-wireguard"] {
            let flags = try signature(root.appendingPathComponent(item)).firstMatch(of: /flags=0x[0-9a-f]+\(([a-z,]*)\)/)?.1
            #expect(flags.map { $0.split(separator: ",").contains("runtime") } == hardened, "\(item)")
        }
    }
}

private let archives: [([String], Bool)] = [
    (["Che VPN.app/", ""], false),
    (["Che VPN.app/", "Che VPN.app/Contents/Info.plist", "Che VPN.app/Contents/_CodeSignature/CodeResources"], true),
    (["Che VPN.app/"], true),
    ([], false),
    (["Che VPN.app/", "che-vpn"], false),
    (["Che VPN.app/", "README"], false),
    (["./Che VPN.app/"], false),
    (["Che VPN.app/", "__MACOSX/._Che VPN.app"], false),
    (["Che VPN.app/", "Che VPN.app/../x"], false),
    (["/Che VPN.app/"], false),
    (["Che VPN.app/", "CHE VPN.app/"], false),
    (["Che VPN.app/Contents/a", "Che VPN.app/Contents/A"], false),
    (["Che VPN.app/Contents/MacOS/che-vpn-login", "Che VPN.app/Contents/MacOS/che-vpn-login/"], false),
    (["Che VPN.app/", "Che VPN.app/Contents/入口"], false),
]

// spectra-scenario: packaging / The names in the archive are checked / names in the archive of a release
// spec-example: packaging / names in the archive of a release
@Test(arguments: archives)
func onlyTheNamesTheLauncherAcceptsAreInARelease(names: [String], accepted: Bool) {
    #expect(Release.accepted(names: names) == accepted)
}

/// The lines of zipinfo as the launcher reads them: an empty one is a name, and one it does not accept.
@Test func anEmptyNameIsAName() {
    #expect(Release.lines("Che VPN.app/\nChe VPN.app/a\n") == ["Che VPN.app/", "Che VPN.app/a"])
    #expect(!Release.accepted(names: Release.lines("Che VPN.app/\n\n")) && !Release.accepted(names: Release.lines("")))
}

// spectra-scenario: packaging / The check uses the words of the launcher / what the launcher asks of a release
// spec-example: packaging / what the launcher asks of a release
@Test func theReleaseIsCheckedWithTheWordsOfTheLauncher() throws {
    let launcher = repository.appendingPathComponent("plugin/scripts/serve.sh").path
    func said(_ script: String) throws -> String {
        try Tool.run("/bin/bash", ["-p", "-c", "source \"$1\"; " + script, "_", launcher]).text
    }
    #expect(try said("printf %s \"$TEAM\"") == Release.team)
    for name in [Identity.cli, Identity.login, Identity.tunnel, Identity.engine] {
        #expect(try said("requirement \(name)") == Release.requirement(name))
    }
    #expect(try said("printf %s \"$REPO\"") == "MacHelpdesk/che-vpn")
    #expect(Release.name("0.4.0") == "che-vpn-0.4.0-macos.zip")
    #expect(try said("declare -f download").contains("/releases/download/v$1/che-vpn-$1-macos.zip"))
    // The four names are the ones the launcher asks for, in its own check.
    let verify = try said("declare -f verify")
    for name in [Identity.cli, Identity.login, Identity.tunnel, Identity.engine] { #expect(verify.contains(name)) }
}

// spectra-scenario: packaging / The sources are searched for the keychain / names that are searched for
@Test func onlyTheLoginProgramUsesTheKeychain() throws {
    let sources = repository.appendingPathComponent("Sources")
    let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: [.isRegularFileKey]))
    var users = Set<String>(), searched = 0
    for case let file as URL in files where try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
        // A file that is not text, such as the icon, has no source in it.
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
        searched += 1
        let name = String(file.path.dropFirst(sources.path.count + 1))
        let words = name == "Packaging/BundleCheck.swift" ? text.replacingOccurrences(of: "\"_SecItemCopyMatching\"", with: "") : text
        if ["SecItem", "SecKeychain", "KeychainOAuthTokenStorage"].contains(where: words.contains) {
            users.insert(String(name.prefix { $0 != "/" }))
        }
    }
    #expect(searched > 20)
    #expect(users == ["CheVPNLogin"])
}

// spectra-scenario: packaging / The layout is checked / a layout that is not complete
// spec-example: packaging / a layout that is not complete
@Test func aLayoutWithoutItsProgramsIsRefused() throws {
    let scratch = try Scratch()
    #expect(throws: Refusal("版面檢查沒有通過：缺少執行檔 che-vpn")) { try BundleCheck.run(scratch.url) }
}

// spectra-scenario: packaging / A release cannot be made or published / what a release is refused for
// spec-example: packaging / what a release is refused for
@Test func aReleaseIsRefusedBeforeItIsSignedOrPublished() throws {
    let scratch = try Scratch()
    let files = FileManager.default
    // Programs for one kind of Mac only: refused before anything is signed.
    let products = try scratch.directory("products")
    for program in ["che-vpn", "che-vpn-login", "che-vpn-tunnel", "che-vpn-wireguard"] {
        // What the tests are built from is for this kind of Mac only.
        try files.copyItem(at: built.appendingPathComponent("che-vpn"), to: products.appendingPathComponent(program))
    }
    #expect(try Release.architectures(products.appendingPathComponent("che-vpn")).count == 1)
    #expect(throws: Refusal("che-vpn 不是 arm64 加 x86_64 的通用執行檔。請用 make release-sign 建置。")) {
        try Release.sign(project: scratch.url, products: products, identity: "-")
    }
    #expect(!files.fileExists(atPath: scratch.url.appendingPathComponent(".build/release-work").path))
    // While another step runs in the same project, also in another process.
    let project = scratch.url
    try Data().write(to: project.appendingPathComponent("Package.swift"))
    try Release.alone(in: project) {
        for step in [["release-sign", "--identity", "-"], ["release-notarize", "--profile", "x"], ["release-finish"]] {
            let ran = try Tool.result(built.appendingPathComponent("che-vpn-package").path, step, directory: project)
            #expect(ran.status == 1 && ran.messages == "另一個發版的步驟正在執行，請等它結束再試。\n", "\(step) \(ran.messages)")
        }
    }
    // The answer of the notary service, for an archive that counts as signed here.
    try Release.pack(
        try markedLayout(scratch), to: scratch.url.appendingPathComponent("submission.zip"))
    let answers: [(Int32, String, Bool)] = [
        (0, "  id: 1\n  status: Accepted\n", true), (1, "  id: 1\n  status: Accepted\n", false),
        (0, "  id: 1\n  status: Invalid\n", false),
        (0, "  message: status: Accepted is what was hoped for\n  status: In Progress\n", false),
    ]
    for (status, answer, accepted) in answers {
        var sent = 0
        func step() throws {
            try Release.notarize(work: scratch.url, profile: "none", signed: { _ in }) { _, _ in
                sent += 1
                return Tool.Output(status: status, out: Data(answer.utf8), error: Data())
            }
        }
        if accepted { try step() } else { #expect(throws: Refusal("公證沒有通過。\n" + answer)) { try step() } }
        #expect(sent == 1)
    }
}

// spectra-scenario: packaging / An archive is checked
// spectra-scenario: packaging / An archive is checked / what an archive is refused for
// spec-example: packaging / what an archive is refused for
@Test(arguments: [
    ("another name beside the application", "發布檔裡有啟動程式不接受的名稱。"),
    ("a link in the application", "發布檔裡有連結或其他不是檔案的項目。"),
    ("another version", "發布檔裡的版本不是 9.8.8。"),
    ("signed for this Mac only", "/usr/bin/codesign --verify --strict --deep 失敗"),
])
func anArchiveIsRefusedBeforeAnythingInItIsRun(flaw: String, refusal: String) throws {
    let scratch = try Scratch()
    let root = try markedLayout(scratch, signing: .developerID("-"))
    if flaw.hasPrefix("another name") { try Data().write(to: root.appendingPathComponent("README")) }
    if flaw.hasPrefix("a link") {
        try FileManager.default.createSymbolicLink(
            atPath: root.path + "/Che VPN.app/Contents/Resources/link", withDestinationPath: "LICENSE")
    }
    let archive = scratch.url.appendingPathComponent("release.zip")
    try Release.pack(root, to: archive)
    #expect {
        try Release.verify(archive: archive, version: flaw == "another version" ? "9.8.8" : "9.8.7")
    } throws: {
        ($0 as? Refusal)?.description.hasPrefix(refusal) == true
    }
    #expect(!scratch.remains("ran"))
}

// spec-example: packaging / what an archive is refused for
@Test func nothingIsRunBeforeTheNotarizationIsKnown() throws {
    let scratch = try Scratch()
    let archive = scratch.url.appendingPathComponent("release.zip")
    try Release.pack(try markedLayout(scratch, signing: .developerID("-")), to: archive)
    // Counts as signed here, and is not notarized.
    #expect(throws: Refusal("not notarized")) {
        try Release.verify(
            archive: archive, version: "9.8.7", signed: { _ in }, notarized: { _ in throw Refusal("not notarized") })
    }
    #expect(!scratch.remains("ran"))
    // The mark does appear when the programs are run: the check of the layout does that, and refuses these.
    #expect(throws: Refusal.self) {
        try Release.verify(archive: archive, version: "9.8.7", signed: { _ in }, notarized: { _ in })
    }
    #expect(scratch.remains("ran"))
}

// spectra-scenario: packaging / The layout is packed
// spectra-scenario: packaging / The layout is packed / what is at the top of an archive
// spec-example: packaging / what is at the top of an archive
@Test func theArchiveHoldsTheApplicationAtItsTop() throws {
    let scratch = try Scratch()
    let archive = scratch.url.appendingPathComponent("release.zip")
    let root = try markedLayout(scratch)
    // An attribute of this Mac, which would come along as a file of its own.
    try Tool.run("/usr/bin/xattr", ["-w", "org.example.note", "x", root.appendingPathComponent("Che VPN.app/Contents/Helpers/che-vpn").path])
    try Release.pack(root, to: archive)
    let names = try Release.names(in: archive)
    #expect(Release.accepted(names: names), "\(names)")
    #expect(Set(names.map { String($0.prefix { $0 != "/" }) }) == ["Che VPN.app"])
}

// spectra-scenario: packaging / Programs of someone else are to be notarized
// spectra-scenario: packaging / Programs of someone else are to be notarized / what is sent to the notary service
// spec-example: packaging / what is sent to the notary service
@Test func onlyProgramsOfThePublisherAreSentAway() throws {
    let scratch = try Scratch()
    try Release.pack(
        try markedLayout(scratch, signing: .developerID("-")), to: scratch.url.appendingPathComponent("submission.zip"))
    #expect {
        try Release.notarize(
            work: scratch.url, profile: "none",
            submit: { _, _ in
                Issue.record("sent")
                return Tool.Output(status: 0, out: Data("status: Accepted\n".utf8), error: Data())
            })
    } throws: {
        ($0 as? Refusal)?.description.hasPrefix("/usr/bin/codesign --verify --strict --deep 失敗") == true
    }
    #expect(!scratch.remains("ran"))
    // What is sent is what was checked, whatever happens to the archive in the shared directory meanwhile.
    let shared = scratch.url.appendingPathComponent("submission.zip")
    let good = try Data(contentsOf: shared)
    func number(_ file: URL) throws -> UInt64 {
        try #require(try FileManager.default.attributesOfItem(atPath: file.path)[.systemFileNumber] as? UInt64)
    }
    /// The files the steps have for themselves at this moment.
    func copies() throws -> [UInt64] {
        let place = FileManager.default.temporaryDirectory
        return try FileManager.default.contentsOfDirectory(atPath: place.path).filter { $0.hasPrefix("che-vpn-archive-") }
            .map { place.appendingPathComponent($0 + "/submission.zip") }.compactMap { try? number($0) }
    }
    var checked: [UInt64] = []
    try Release.notarize(
        work: scratch.url, profile: "none",
        signed: { _ in
            checked = try copies()
            try Data("another one".utf8).write(to: shared)
        },
        submit: { sent, _ in
            let bytes = try Data(contentsOf: sent)
            #expect(bytes == good)
            // The file itself, not another one with the same bytes.
            #expect(checked.contains(try number(sent)))
            return Tool.Output(status: 0, out: Data("status: Accepted\n".utf8), error: Data())
        })
}

// spectra-scenario: packaging / The last step ends
// spectra-scenario: packaging / The last step ends / what is in the directory of the releases
// spec-example: packaging / what is in the directory of the releases
@Test func onlyWhatPassedComesIntoTheDirectoryOfTheReleases() throws {
    let scratch = try Scratch()
    let files = FileManager.default
    let output = try scratch.directory("project/.build/dist")
    let project = scratch.url.appendingPathComponent("project")
    for name in ["che-vpn-9.8.6-macos.zip", "che-vpn-9.8.6-macos.zip.sha256"] {
        try Data("another version".utf8).write(to: output.appendingPathComponent(name))
    }
    func contents() throws -> [String: Data?] {
        var all: [String: Data?] = [:]
        for name in try files.subpathsOfDirectory(atPath: output.path) {
            all[name] = try? Data(contentsOf: output.appendingPathComponent(name))
        }
        return all
    }
    let before = try contents()
    _ = try markedLayout(scratch, signing: .developerID("-"))
    // This layout is not signed by the publisher.
    #expect {
        try Release.finish(project: project, work: scratch.url, staple: { _ in })
    } throws: {
        ($0 as? Refusal)?.description.hasPrefix("/usr/bin/codesign --verify --strict --deep 失敗") == true
    }
    #expect(try contents() == before)
    #expect(!scratch.remains("ran"))
    // One that would pass, but something has one of the two names already.
    for name in ["che-vpn-9.8.7-macos.zip", "che-vpn-9.8.7-macos.zip.sha256"] {
        for kind in ["file", "directory", "link that leads nowhere"] {
            let place = output.appendingPathComponent(name)
            switch kind {
            case "file": try Data("kept".utf8).write(to: place)
            case "directory": try files.createDirectory(at: place.appendingPathComponent("kept"), withIntermediateDirectories: true)
            default: try files.createSymbolicLink(atPath: place.path, withDestinationPath: "nowhere")
            }
            let there = try contents()
            let refusal = Refusal("\(place.path) 已經存在，沒有覆寫。請先移走再試。")
            #expect(throws: refusal, "\(name) \(kind)") {
                try Release.finish(
                    project: project, work: scratch.url, staple: { _ in Issue.record("asked for the ticket") },
                    check: { _, _ in })
            }
            // Also when it comes there only during the check.
            #expect(throws: refusal, "\(name) \(kind)") {
                try Release.publish(scratch.url.appendingPathComponent("marked.c"), as: "che-vpn-9.8.7-macos.zip", into: output)
            }
            #expect(try contents() == there, "\(name) \(kind)")
            try files.removeItem(at: place)
        }
    }
    #expect(try contents() == before)
}

// spectra-scenario: packaging / The notices are written
// spectra-scenario: packaging / The notices are written / what the notices hold
@Test func theNoticesHoldTheTextsOfEveryPackage() throws {
    let scratch = try Scratch()
    let project = try scratch.directory("project")
    try pinned(
        project,
        [
            "Beta": ["Sources/C/LICENSE": "inner", "LICENSE.txt": "The licence of Beta", "NOTICE.txt": "Names of Beta", "README": "no"],
            "Alpha": ["Licence-MIT": "The licence of Alpha", "Sources/licenses.swift": "no", ".hidden/LICENSE": "no"],
            "Gamma": ["LICENSES/deps/z.txt": "of z", "LICENSES/MIT.txt": "The licence of Gamma"],
        ])
    try required(project, "require example.org/one v1.0.0\n", ["example.org/one@v1.0.0": ["LICENSE": "The licence of one"]])
    let own = try scratch.directory("project/Resources/notices/beta")
    try Data("What Beta does not say".utf8).write(to: own.appendingPathComponent("part.txt"))
    let text = try Notices.text(project: project)
    // After the title and what the file is about.
    let parts = text.components(separatedBy: "\n\n").dropFirst(2)
    let line = String(repeating: "=", count: 78)
    #expect(
        Array(parts) == [
            "\(line)\nalpha 1.2.3\nhttps://example.org/someone/Alpha.git", "--- Licence-MIT", "The licence of Alpha",
            "\(line)\nbeta 1.2.3\nhttps://example.org/someone/Beta.git", "--- LICENSE.txt", "The licence of Beta",
            "--- NOTICE.txt", "Names of Beta", "--- Sources/C/LICENSE", "inner", "--- part.txt", "What Beta does not say",
            "\(line)\ngamma 1.2.3\nhttps://example.org/someone/Gamma.git", "--- LICENSES/MIT.txt", "The licence of Gamma",
            "--- LICENSES/deps/z.txt", "of z", "\(line)\nexample.org/one v1.0.0\nhttps://example.org/one", "--- LICENSE",
            "The licence of one", "\(line)\nGo\nhttps://go.dev", "--- LICENSE", "The licence of Go\n",
        ])
}

// spectra-scenario: packaging / The notices name the Go modules
// spectra-scenario: packaging / The notices name the Go modules / what the notices say of Go modules
@Test func theNoticesNameTheModulesOfTheEngine() throws {
    let list = """
        module example.org/engine

        go 1.23.1

        require example.org/one v1.0.0

        require (
        \texample.org/Two/sub v0.1.0-20260101000000-abcdef
        \texample.org/three v2.0.0+incompatible // indirect
        )

        """
    let modules = [
        "example.org/one@v1.0.0": ["LICENSE": "The licence of one"],
        "example.org/!two/sub@v0.1.0-20260101000000-abcdef": ["LICENSE": "The licence of two", "PATENTS": "no"],
        "example.org/three@v2.0.0+incompatible": ["COPYING": "The licence of three"],
    ]
    func text(_ list: String?, _ modules: [String: [String: String]], go: Bool = true) throws -> String {
        let scratch = try Scratch()
        let project = try project(scratch)
        let files = FileManager.default
        try files.removeItem(at: project.appendingPathComponent(".build/go"))
        let holder = project.appendingPathComponent("Resources/notices/go/example.org/one/holder.txt")
        try files.createDirectory(at: holder.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("The holder of one".utf8).write(to: holder)
        try required(project, list ?? "", modules)
        if list == nil { try files.removeItem(at: project.appendingPathComponent("wireguard/go.mod")) }
        if !go { try files.removeItem(at: project.appendingPathComponent("Resources/notices/go")) }
        return try Notices.text(project: project)
    }
    let line = String(repeating: "=", count: 78)
    #expect(
        Array(try text(list, modules).components(separatedBy: "\n\n").dropFirst(5)) == [
            "\(line)\nexample.org/Two/sub v0.1.0-20260101000000-abcdef\nhttps://example.org/Two/sub", "--- LICENSE",
            "The licence of two", "\(line)\nexample.org/one v1.0.0\nhttps://example.org/one", "--- LICENSE",
            "The licence of one", "--- holder.txt", "The holder of one", "\(line)\nexample.org/three v2.0.0+incompatible\nhttps://example.org/three",
            "--- COPYING", "The licence of three", "\(line)\nGo\nhttps://go.dev", "--- LICENSE", "The licence of Go\n",
        ])
    #expect(throws: Refusal.self) { try text(nil, modules) }
    #expect(throws: Refusal.self) { try text("module example.org/engine\n\ngo 1.23.1\n", modules) }
    #expect(throws: Refusal.self) { try text(list, modules, go: false) }
    for name in modules.keys {
        #expect(throws: Refusal.self, "\(name)") { try text(list, modules.filter { $0.key != name }) }
        #expect(throws: Refusal.self, "\(name)") { try text(list, modules.merging([name: ["README": "no"]]) { $1 }) }
    }
}

// spectra-scenario: packaging / The notices cannot be written
// spectra-scenario: packaging / The notices cannot be written / what stops the packaging
@Test(arguments: [
    "no pins", "no sources", "another version", "no licence", "only a notice", "only the licence of code in it",
    "only a notice among the licences", "a link in place of the licence", "a text of a package that is gone",
])
func withoutTheNoticesNothingIsPackaged(flaw: String) throws {
    let scratch = try Scratch()
    let project = try project(scratch)
    let package = project.appendingPathComponent(".build/checkouts/Alpha")
    switch flaw {
    case "no pins": try FileManager.default.removeItem(at: project.appendingPathComponent("Package.resolved"))
    case "no sources": try FileManager.default.removeItem(at: package)
    case "another version": try Data("bbbb\n".utf8).write(to: package.appendingPathComponent(".git/HEAD"))
    case "only a notice among the licences":
        try FileManager.default.removeItem(at: package.appendingPathComponent("LICENSE"))
        try FileManager.default.createDirectory(at: package.appendingPathComponent("LICENSES"), withIntermediateDirectories: true)
        try Data("Names".utf8).write(to: package.appendingPathComponent("LICENSES/NOTICE.txt"))
    case "no licence", "only a notice", "only the licence of code in it", "a link in place of the licence":
        try FileManager.default.removeItem(at: package.appendingPathComponent("LICENSE"))
        try Data("Names".utf8).write(to: package.appendingPathComponent(flaw == "no licence" ? "README" : "NOTICE.txt"))
        if flaw.contains("code in it") {
            try FileManager.default.createDirectory(
                at: package.appendingPathComponent("Sources/C"), withIntermediateDirectories: true)
            try Data("inner".utf8).write(to: package.appendingPathComponent("Sources/C/LICENSE"))
        }
        if flaw.contains("link") {
            try FileManager.default.createSymbolicLink(
                atPath: package.path + "/LICENSE", withDestinationPath: "NOTICE.txt")
        }
    default: _ = try scratch.directory("project/Resources/notices/beta")
    }
    #expect(throws: Refusal.self) {
        try Layout.assemble(
            project: project, products: built, into: scratch.url.appendingPathComponent("package"), signing: .local)
    }
    #expect(throws: Refusal.self) { try Notices.text(project: project) }
}

/// The packages this build has used: each is named, with the part of one that comes without its licence.
@Test func theNoticesOfThisBuildAreComplete() throws {
    let text = try Notices.text(project: repository)
    for name in ["che-mcp-kit-swift", "swift-sdk", "swift-log", "swift-system", "yams", "golang.zx2c4.com/wireguard", "golang.org/x/crypto"] {
        #expect(text.contains("\n\(name) "), "\(name)")
    }
    for part in ["Copyright (c) 2016 JP Simard", "Kirill Simonov", "The SwiftLog Project", "Apache License", "WireGuard LLC", "The Go Authors"] {
        #expect(text.contains(part), "\(part)")
    }
}

// spectra-scenario: packaging / The notarization cannot be looked up yet
// spectra-scenario: packaging / The notarization cannot be looked up yet / how long the last step waits
// spec-example: packaging / how long the last step waits
@Test(arguments: [(0, 0, 0, true), (6, 0, 6, true), (30, 0, 30, true), (99, 0, 30, false), (99, 90, 7, false)])
func theLastStepWaitsForTheTicket(missing: Int, seconds: Int, waits: Int, passes: Bool) throws {
    let scratch = try Scratch()
    let project = try project(scratch)
    // The whole step, with the real programs. Only the publisher, Apple and the time are stood in for.
    let root = scratch.url.appendingPathComponent("package")
    try Layout.assemble(project: project, products: built, into: root, signing: .local)
    var (asked, time, steps) = (0, TimeInterval(1000), [String]())
    func lookup(_: URL) throws {
        asked += 1
        time += TimeInterval(seconds)
        if asked <= missing { throw Refusal("codesign: not notarized") }
    }
    var clock = Release.Clock()
    clock.now = { time }
    clock.sleep = {
        time += $0
        steps.append("\($0)")
    }
    clock.say = { steps.append($0.contains("codesign: not notarized") && $0.contains("15 分鐘") ? "told" : $0) }
    func run() throws {
        _ = try Release.finish(
            project: project, work: scratch.url, staple: { _ in }, signed: { _ in }, notarized: lookup, clock: clock)
    }
    if passes { try run() } else {
        #expect { try run() } throws: {
            let text = ($0 as? Refusal)?.description ?? ""
            return text.hasPrefix("等了 15 分鐘") && text.hasSuffix("codesign: not notarized")
        }
    }
    // Told once, before the first wait.
    #expect(steps == (waits == 0 ? [] : ["told"]) + Array(repeating: "30.0", count: waits) && asked == waits + 1)
    #expect(scratch.remains("project/.build/dist/" + Release.name(try Release.version(root))) == passes)
}

// spectra-scenario: packaging / A published archive is checked while the notarization cannot be looked up
@Test func aPublishedArchiveIsNotWaitedFor() throws {
    let scratch = try Scratch()
    let archive = scratch.url.appendingPathComponent("a.zip")
    try Release.pack(try markedLayout(scratch), to: archive)
    // Not notarized, as codesign itself says: with the lookup that the command uses.
    let start = ContinuousClock.now
    #expect {
        try Release.verify(archive: archive, version: "9.8.7", signed: { _ in })
    } throws: {
        ($0 as? Refusal)?.description.hasPrefix("/usr/bin/codesign --verify --strict --check-notarization") == true
    }
    #expect(ContinuousClock.now - start < .seconds(25))
}

// spec-example: packaging / what is in the directory of the releases
@Test func whatPassedIsPublishedWithItsOwnSum() throws {
    let scratch = try Scratch()
    let project = try project(scratch)
    // The real programs, which the check runs. Only the signature of the publisher and the answer of Apple are stood in
    // for. The directory of the releases is a link to another place.
    try Layout.assemble(
        project: project, products: built, into: scratch.url.appendingPathComponent("package"), signing: .local)
    let output = try scratch.directory("elsewhere")
    _ = try scratch.directory("project/.build")
    try FileManager.default.createSymbolicLink(
        atPath: project.path + "/.build/dist", withDestinationPath: output.path)
    let version = try Release.version(scratch.url.appendingPathComponent("package"))
    let name = Release.name(version)
    let others = ["che-vpn-0.0.1-macos.zip", "che-vpn-0.0.1-macos.zip.sha256"]
    for other in others { try Data("another version".utf8).write(to: output.appendingPathComponent(other)) }
    var checked = Data()
    let made = try Release.finish(project: project, work: scratch.url, staple: { _ in }, check: { file, version in
        try Release.verify(archive: file, version: version, signed: { _ in }, notarized: { _ in })
        checked = try Data(contentsOf: file)
    })
    #expect(made.lastPathComponent == name)
    #expect(try !checked.isEmpty && Data(contentsOf: output.appendingPathComponent(name)) == checked)
    let digest = try Tool.run("/usr/bin/shasum", ["-a", "256", made.path]).text.prefix(64)
    #expect(
        try String(contentsOf: output.appendingPathComponent(name + ".sha256"), encoding: .utf8) == digest + "  \(name)\n")
    #expect(Set(try FileManager.default.contentsOfDirectory(atPath: output.path)) == Set(others + [name, name + ".sha256"]))
    for other in others {
        #expect(try String(contentsOf: output.appendingPathComponent(other), encoding: .utf8) == "another version")
    }
}

// spectra-scenario: packaging / A command is run outside the directory of the sources
// spectra-scenario: packaging / A command is run outside the directory of the sources / where the commands work
// spec-example: packaging / where the commands work
@Test(arguments: [
    (["stage"], true), (["release-sign", "--identity", "-"], true), (["release-notarize", "--profile", "x"], true),
    (["release-finish"], true), (["check", "."], false), (["release-verify", "missing.zip", "0.4.0"], false),
    (["check", ".", "--products", "x"], false),
])
func onlyTheCommandsThatUseTheSourcesAskForThem(arguments: [String], sources: Bool) throws {
    let scratch = try Scratch()
    let ran = try Tool.result(built.appendingPathComponent("che-vpn-package").path, arguments, directory: scratch.url)
    #expect(ran.status == 1 && ran.out.isEmpty)
    #expect((ran.messages == "請在 che-vpn 的原始碼目錄執行。\n") == sources, "\(ran.messages)")
    if arguments == ["check", "."] { #expect(ran.messages == "版面檢查沒有通過：缺少執行檔 che-vpn\n") }
    if arguments.count == 4 { #expect(ran.messages == "用法：che-vpn-package check <目錄>\n") }
    if arguments[0] == "release-verify" { #expect(ran.messages == "無法讀取 \(scratch.url.path)/missing.zip\n") }
}

// spectra-scenario: packaging / The maintainer gives values to make
// spectra-scenario: packaging / The maintainer gives values to make / the values of the maintainer
// spec-example: packaging / the values of the maintainer
@Test(arguments: ["Developer ID Application: A B (ABC)", "a\"; touch leaked; \"", "`touch leaked`", "a'b", "a$b$(HOME)", ""])
func theValuesOfTheMaintainerReachTheProgramAsTheyAre(value: String) throws {
    let scratch = try Scratch()
    // Stands in for the build, and for the program that it makes.
    let programs = try scratch.directory("programs")
    let place = programs.path
    for (name, text) in [
        ("swift", "#!/bin/sh\ncase \"$*\" in *--show-bin-path) echo '\(place)';; esac\n"),
        ("che-vpn-package", "#!/bin/sh\nprintf '%s\\n' \"$@\"\n"),
    ] {
        try Data(text.utf8).write(to: programs.appendingPathComponent(name))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: place + "/" + name)
    }
    try Data("echo \"$2 $3\" >engine\n".utf8).write(to: try scratch.directory("scripts").appendingPathComponent("build-engine.sh"))
    func make(_ target: String, _ name: String) throws -> Tool.Output {
        try Tool.result(
            "/usr/bin/make", ["-s", "-f", repository.appendingPathComponent("Makefile").path, target, name + "=" + value],
            directory: scratch.url, environment: ["PATH": place + ":/usr/bin:/bin"])
    }
    for (target, name, expected) in [
        ("release-sign", "DEVELOPER_ID", "release-sign\n--identity\n\(value)\n--products\n\(place)\n"),
        ("release-notarize", "NOTARY_PROFILE", "release-notarize\n--profile\n\(value)\n"),
    ] {
        let ran = try make(target, name)
        if value.isEmpty {
            #expect(ran.status != 0 && ran.out.isEmpty && ran.messages.hasPrefix("請設定 \(name)"), "\(ran.messages)")
        } else {
            #expect(ran.status == 0 && ran.text == expected, "\(ran.text)\(ran.messages)")
        }
    }
    #expect(!scratch.remains("leaked"))
}

// spectra-scenario: packaging / A release cannot be made or published / what a release is refused for
// spec-example: packaging / what a release is refused for
@Test func aValueThatLooksLikeAnOptionIsAValue() throws {
    let scratch = try Scratch()
    try Data().write(to: scratch.url.appendingPathComponent("Package.swift"))
    // The programs of this build are for one kind of Mac only: the refusal says that they were found where --products
    // says, and so that the identity did not take its place.
    func sign(_ options: String...) throws -> String {
        try Tool.result(
            built.appendingPathComponent("che-vpn-package").path, ["release-sign"] + options, directory: scratch.url).messages
    }
    let found = "che-vpn 不是 arm64 加 x86_64 的通用執行檔。請用 make release-sign 建置。\n"
    #expect(try sign("--identity", "--products", "--products", built.path) == found)
    #expect(try sign("--products", built.path, "--identity", "--products") == found)
    // And the other way round: the programs are looked for in a directory with the name of an option.
    #expect(try sign("--products", "--identity", "--identity", "-").contains("/--identity/che-vpn"))
}

/// The permissions of a link say nothing about the program behind it.
@Test func aLinkIsNoProgramOfTheLayout() throws {
    let scratch = try Scratch()
    let root = try scratch.directory("package")
    try FileManager.default.createSymbolicLink(atPath: root.path + "/che-vpn", withDestinationPath: "/usr/bin/true")
    #expect(throws: Refusal("版面檢查沒有通過：缺少執行檔 che-vpn")) { try BundleCheck.run(root) }
}

// spectra-scenario: packaging / A step of a release is killed
/// What a tool that a killed step left running can still write to is not what the next one works on.
@Test func everyStepOfAReleaseWorksInADirectoryOfItsOwn() throws {
    let scratch = try Scratch()
    let files = FileManager.default
    let project = try project(scratch)
    let work = try scratch.directory("project/.build/release-work")
    // The first step: what an earlier one left is not used, and goes away.
    let build = project.appendingPathComponent(".build")
    _ = try scratch.directory("project/.build/release-work-left/package")
    _ = try scratch.directory("project/.build/release-work/old")
    let programs = try markedPrograms(scratch, for: ["arm64", "x86_64"])
    var place = ""
    let made = try Release.sign(project: project, products: programs, identity: "-") {
        place = $0.path
        // Nothing under the fixed name before the layout has passed.
        #expect(!files.fileExists(atPath: work.path))
    }
    #expect(made.path == work.path && !place.hasPrefix(work.path + "/"))
    #expect(try files.contentsOfDirectory(atPath: work.path).sorted() == ["package", "submission.zip"])
    #expect(try files.contentsOfDirectory(atPath: build.path).filter { $0.hasPrefix("release-work") } == ["release-work"])
    // The last step, twice. An earlier one was killed and left its directory.
    _ = try scratch.directory("project/.build/release-work/finish-left/package")
    var places = [String]()
    for _ in 0..<2 {
        #expect(throws: Refusal("the check")) {
            try Release.finish(
                project: project, work: work, staple: { places.append($0.path) }, check: { _, _ in throw Refusal("the check") })
        }
    }
    #expect(Set(places).count == 2 && !places.contains(Layout.application(work.appendingPathComponent("package")).path))
    #expect(!places.contains { $0.contains("finish-left") })
    #expect(try files.contentsOfDirectory(atPath: work.path).sorted() == ["finish-left", "package", "submission.zip"])
}

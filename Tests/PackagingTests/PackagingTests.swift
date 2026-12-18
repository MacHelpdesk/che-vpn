import Foundation
import Testing

@testable import Packaging

private let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

/// A directory of its own for one test.
private final class Scratch {
    let url: URL
    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-packaging-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: url) }
    func directory(_ name: String) throws -> URL {
        let made = url.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        return made
    }
}

// spec-example: claude-code-plugin / home directories
@Test func makeInstallRecognisesTheLinksOfTheLauncher() throws {
    // make install keeps two slashes at the start; the launcher writes one. A link written without any is not the
    // same place and stays.
    let scratch = try Scratch()
    func install(_ name: String, _ written: (String) -> String) throws -> String? {
        let files = FileManager.default
        let home = try scratch.directory(name).path
        let given = "//" + home.drop { $0 == "/" }
        let base = home + "/.local/libexec"
        try files.createDirectory(atPath: home + "/.local/bin", withIntermediateDirectories: true)
        try files.createDirectory(atPath: base + "/che-vpn-build-1111111111111111", withIntermediateDirectories: true)
        try files.createSymbolicLink(
            atPath: base + "/che-vpn", withDestinationPath: written(base + "/che-vpn-build-1111111111111111"))
        try files.createSymbolicLink(atPath: home + "/.local/bin/che-vpn", withDestinationPath: base + "/che-vpn/che-vpn")
        let root = try scratch.directory(name + "-build/che-vpn-build-2222222222222222")
        try Data("x".utf8).write(to: root.appendingPathComponent("che-vpn"))
        do { try Installation.install(root, home: given, check: { _ in }) } catch is Refusal { return nil }
        return try files.destinationOfSymbolicLink(atPath: base + "/che-vpn")
    }
    #expect(try install("launcher") { $0 }?.hasSuffix("che-vpn-build-2222222222222222") == true)
    #expect(try install("relative") { String($0.drop { $0 == "/" }) } == nil)
}

// spec-example: packaging / the home directory in the links
@Test(arguments: [
    ("/Users/a", "/Users/a"), ("//Users/a", "//Users/a"), ("///Users/a", "/Users/a"), ("/Users/a/", "/Users/a"),
    ("/Users//a/./b", "/Users/a/b"), ("/Users/a/../b", "/Users/a/../b"), ("/", "/"), ("//", "//"),
])
func theHomeDirectoryIsWrittenAsTheLauncherReadsIt(given: String, written: String) {
    #expect(Installation.tidy(given) == written)
}

// spec-example: packaging / links that are replaced
@Test func aLinkIsReplacedOnlyWhenItBelongsToAnInstallation() throws {
    let scratch = try Scratch()
    let files = FileManager.default
    let base = scratch.url.path
    func put(_ name: String) throws {
        try Links.put(base + "/" + name, to: base + "/new") { Links.name($0).hasPrefix("che-vpn-build-") }
    }
    try put("fresh")
    #expect(try files.destinationOfSymbolicLink(atPath: base + "/fresh") == base + "/new")
    try files.createSymbolicLink(atPath: base + "/ours", withDestinationPath: base + "/che-vpn-build-0000000000000000")
    try put("ours")
    #expect(try files.destinationOfSymbolicLink(atPath: base + "/ours") == base + "/new")
    try files.createSymbolicLink(atPath: base + "/foreign", withDestinationPath: "/usr/bin/true")
    #expect(throws: Refusal("保留原有連結，未覆寫 \(base)/foreign")) { try put("foreign") }
    #expect(try files.destinationOfSymbolicLink(atPath: base + "/foreign") == "/usr/bin/true")
    try Data("kept".utf8).write(to: URL(fileURLWithPath: base + "/file"))
    #expect(throws: Refusal("保留原有檔案，未覆寫 \(base)/file")) { try put("file") }
    #expect(try String(contentsOfFile: base + "/file", encoding: .utf8) == "kept")
    // Nothing that was begun stays behind.
    #expect(try files.contentsOfDirectory(atPath: base).filter { $0.hasPrefix(".che-vpn-") }.isEmpty)
}

// spec-example: packaging / programs older than their sources
@Test func programsOlderThanTheirSourcesAreNotPackaged() throws {
    let scratch = try Scratch()
    let files = FileManager.default
    let products = try scratch.directory("products")
    for module in ["VPNCore", "CheVPN", "CheVPNLogin", "CheVPNTunnel", "NativePulse", "LocalChannel"] {
        try Data().write(to: try scratch.directory("Sources/" + module).appendingPathComponent("a.swift"))
    }
    let old = Date(timeIntervalSinceNow: -600)
    for source in files.enumerator(at: scratch.url.appendingPathComponent("Sources"), includingPropertiesForKeys: nil)! {
        try files.setAttributes([.modificationDate: old], ofItemAtPath: (source as! URL).path)
    }
    #expect(throws: Refusal("請先完成 swift build -c release。")) { try Layout.fresh(project: scratch.url, products: products) }
    for program in ["che-vpn", "che-vpn-login", "che-vpn-tunnel"] {
        try Data().write(to: products.appendingPathComponent(program))
    }
    try Layout.fresh(project: scratch.url, products: products)
    // A source of the helper is changed after the build: none of the programs that contain it is packaged.
    let changed = scratch.url.appendingPathComponent("Sources/NativePulse/a.swift")
    try files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 600)], ofItemAtPath: changed.path)
    #expect(throws: Refusal("請先完成 swift build -c release。")) { try Layout.fresh(project: scratch.url, products: products) }
}

// spec-example: packaging / how the programs are signed
@Test func aReleaseIsSignedWithTheHardenedRuntime() {
    #expect(Signing.local.arguments("a.b") == ["--force", "--sign", "-", "--identifier", "a.b"])
    #expect(
        Signing.developerID("ABC").arguments("a.b")
            == ["--force", "--sign", "ABC", "--identifier", "a.b", "--options", "runtime", "--timestamp"])
}

private let archives: [([String], Bool)] = [
    (["che-vpn", "Che VPN.app/", "Che VPN.app/Contents/Info.plist", "Che VPN.app/Contents/_CodeSignature/CodeResources"], true),
    (["che-vpn"], true),
    ([], false),
    (["che-vpn", "README"], false),
    (["./che-vpn"], false),
    (["che-vpn", "__MACOSX/._che-vpn"], false),
    (["che-vpn", "Che VPN.app/../x"], false),
    (["/che-vpn"], false),
    (["che-vpn", "CHE-VPN"], false),
    (["Che VPN.app/Contents/a", "Che VPN.app/Contents/A"], false),
    (["Che VPN.app/Contents/MacOS/che-vpn-login", "Che VPN.app/Contents/MacOS/che-vpn-login/"], false),
    (["che-vpn", "Che VPN.app/Contents/入口"], false),
]

// spec-example: packaging / names in the archive of a release
@Test(arguments: archives)
func onlyTheNamesTheLauncherAcceptsAreInARelease(names: [String], accepted: Bool) {
    #expect(Release.accepted(names: names) == accepted)
}

// spec-example: packaging / what the launcher asks of a release
@Test func theReleaseIsCheckedWithTheWordsOfTheLauncher() throws {
    let launcher = repository.appendingPathComponent("plugin/scripts/serve.sh").path
    func said(_ script: String) throws -> String {
        try Tool.run("/bin/bash", ["-p", "-c", "source \"$1\"; " + script, "_", launcher]).text
    }
    #expect(try said("printf %s \"$TEAM\"") == Release.team)
    for name in [Identity.cli, Identity.login, Identity.tunnel] {
        #expect(try said("requirement \(name)") == Release.requirement(name))
    }
    #expect(try said("printf %s \"$REPO\"") == "PsychQuant/che-vpn")
    #expect(Release.name("0.4.0") == "che-vpn-0.4.0-macos.zip")
    #expect(try said("declare -f download").contains("/releases/download/v$1/che-vpn-$1-macos.zip"))
    // The three names are the ones the launcher asks for, in its own check.
    let verify = try said("declare -f verify")
    for name in [Identity.cli, Identity.login, Identity.tunnel] { #expect(verify.contains(name)) }
}

// spec-example: packaging / a layout that is not complete
@Test func aLayoutWithoutItsProgramsIsRefused() throws {
    let scratch = try Scratch()
    #expect(throws: Refusal("版面檢查沒有通過：缺少執行檔 che-vpn")) { try BundleCheck.run(scratch.url) }
}

// spec-example: packaging / what a release is refused for
@Test func aReleaseIsRefusedBeforeItIsSignedOrPublished() throws {
    let scratch = try Scratch()
    let files = FileManager.default
    // Programs for one kind of Mac only: refused before anything is signed.
    let products = try scratch.directory("products")
    for program in ["che-vpn", "che-vpn-login", "che-vpn-tunnel"] {
        // What the tests are built from is for this kind of Mac only.
        let built = repository.appendingPathComponent(".build/debug/che-vpn")
        try files.copyItem(at: built, to: products.appendingPathComponent(program))
    }
    #expect(try Release.architectures(products.appendingPathComponent("che-vpn")).count == 1)
    #expect(throws: Refusal("che-vpn 不是 arm64 加 x86_64 的通用執行檔。請用 make release-sign 建置。")) {
        try Release.sign(project: scratch.url, products: products, identity: "-")
    }
    #expect(!files.fileExists(atPath: scratch.url.appendingPathComponent(".build/release-work").path))
    // A link in what was unpacked.
    let unpacked = try scratch.directory("unpacked/Che VPN.app")
    #expect(try Release.plainItems(unpacked.deletingLastPathComponent()))
    try files.createSymbolicLink(atPath: unpacked.appendingPathComponent("link").path, withDestinationPath: "/usr/bin/true")
    #expect(try !Release.plainItems(unpacked.deletingLastPathComponent()))
    // The answer of the notary service.
    #expect(Release.accepted(answer: "  id: 1\n  status: Accepted\n"))
    #expect(!Release.accepted(answer: "  id: 1\n  status: Invalid\n"))
    #expect(!Release.accepted(answer: "  message: status: Accepted is what was hoped for\n  status: In Progress\n"))
}

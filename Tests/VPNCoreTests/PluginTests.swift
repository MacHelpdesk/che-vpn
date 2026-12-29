import CryptoKit
import Foundation
import Testing

@testable import VPNCore

private let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let launcher = repository.appendingPathComponent("plugin/scripts/serve.sh")

private final class Outcomes: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Outcome] = []
    func add(_ item: Outcome) { lock.withLock { items.append(item) } }
    var all: [Outcome] { lock.withLock { items } }
}

private struct Outcome: Sendable {
    let status: Int32
    let output: String
    let messages: String
}

/// A temporary home with the launcher of the plugin. Single functions of the launcher are replaced by `stubs`;
/// everything else is the real script.
private final class Home: Sendable {
    let url: URL
    init() throws {
        // Without a link in the path: the launcher compares the text of its links.
        url = URL(fileURLWithPath: "/private/tmp/che-vpn-plugin-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    init(inside: URL) throws {
        url = inside
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: url) }

    var command: URL { url.appendingPathComponent(".local/bin/che-vpn") }
    var active: URL { url.appendingPathComponent(".local/libexec/che-vpn") }
    var libexec: URL { url.appendingPathComponent(".local/libexec") }

    static func program(_ version: String) -> String {
        """
        #!/bin/sh
        case "$1" in --version) echo "che-vpn \(version)";; serve) echo "SERVING \(version)";; esac
        """
    }

    func write(_ text: String, to file: URL) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    }

    /// The layout that `make install` and the launcher both create.
    func install(_ version: String) throws {
        let build = libexec.appendingPathComponent("che-vpn-build-0000000000000000")
        try write(Self.program(version), to: build.appendingPathComponent("che-vpn"))
        try FileManager.default.createDirectory(
            at: command.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: active.path, withDestinationPath: build.path)
        try FileManager.default.createSymbolicLink(
            atPath: command.path, withDestinationPath: active.appendingPathComponent("che-vpn").path)
    }

    /// A release archive with stand-ins for the three programs. `change` edits the directory before it is packed.
    func archive(_ version: String, app: String? = nil, change: (URL) throws -> Void = { _ in }) throws -> URL {
        let package = url.appendingPathComponent("package")
        try write(Self.program(version), to: package.appendingPathComponent("che-vpn"))
        for name in ["che-vpn-login", "che-vpn-tunnel"] {
            try write("#!/bin/sh\n", to: package.appendingPathComponent("Che VPN.app/Contents/MacOS/\(name)"))
        }
        try write(
            """
            <?xml version="1.0" encoding="UTF-8"?>
            <plist version="1.0"><dict><key>CFBundleShortVersionString</key><string>\(app ?? version)</string></dict></plist>
            """, to: package.appendingPathComponent("Che VPN.app/Contents/Info.plist"))
        try write("text", to: package.appendingPathComponent("Che VPN.app/Contents/Resources/note"))
        try change(package)
        let file = url.appendingPathComponent("release.zip")
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.arguments = ["-qry", file.path, "."]
        zip.currentDirectoryURL = package
        try zip.run()
        zip.waitForEnd()
        #expect(zip.terminationStatus == 0)
        return file
    }

    /// `during` gets the process while it runs.
    func run(
        _ stubs: String = "", wanted: String = "0.4.0", environment: [String: String] = [:],
        input: String? = nil, during: (Process) throws -> Void = { _ in }
    ) throws -> Outcome {
        // The path is not $0: the script would then run at once, before the stubs. download is replaced, so nothing here
        // uses the network. runAsConfigured replaces nothing.
        try execute(
            "/bin/bash",
            [
                "-c",
                ". \"$1\"; wanted_version() { echo \(wanted); }; system_version() { echo 15.1; }; "
                    + "download() { return 22; }; \(stubs)\nmain", "test", launcher.path,
            ], environment: environment, input: input, during: during)
    }

    func execute(
        _ command: String, _ arguments: [String], environment: [String: String],
        input: String? = nil, during: (Process) throws -> Void = { _ in }
    ) throws -> Outcome {
        let process = Process()
        let output = Pipe()
        let messages = url.appendingPathComponent("messages")
        FileManager.default.createFile(atPath: messages.path, contents: nil)
        process.executableURL = URL(fileURLWithPath: command)
        process.arguments = arguments
        // Claude Code hands on the language of the person. bash 3.2 reads names and text differently with it.
        process.environment = ["HOME": url.path, "TMPDIR": url.path, "LANG": "zh_TW.UTF-8"]
            .merging(environment) { $1 }
        if let input {
            let file = url.appendingPathComponent("input")
            try Data(input.utf8).write(to: file)
            process.standardInput = try FileHandle(forReadingFrom: file)
        } else {
            process.standardInput = FileHandle.nullDevice
        }
        process.standardOutput = output
        process.standardError = try FileHandle(forWritingTo: messages)
        try process.run()
        try during(process)
        let data = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitForEnd()
        return Outcome(
            status: process.terminationStatus, output: String(decoding: data, as: UTF8.self),
            messages: try String(contentsOf: messages, encoding: .utf8))
    }

    /// Names in the installation directory, hidden ones included, without the lock file that always stays.
    var installed: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: libexec.path)) ?? [])
            .filter { $0 != ".che-vpn-install.lock" }.sorted()
    }

    /// Runs the launcher as Claude Code does: command and arguments of .mcp.json, nothing replaced.
    func runAsConfigured(_ environment: [String: String]) throws -> Outcome {
        let plugin = repository.appendingPathComponent("plugin")
        let data = try Data(contentsOf: plugin.appendingPathComponent(".mcp.json"))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let server = try #require((object["mcpServers"] as? [String: [String: Any]])?["vpn"])
        let arguments = try #require(server["args"] as? [String])
        return try execute(
            try #require(server["command"] as? String),
            arguments.map { $0.replacingOccurrences(of: "${CLAUDE_PLUGIN_ROOT}", with: plugin.path) },
            environment: environment)
    }
}

private func tool(_ path: String, _ arguments: String...) throws -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    try process.run()
    process.waitForEnd()
    return process.terminationStatus
}

private func allowEveryone(_ rights: String, on item: URL) throws { try rule("everyone allow \(rights)", on: item) }

private func rule(_ text: String, on item: URL, inherited: Bool = false) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/chmod")
    process.arguments = [inherited ? "+ai" : "+a", text, item.path]
    try process.run()
    process.waitForEnd()
    #expect(process.terminationStatus == 0)
}

@discardableResult
private func sign(_ file: URL, as identifier: String) throws -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
    process.arguments = ["--force", "--sign", "-", "--identifier", identifier, file.path]
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitForEnd()
    return process.terminationStatus
}

/// The link that makes a new version active cannot be replaced.
private let activeCannotBeReplaced = "mv() { [ \"$1\" = -fh ] && [ \"$3\" = \"$ACTIVE\" ] && return 1; command mv \"$@\"; }; "

private func delivers(_ archive: URL) -> String { "download() { echo \"$1\" >>\"$HOME/asked\"; cp '\(archive.path)' \"$2\"; }; " }
// It also prints something: a tool that does so must not reach the output for the server.
private let accepts = "verify() { echo noise; }; "

/// A stand-in for curl as a program of its own, which the real `download` of the launcher starts.
private func curl(_ home: Home, _ body: String) throws -> String {
    try home.write("#!/bin/sh\n" + body, to: home.url.appendingPathComponent("tools/curl"))
    return "PATH=\"$HOME/tools:$PATH\"; "
}
private let realDownload = "eval \"$(sed -n '/^download()/,/^}/p' \"$1\")\"; "

/// One at a time: every test starts programs and waits for them, and tests elsewhere measure time.
@Suite(.serialized) struct PluginTests {
    // spectra-scenario: claude-code-plugin / Claude Code starts the MCP server / which program is started
    // spec-example: claude-code-plugin / which program is started
    @Test(arguments: [
        (nil, true, "0.4.0"), ("0.3.2", true, "0.4.0"), ("0.3.10", true, "0.4.0"), ("0.4.0", false, "0.4.0"),
        ("0.4.1", false, "0.4.1"), ("0.10.0", false, "0.10.0"), ("1.0.0", false, "1.0.0"),
    ] as [(String?, Bool, String)])
    func theLauncherStartsAVersionThatIsNewEnough(installed: String?, downloads: Bool, started: String) throws {
        let home = try Home()
        if let installed { try home.install(installed) }
        let archive = try home.archive("0.4.0")
        let result = try home.run(delivers(archive) + accepts)
        #expect(result.status == 0, "\(result.messages)")
        // Standard output carries the protocol: nothing but what the server writes.
        #expect(result.output == "SERVING \(started)\n")
        let asked = try? String(contentsOf: home.url.appendingPathComponent("asked"), encoding: .utf8)
        #expect(asked == (downloads ? "0.4.0\n" : nil))
        if downloads {
            let target = try FileManager.default.destinationOfSymbolicLink(atPath: home.active.path)
            #expect(target.wholeMatch(of: /.*\/\.local\/libexec\/che-vpn-build-[0-9a-f]{16}/) != nil)
            #expect(target.hasSuffix("0000000000000000") == false)
            #expect(
                try FileManager.default.destinationOfSymbolicLink(atPath: home.command.path)
                    == home.active.appendingPathComponent("che-vpn").path)
            #expect(!home.installed.contains { $0.hasPrefix(".che-vpn") })
        }
    }

    // spectra-scenario: claude-code-plugin / Claude Code sends its first message at once / messages of Claude Code
    // spec-example: claude-code-plugin / messages of Claude Code
    @Test(arguments: [true, false]) func theMessagesOfClaudeCodeReachTheServer(installed: Bool) throws {
        let home = try Home()
        let program = "#!/bin/sh\ncase \"$1\" in --version) cat; echo che-vpn 0.4.0;; serve) cat;; esac\n"
        if installed {
            try home.install("0.4.0")
            try home.write(program, to: home.active.resolvingSymlinksInPath().appendingPathComponent("che-vpn"))
        }
        let archive = try home.archive("0.4.0") { try home.write(program, to: $0.appendingPathComponent("che-vpn")) }
        // Tools that read whatever they are given, as unzip does when it asks something.
        let greedy = "system_version() { cat; echo 15.1; }; verify() { cat; }; "
        let result = try home.run(delivers(archive) + greedy, input: "initialize\n")
        #expect(result.status == 0 && result.output == "initialize\n", "\(result.messages)")
    }

    // spectra-scenario: claude-code-plugin / A release does not pass
    // spectra-scenario: claude-code-plugin / A release does not pass / refused releases
    // spec-example: claude-code-plugin / refused releases
    @Test(arguments: [
        "download fails", "not an archive", "first check of the names fails", "second check of the names fails",
        "first check of the names ends badly after its count", "second check of the names ends badly after its count",
        "a name twice", "a name twice, in other letters", "a name with a dot segment",
        "a name with a letter outside ASCII", "extra file", "link inside", "path out of the directory", "program missing",
        "another version inside", "application of another version",
        "version of the application is read, and then the check fails", "not signed", "signed by someone else", "signed, not notarized",
    ])
    func aReleaseThatFailsACheckIsNotInstalled(_ flaw: String) throws {
        let home = try Home()
        try home.install("0.3.2")
        let before = home.installed
        let login = "Che VPN.app/Contents/MacOS/che-vpn-login"
        var stubs = accepts
        let archive = try home.archive(
            flaw == "another version inside" ? "0.3.9" : "0.4.0",
            app: flaw == "application of another version" ? "0.3.9" : nil
        ) { package in
            let files = FileManager.default
            switch flaw {
            case "a name twice": try home.write("x", to: package.appendingPathComponent("che-vpx"))
            case "a name with a dot segment":
                try home.write("x", to: package.appendingPathComponent("Che VPN.app/Contents/z/Resources/note"))
            case "a name with a letter outside ASCII":
                try home.write("x", to: package.appendingPathComponent("Che VPN.app/Contents/Resources/n\u{301}ote"))
            case "a name twice, in other letters":
                try home.write("x", to: package.appendingPathComponent("Che VPN.app/Contents/Resources/notx"))
            case "extra file": try home.write("x", to: package.appendingPathComponent("install.sh"))
            case "link inside":
                try files.removeItem(at: package.appendingPathComponent(login))
                try files.createSymbolicLink(
                    atPath: package.appendingPathComponent(login).path, withDestinationPath: "../../../che-vpn")
            case "path out of the directory":
                try home.write("x", to: package.appendingPathComponent("Che VPN.app/xx/xx/outside"))
            case "program missing": try files.removeItem(at: package.appendingPathComponent(login))
            case "signed by someone else", "signed, not notarized":
                // Real programs with a valid signature that is only not the publisher's.
                let contents = package.appendingPathComponent("Che VPN.app/Contents")
                for file in ["che-vpn", login, "Che VPN.app/Contents/MacOS/che-vpn-tunnel"] {
                    try files.removeItem(at: package.appendingPathComponent(file))
                    try files.copyItem(atPath: "/usr/bin/true", toPath: package.appendingPathComponent(file).path)
                }
                try home.write(
                    """
                    <?xml version="1.0" encoding="UTF-8"?>
                    <plist version="1.0"><dict><key>CFBundleShortVersionString</key><string>0.4.0</string>
                    <key>CFBundleExecutable</key><string>che-vpn-login</string></dict></plist>
                    """, to: contents.appendingPathComponent("Info.plist"))
                #expect(try sign(contents.appendingPathComponent("MacOS/che-vpn-tunnel"), as: "org.psychquant.che-vpn.tunnel") == 0)
                #expect(try sign(package.appendingPathComponent("Che VPN.app"), as: "org.psychquant.che-vpn.login") == 0)
                #expect(try sign(package.appendingPathComponent("che-vpn"), as: "org.psychquant.che-vpn.cli") == 0)
            default: break
            }
        }
        if flaw == "path out of the directory" {
            // No tool writes such a name, so it is put into the finished archive, with the same length.
            var bytes = try Data(contentsOf: archive)
            while let range = bytes.range(of: Data("/xx".utf8)) { bytes.replaceSubrange(range, with: Data("/..".utf8)) }
            try bytes.write(to: archive)
        }
        if flaw.hasPrefix("a name") {
            var bytes = try Data(contentsOf: archive)
            for (name, other) in [("che-vpx", "che-vpn"), ("Resources/notx", "Resources/NOTE"), ("Contents/z/", "Contents/./")] {
                while let range = bytes.range(of: Data(name.utf8)) { bytes.replaceSubrange(range, with: Data(other.utf8)) }
            }
            try bytes.write(to: archive)
        }
        switch flaw {
        case "download fails": stubs += "download() { return 22; }; "
        case "first check of the names fails", "second check of the names fails":
            // The release is good. Only the one call of grep cannot do its work.
            let call = flaw.hasPrefix("first") ? "-cE" : "-cvE"
            stubs += delivers(archive) + "grep() { [ \"$1\" != \(call) ] || return 2; command grep \"$@\"; }; "
        case "version of the application is read, and then the check fails":
            stubs += delivers(archive)
                + "plutil() { command plutil \"$@\" || return; [ \"$2\" != CFBundleShortVersionString ]; }; "
        case "first check of the names ends badly after its count", "second check of the names ends badly after its count":
            // It prints the count of a good release, and then fails: the count alone does not say that it looked at all.
            let call = flaw.hasPrefix("first") ? "-cE" : "-cvE"
            stubs += delivers(archive) + "grep() { [ \"$1\" != \(call) ] || { echo 0; return 2; }; command grep \"$@\"; }; "
        // unzip gives up when nobody answers its question. Here it does not ask, so that the launcher has to notice.
        case "a name twice", "a name twice, in other letters", "a name with a dot segment", "a name with a letter outside ASCII":
            stubs += delivers(archive) + "unzip() { command unzip -o \"$@\"; }; "
        case "not an archive": stubs += "download() { echo '<html>' >\"$2\"; }; "
        // The real checks. They are asked one by one below, so that the reason is the one of the row.
        case "not signed": stubs = delivers(archive)
        // Apple would refuse this one too, with the same words. Only the identity is asked for here.
        case "signed by someone else": stubs = delivers(archive) + "notarized() { :; }; "
        case "signed, not notarized": stubs = delivers(archive) + "signed_as() { codesign --verify --strict \"$1\"; }; "
        default: stubs += delivers(archive)
        }
        let result = try home.run(stubs)
        #expect(result.status == 1)
        #expect(result.output.isEmpty)
        #expect(result.messages.contains("沒有啟動任何版本") && result.messages.contains("手動安裝，但要先有 Swift 工具鏈"))
        if flaw.contains("check of the names") || flaw.hasPrefix("a name") || flaw == "path out of the directory" {
            #expect(result.messages.contains("下載的檔案內容不符"))
        }
        if flaw.contains("signed") { #expect(result.messages.contains("沒有通過簽章或公證檢查")) }
        if flaw == "signed by someone else" { #expect(result.messages.contains("failed to satisfy")) }
        if flaw == "signed, not notarized" { #expect(result.messages.contains("failed to satisfy")) }
        #expect(home.installed == before)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: home.active.path).hasSuffix("0000000000000000"))
    }

    // spectra-scenario: claude-code-plugin / The directory of the release is there already / the directory of the release exists already
    // spec-example: claude-code-plugin / the directory of the release exists already
    @Test(arguments: ["sound", "not signed", "program of another version", "application of another version", "others can write", "a link"])
    func anExistingDirectoryIsCheckedBeforeItIsUsed(_ state: String) throws {
        let home = try Home()
        let archive = try home.archive("0.4.0")
        #expect(try home.run(delivers(archive) + accepts).status == 0)
        let build = URL(fileURLWithPath: try FileManager.default.destinationOfSymbolicLink(atPath: home.active.path))
        try FileManager.default.removeItem(at: home.active)
        try FileManager.default.removeItem(at: home.command)
        let plist = build.appendingPathComponent("Che VPN.app/Contents/Info.plist")
        switch state {
        case "not signed": try home.write("changed", to: build.appendingPathComponent("mark"))
        case "program of another version":
            try home.write(Home.program("0.3.9"), to: build.appendingPathComponent("che-vpn"))
        case "application of another version":
            let text = try String(contentsOf: plist, encoding: .utf8)
            try home.write(text.replacingOccurrences(of: "0.4.0", with: "0.3.9"), to: plist)
        case "others can write":
            try FileManager.default.setAttributes([.posixPermissions: 0o666], ofItemAtPath: plist.path)
            try home.write(
                "#!/bin/sh\ntouch \"$HOME/ran\"\necho che-vpn 0.4.0\n", to: build.appendingPathComponent("che-vpn"))
        case "a link":
            let elsewhere = home.url.appendingPathComponent("elsewhere")
            try FileManager.default.moveItem(at: build, to: elsewhere)
            try FileManager.default.createSymbolicLink(atPath: build.path, withDestinationPath: elsewhere.path)
        default: break
        }
        let result = try home.run(delivers(archive) + "verify() { [ ! -e \"$1/mark\" ]; }; ")
        let sound = state == "sound"
        #expect(result.status == (sound ? 0 : 1))
        #expect(result.output == (sound ? "SERVING 0.4.0\n" : ""))
        for link in [home.active, home.command] {
            #expect(((try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) != nil) == sound)
        }
        #expect(FileManager.default.fileExists(atPath: plist.path))
        // Nothing in a directory that others can change is run, not even to ask for its version.
        if state == "others can write" {
            #expect(!FileManager.default.fileExists(atPath: home.url.appendingPathComponent("ran").path))
        }
    }

    // spectra-scenario: claude-code-plugin / The archive carries permissions of its own / permissions of the installed files
    // spec-example: claude-code-plugin / permissions of the installed files
    @Test(arguments: [0o4755, 0o777, 0o666, 0o700, 0o600])
    func installedFilesCanBeChangedOnlyByTheirOwner(packed: Int) throws {
        let home = try Home()
        let tunnel = "Che VPN.app/Contents/MacOS/che-vpn-tunnel"
        let note = "Che VPN.app/Contents/Resources/note"
        let archive = try home.archive("0.4.0") { package in
            for item in [tunnel, note, "Che VPN.app/Contents/MacOS"] where !item.hasSuffix("MacOS") || packed == 0o777 {
                try FileManager.default.setAttributes(
                    [.posixPermissions: packed], ofItemAtPath: package.appendingPathComponent(item).path)
            }
        }
        #expect(try home.run(delivers(archive) + accepts).status == 0)
        let root = home.active.resolvingSymlinksInPath()
        func mode(_ item: String) throws -> Int? {
            try FileManager.default.attributesOfItem(atPath: root.appendingPathComponent(item).path)[.posixPermissions] as? Int
        }
        #expect(try mode(tunnel) == 0o755)
        #expect(try mode(note) == 0o644)
        for directory in ["", "Che VPN.app", "Che VPN.app/Contents/MacOS"] { #expect(try mode(directory) == 0o755) }
    }

    // spectra-scenario: claude-code-plugin / The signatures are checked / identity of the programs
    // spec-example: claude-code-plugin / identity of the programs
    @Test func eachProgramHasItsOwnIdentityAndIsNotarized() throws {
        let home = try Home()
        let archive = try home.archive("0.4.0")
        let result = try home.run(
            delivers(archive)
                + "codesign() { for last; do :; done; echo \"${last##*/}|$*\" >>\"$HOME/checks\"; }; ")
        #expect(result.status == 0, "\(result.messages)")
        let checks = try String(contentsOf: home.url.appendingPathComponent("checks"), encoding: .utf8)
            .split(separator: "\n").map(String.init)
        for (name, identifier) in [
            ("che-vpn", "org.psychquant.che-vpn.cli"), ("Che VPN.app", "org.psychquant.che-vpn.login"),
            ("che-vpn-tunnel", "org.psychquant.che-vpn.tunnel"),
        ] {
            let check = checks.first { $0.hasPrefix(name + "|") && $0.contains("identifier \"\(identifier)\"") }
            #expect(check?.contains("certificate leaf[subject.OU] = \"6W377FS7BS\"") == true, "\(name)")
            #expect(check?.contains("anchor apple generic") == true, "\(name)")
        }
        for name in ["che-vpn", "Che VPN.app"] {
            #expect(checks.contains { $0.hasPrefix(name + "|") && $0.contains("--check-notarization") }, "\(name)")
        }
    }

    // spectra-scenario: claude-code-plugin / Something else is in the place of a link / files that belong to someone else
    // spec-example: claude-code-plugin / files that belong to someone else
    @Test(arguments: [
        "command is a file", "command links elsewhere", "active is a directory", "active links elsewhere",
        "active links past a build directory", "active links to a name with a line break", "command is a program that is new enough",
    ])
    func theLauncherDoesNotReplaceWhatItDidNotCreate(_ obstacle: String) throws {
        let home = try Home()
        let files = FileManager.default
        let mine = home.url.appendingPathComponent("mine")
        try home.write("mine", to: mine.appendingPathComponent("che-vpn"))
        try files.createDirectory(at: home.libexec, withIntermediateDirectories: true)
        try files.createDirectory(at: home.command.deletingLastPathComponent(), withIntermediateDirectories: true)
        let place = obstacle.hasPrefix("command") ? home.command : home.active
        switch obstacle {
        case "command is a file": try home.write("mine", to: place)
        case "command is a program that is new enough":
            try home.write("#!/bin/sh\ntouch \"$HOME/ran\"\necho che-vpn 9.0.0\n", to: place)
        case "active is a directory": try files.createDirectory(at: place, withIntermediateDirectories: true)
        case "active links to a name with a line break":
            // A shell drops the line break when it reads the link, and would look at the other directory.
            let build = home.libexec.path + "/che-vpn-build-0000000000000000"
            for (path, ran) in [(build, ""), (build + "\n", "touch \"$HOME/ran\"\n")] {
                try home.write("#!/bin/sh\n\(ran)echo che-vpn 9.0.0\n", to: URL(fileURLWithPath: path + "/che-vpn"))
            }
            try files.createSymbolicLink(atPath: place.path, withDestinationPath: build + "\n")
            try files.createSymbolicLink(atPath: home.command.path, withDestinationPath: place.path + "/che-vpn")
        case "active links past a build directory":
            try files.createSymbolicLink(
                atPath: place.path, withDestinationPath: home.libexec.path + "/che-vpn-build-0000000000000000/../../mine")
        default: try files.createSymbolicLink(atPath: place.path, withDestinationPath: mine.path)
        }
        let before = try files.attributesOfItem(atPath: place.path)[.systemFileNumber] as? Int
        let result = try home.run(delivers(try home.archive("0.4.0")) + accepts)
        #expect(result.status == 1 && result.output.isEmpty)
        #expect(result.messages.contains("沒有執行，也沒有覆寫"))
        #expect(!files.fileExists(atPath: home.url.appendingPathComponent("ran").path))
        #expect(!files.fileExists(atPath: home.url.appendingPathComponent("asked").path))
        #expect(try files.attributesOfItem(atPath: place.path)[.systemFileNumber] as? Int == before)
    }

    // spectra-scenario: claude-code-plugin / The launcher runs where Che VPN cannot / computers it does not run on
    // spec-example: claude-code-plugin / computers it does not run on
    @Test(arguments: [
        ("system_version() { echo 14.7; }", "macOS 15"), ("user_id() { echo 0; }", "系統管理員"),
        ("wanted_version() { echo '1; rm'; }", "讀不到 plugin 的版本"), ("", "沒有設定家目錄"),
    ])
    func theLauncherStopsBeforeDoingAnything(stub: String, message: String) throws {
        let home = try Home()
        try home.install("0.4.0")
        try home.write(
            "#!/bin/sh\ntouch '\(home.url.path)/ran'\necho che-vpn 0.4.0\n",
            to: home.active.resolvingSymlinksInPath().appendingPathComponent("che-vpn"))
        let result = try home.run(stub, environment: stub.isEmpty ? ["HOME": ""] : [:])
        #expect(result.status == 1 && result.output.isEmpty)
        #expect(result.messages.contains(message))
        #expect(!FileManager.default.fileExists(atPath: home.url.appendingPathComponent("ran").path))
    }

    // spectra-scenario: claude-code-plugin / The files of the plugin are read
    // spectra-scenario: claude-code-plugin / The files of the plugin are read / contents of the plugin
    // spec-example: claude-code-plugin / contents of the plugin
    @Test func thePluginNamesTheVersionOfThisProgram() throws {
        let plugin = repository.appendingPathComponent("plugin")
        func object(_ path: String) throws -> [String: Any] {
            let data = try Data(contentsOf: plugin.appendingPathComponent(path))
            return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        let manifest = try object(".claude-plugin/plugin.json")
        #expect(manifest["name"] as? String == "che-vpn")
        #expect(manifest["version"] as? String == Command.version)
        let printed = try Home().execute(
            Bundle(for: Home.self).bundleURL.deletingLastPathComponent().appendingPathComponent("che-vpn").path, ["--version"],
            environment: [:])
        #expect(printed.output == "che-vpn \(Command.version)\n")
        let servers = try #require(try object(".mcp.json")["mcpServers"] as? [String: [String: Any]])
        #expect(Array(servers.keys) == ["vpn"])
        let server = try #require(servers["vpn"])
        #expect(server["command"] as? String == "/bin/bash")
        #expect(server["args"] as? [String] == ["-p", "${CLAUDE_PLUGIN_ROOT}/scripts/serve.sh"])
        #expect(server["env"] == nil)
        #expect(FileManager.default.fileExists(atPath: launcher.path))
        // bash 3.2 reads the start of a Chinese character into the name of a variable before it.
        let script = try String(contentsOf: launcher, encoding: .utf8)
        #expect(script.firstMatch(of: /\$[A-Za-z_][A-Za-z_0-9]*[^\x00-\x7f]/) == nil)
        #expect(!FileManager.default.fileExists(atPath: plugin.appendingPathComponent("bin").path))
        // Claude Code copies this directory only: the licence has to be in it.
        #expect(
            try Data(contentsOf: plugin.appendingPathComponent("LICENSE"))
                == Data(contentsOf: repository.appendingPathComponent("LICENSE")))
    }

    // spectra-scenario: claude-code-plugin / Somebody looks for a switch / what the launcher reads from outside
    // spec-example: claude-code-plugin / what the launcher reads from outside
    @Test func theLauncherHasNoSettingOfItsOwn() throws {
        let script = try String(contentsOf: launcher, encoding: .utf8)
            .split(separator: "\n").filter { !$0.drop { $0 == " " }.hasPrefix("#") }.joined(separator: "\n")
        var read = Set(script.matches(of: /\$\{?#?([A-Za-z_][A-Za-z_0-9]*)/).map { String($0.1) })
        for inner in script.matches(of: /\(\(([^)]*)\)\)/) {
            read.formUnion(inner.1.matches(of: /(?:^|[^$#0-9A-Za-z_])([A-Za-z_][A-Za-z_0-9]*)/).map { String($0.1) })
        }
        var made = Set(script.matches(of: /(?:^|[\s;({])([A-Za-z_][A-Za-z_0-9]*)=/).map { String($0.1) })
        for line in script.matches(of: /(?:^|\n) *(?:local|read -r -a|for|IFS=\. read -r -a) ([^\n;]*)/) {
            made.formUnion(line.1.matches(of: /[A-Za-z_][A-Za-z_0-9]*/).map { String($0.0) })
        }
        #expect(read.subtracting(made) == ["HOME", "BASH_SOURCE", "BASH_REMATCH"])
        // No other way to a setting, and no argument of the program.
        #expect(script.firstMatch(of: /\b(eval|source|printenv|getopts|defaults|launchctl)\b|\benv\b|\$\{!/) == nil)
        let main = try #require(script.range(of: "\nmain() {"))
        #expect(script[main.lowerBound...].firstMatch(of: /\$[1-9@*]|\$\{[1-9@*]/) == nil)
    }

    // spectra-scenario: claude-code-plugin / The person has settings that change the tools / settings of the person that change the tools
    // spec-example: claude-code-plugin / settings of the person that change the tools
    @Test(arguments: [
        ["GREP_OPTIONS": "-x"], ["GREP_OPTIONS": "-v"], ["UNZIP": "-j"], ["UNZIPOPT": "-j"],
        ["PERL5OPT": "-Mnothing"],
    ])
    func settingsInTheEnvironmentDoNotChangeTheChecks(_ environment: [String: String]) throws {
        let good = try Home()
        let accepted = try good.run(delivers(try good.archive("0.4.0")) + accepts, environment: environment)
        #expect(accepted.status == 0 && accepted.output == "SERVING 0.4.0\n", "\(accepted.messages)")

        let bad = try Home()
        let archive = try bad.archive("0.4.0") {
            try bad.write("x", to: $0.appendingPathComponent("Che VPN.app/xx/xx/outside"))
        }
        var bytes = try Data(contentsOf: archive)
        while let range = bytes.range(of: Data("/xx".utf8)) { bytes.replaceSubrange(range, with: Data("/..".utf8)) }
        try bytes.write(to: archive)
        let refused = try bad.run(delivers(archive) + accepts, environment: environment)
        #expect(refused.status == 1 && refused.output.isEmpty)
        #expect(bad.installed.isEmpty)
    }

    // spectra-scenario: claude-code-plugin / The shell of the person is set up to change commands
    // spectra-scenario: claude-code-plugin / The shell of the person is set up to change commands / shell settings of the person
    // spec-example: claude-code-plugin / shell settings of the person
    @Test(arguments: ["function", "start file"])
    func shellSettingsDoNotReachTheLauncher(_ setting: String) throws {
        let home = try Home()
        // New enough, so that nothing is downloaded.
        try home.install("99.0.0")
        let file = home.url.appendingPathComponent("startup")
        try home.write("touch \"$HOME/read\"\nsw_vers() { echo 10.0; }\n", to: file)
        let environment =
            setting == "function" ? ["BASH_FUNC_sw_vers%%": "() { echo 10.0; }"] : ["BASH_ENV": file.path]
        let result = try home.runAsConfigured(environment)
        #expect(result.status == 0 && result.output == "SERVING 99.0.0\n", "\(result.messages)")
        #expect(!FileManager.default.fileExists(atPath: home.url.appendingPathComponent("read").path))
    }

    // spectra-scenario: claude-code-plugin / The shell of the person is set up to change commands
    // spectra-scenario: claude-code-plugin / The shell of the person is set up to change commands / shell settings of the person
    // spec-example: claude-code-plugin / shell settings of the person
    @Test func shellSettingsDoNotReachALauncherThatTakesTheLock() throws {
        let home = try Home()
        // Only the command is missing: the launcher, started as Claude Code starts it, takes the lock and downloads
        // nothing.
        try home.install("99.0.0")
        try FileManager.default.removeItem(at: home.command)
        defer { _ = try? tool("/usr/bin/pkill", "-f", home.url.path) }
        func leaves(_ mark: String) -> String { "() { echo x >> \"$HOME/read\"; \(mark); }" }
        let result = try home.runAsConfigured([
            "BASH_FUNC_[%%": leaves("return 0"), "BASH_FUNC_kill%%": leaves("return 0"),
            "BASH_FUNC_sleep%%": leaves("return 0"), "BASH_FUNC_pgrep%%": leaves("return 0"),
        ])
        #expect(result.status == 0 && result.output == "SERVING 99.0.0\n", "\(result.messages)")
        #expect(!FileManager.default.fileExists(atPath: home.url.appendingPathComponent("read").path))
    }

    // spectra-scenario: claude-code-plugin / The shell of the person is set up to change commands
    // spectra-scenario: claude-code-plugin / The shell of the person is set up to change commands / shell settings of the person
    // spec-example: claude-code-plugin / shell settings of the person
    @Test func shellSettingsDoNotReachTheHolderOfTheLock() throws {
        let home = try Home()
        try FileManager.default.createDirectory(at: home.libexec, withIntermediateDirectories: true)
        // A test that always succeeds would keep the holder waiting for a working directory that is gone. It does not
        // get the output that this test reads to its end, and is not left behind.
        defer { _ = try? tool("/usr/bin/pkill", "-f", home.url.path) }
        let result = try home.execute(
            "/bin/bash",
            ["-p", "-c", ". \"$1\"; WORK=\"$(mktemp -d \"$BASE/.w.XXXXXX\")\"; lock >/dev/null || exit 3; "
                + "rm -rf \"$WORK\"; for i in $(seq 50); do kill -0 \"$HOLDER\" 2>/dev/null || exit 0; sleep 0.1; done; "
                + "kill \"$HOLDER\"; exit 4", "test", launcher.path],
            environment: ["BASH_FUNC_[%%": "() { return 0; }", "BASH_FUNC_kill%%": "() { return 0; }"])
        #expect(result.status == 0, "\(result.messages)")
    }

    // spectra-scenario: claude-code-plugin / The release is downloaded / the download
    // spec-example: claude-code-plugin / the download
    @Test func theReleaseIsFetchedOverHTTPSFromThisRepository() throws {
        let home = try Home()
        let archive = try home.archive("0.5.0")
        let stubs = try curl(
            home,
            """
            printf '%s\\n' "$@" >"$HOME/arguments"
            while [ "$1" != --output ]; do shift; done
            cp '\(archive.path)' "$2"
            """)
        let result = try home.run(stubs + realDownload + accepts, wanted: "0.5.0")
        #expect(result.status == 0, "\(result.messages)")
        let arguments = try String(contentsOf: home.url.appendingPathComponent("arguments"), encoding: .utf8)
            .split(separator: "\n").map(String.init)
        #expect(arguments.first == "-q")
        #expect(arguments.last == "https://github.com/MacHelpdesk/che-vpn/releases/download/v0.5.0/che-vpn-0.5.0-macos.zip")
        for (option, value) in [("--proto", "=https"), ("--proto-redir", "=https")] {
            let place = try #require(arguments.firstIndex(of: option))
            #expect(arguments[place + 1] == value)
        }
        #expect(arguments.contains("--fail"))
    }

    // spectra-scenario: claude-code-plugin / The installation is interrupted / an installation is interrupted
    // spec-example: claude-code-plugin / an installation is interrupted
    @Test(arguments: [SIGTERM, SIGINT, SIGHUP, SIGKILL])
    func anInterruptedInstallationLeavesNothingForGood(_ signal: Int32) throws {
        let home = try Home()
        try home.install("0.3.2")
        let before = home.installed
        let started = home.url.appendingPathComponent("started")
        let clock = ContinuousClock()
        var begin = clock.now
        let stubs = try curl(home, "echo $$ >\"$HOME/started.new\"; mv \"$HOME/started.new\" \"$HOME/started\"; exec sleep 20\n")
        let result = try home.run(stubs + realDownload) { process in
            // How long the launcher takes to get here depends on the load of the computer. What is measured is the end.
            while !FileManager.default.fileExists(atPath: started.path), clock.now - begin < .seconds(60) { usleep(20_000) }
            begin = clock.now
            kill(process.processIdentifier, signal)
        }
        #expect(clock.now - begin < .seconds(10))
        #expect(result.status != 0 && result.output.isEmpty)
        let left = home.installed.filter { !before.contains($0) }
        let text = try String(contentsOf: started, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        let download = try #require(Int32(text))
        if signal == SIGKILL {
            #expect(left.count == 1 && left[0].hasPrefix(".che-vpn-download."))
            kill(download, SIGKILL)
        } else {
            #expect(left.isEmpty)
            // The download itself has ended, not only the shell around it.
            for _ in 0..<100 where kill(download, 0) == 0 { usleep(20_000) }
            #expect(kill(download, 0) != 0)
        }
        // What could not be removed then is removed by the next installation; a directory in use is kept.
        let inUse = ".che-vpn-download.\(ProcessInfo.processInfo.processIdentifier).used"
        try FileManager.default.createDirectory(
            at: home.libexec.appendingPathComponent(inUse), withIntermediateDirectories: true)
        #expect(try home.run(delivers(try home.archive("0.4.0")) + accepts).status == 0)
        #expect(home.installed.filter { $0.hasPrefix(".") } == [inUse])
    }

    // spectra-scenario: claude-code-plugin / The installation is interrupted / an installation is interrupted
    // spec-example: claude-code-plugin / an installation is interrupted
    @Test func aSignalRightAfterTheDownloadBeganEndsItToo() throws {
        let home = try Home()
        let marker = "\(Int.random(in: 100_000...999_999))"
        defer { _ = try? tool("/usr/bin/pkill", "-f", "sleep \(marker)") }
        // Between the start of the download and the line that notes its number.
        let result = try home.run(
            "download() { exec /bin/sleep \(marker) 3>&-; }; "
                + "set -T; trap '[ \"$BASH_COMMAND\" != \"DOWNLOAD=\\$!\" ] || { touch \"$HOME/reached\"; kill -TERM $$; }' DEBUG; ")
        #expect(result.status != 0 && result.output.isEmpty)
        #expect(FileManager.default.fileExists(atPath: home.url.appendingPathComponent("reached").path))
        #expect(try tool("/usr/bin/pgrep", "-f", "sleep \(marker)") != 0)
        #expect(home.installed.isEmpty)
        let next = try home.run(delivers(try home.archive("0.4.0")) + accepts)
        #expect(next.status == 0 && next.output == "SERVING 0.4.0\n", "\(next.messages)")
        #expect(home.installed.filter { $0.hasPrefix(".") }.isEmpty)
    }

    // spectra-scenario: claude-code-plugin / The installation is interrupted / an installation is interrupted
    // spec-example: claude-code-plugin / an installation is interrupted
    @Test func aSignalWhileTheLockIsAskedForLeavesNothingWaiting() throws {
        let home = try Home()
        let archive = try home.archive("0.4.0")
        try FileManager.default.createDirectory(at: home.libexec, withIntermediateDirectories: true)
        // Another launcher has the lock, and the signal comes before the number of the program that waits for it is noted.
        let lock = home.libexec.path + "/.che-vpn-install.lock"
        let other = Process()
        other.executableURL = URL(fileURLWithPath: "/usr/bin/lockf")
        let ready = home.url.appendingPathComponent("ready").path
        other.arguments = ["-k", lock, "/bin/sh", "-c", "touch \"$0\"; exec /bin/sleep 60", ready]
        try other.run()
        for _ in 0..<500 where !FileManager.default.fileExists(atPath: ready) { usleep(10_000) }
        try #require(FileManager.default.fileExists(atPath: ready))
        defer { kill(other.processIdentifier, SIGTERM); other.waitForEnd() }
        let result = try home.run(
            delivers(archive) + accepts
                // Only when the program really waits for the lock.
                + "set -T; trap '[ \"$BASH_COMMAND\" != \"HOLDER=\\$!\" ] || { "
                + "for i in $(seq 200); do ! ps -o comm= -p $! | grep lockf >/dev/null || break; sleep 0.05; done; "
                // Another program has the lock: one that is still there after a second can only be waiting for it.
                + "sleep 1; ps -o comm= -p $! | grep lockf >/dev/null && touch \"$HOME/asks\"; "
                + "echo $! > \"$HOME/reached\"; kill -TERM $$; }' DEBUG; ")
        #expect(result.status != 0 && result.output.isEmpty)
        #expect(FileManager.default.fileExists(atPath: home.url.appendingPathComponent("asks").path))
        let waiting = try String(contentsOf: home.url.appendingPathComponent("reached"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(try tool("/bin/ps", "-p", try #require(Int32(waiting).map(String.init))) != 0)
        #expect(other.isRunning)
        #expect(home.installed.isEmpty)
    }

    // spectra-scenario: claude-code-plugin / A check fails after it printed its result / a check that fails after its result
    // spec-example: claude-code-plugin / a check that fails after its result
    @Test func anAccountNumberThatIsNotCertainIsNone() throws {
        // id is asked when the script is read, before the stubs: it stands in the environment here, which bash takes
        // without -p.
        let home = try Home()
        try home.install("0.4.0")
        let result = try home.execute(
            "/bin/bash", ["-c", ". \"$1\"; main", "test", launcher.path],
            environment: ["BASH_FUNC_id%%": "() { command id \"$@\"; return 1; }"])
        #expect(result.status == 1 && result.output.isEmpty)
        #expect(result.messages.contains("無法確認使用者的帳號"), "\(result.messages)")
    }

    // spectra-scenario: claude-code-plugin / A check fails after it printed its result / a check that fails after its result
    // spec-example: claude-code-plugin / a check that fails after its result
    @Test(arguments: ["sort", "awk", "find"]) func aCheckThatFailsAfterItsResultCountsAsFailed(_ name: String) throws {
        let home = try Home()
        try home.install("0.4.0")
        let sound = try home.run()
        #expect(sound.status == 0 && sound.output == "SERVING 0.4.0\n")
        let result = try home.run("\(name)() { command \(name) \"$@\"; return 1; }; ")
        #expect(result.status == 1 && result.output.isEmpty, "\(result.output)")
        #expect(result.messages.contains("其他帳號可以改寫"), "\(result.messages)")
    }

    // spectra-scenario: claude-code-plugin / A signal comes between the two links
    // spectra-scenario: claude-code-plugin / A signal comes between the two links / a signal while the links are changed
    // spec-example: claude-code-plugin / a signal while the links are changed
    @Test(arguments: [
        ("the link of the command was just made", false, false), ("the link of the command was just made", true, false),
        ("the version was just switched", false, true), ("the version was just switched", true, true),
        ("the link of the command was just made, and again before the cleaning", true, false),
        ("the link of the command was just made, and again during the cleaning", true, false),
        ("the new version was just put in its place, and again during the cleaning", true, false),
    ])
    func aSignalBetweenTheLinksLeavesOneSoundState(_ when: String, _ installed: Bool, _ active: Bool) throws {
        let home = try Home()
        if installed {
            try home.install("0.3.2")
            // The command is missing, so that this launcher makes it.
            try FileManager.default.removeItem(at: home.command)
        }
        let archive = try home.archive("0.4.0")
        // The launcher gets the signal right after the real function returned, before its next line.
        let name = active ? "switch_to" : "link"
        let condition = active ? "true" : "[ \"$2\" = \"$CLI\" ]"
        var stubs = delivers(archive) + accepts
        if when.hasPrefix("the new version was just put") {
            stubs += "mv() { command mv \"$@\" || return 1; if [ \"$1\" = \"$WORK/package\" ]; then kill -TERM $$; fi; }; "
        } else {
            stubs += "eval \"real_$(declare -f \(name))\"; "
                + "\(name)() { real_\(name) \"$@\" || return 1; if \(condition); then kill -TERM $$; fi; }; "
        }
        if when.hasSuffix("before the cleaning") {
            // The same one twice: the second comes while the launcher acts on the first.
            stubs += "set -T; trap '[ \"$BASH_COMMAND\" != \"exit 1\" ] || kill -TERM $$' DEBUG; "
        }
        if when.hasSuffix("during the cleaning") {
            // The person presses the keys twice.
            stubs += "eval \"real_$(declare -f in_use)\"; in_use() { kill -INT $$; real_in_use; }; "
        }
        let result = try home.run(stubs)
        #expect(result.status != 0 && result.output.isEmpty, "\(result.messages)")
        let files = FileManager.default
        let command = try? files.destinationOfSymbolicLink(atPath: home.command.path)
        let version = try? files.destinationOfSymbolicLink(atPath: home.active.path)
        if active {
            // The new version is in use: its directory and both links stay.
            #expect(command == home.active.path + "/che-vpn")
            #expect(version.map { !$0.hasSuffix("0000000000000000") && files.fileExists(atPath: $0) } == true)
        } else {
            // Nothing changed: the link of the command is gone again, and so is the directory of the new version.
            #expect(command == nil)
            #expect(version?.hasSuffix("0000000000000000") == (installed ? true : nil))
        }
        #expect(home.installed.filter { $0.hasPrefix(".") }.isEmpty)
        #expect(home.installed.filter { $0.hasPrefix("che-vpn-build-") }.count == (active && installed ? 2 : active || installed ? 1 : 0))
        // And the next launcher starts the version it wants.
        let next = try home.run(delivers(archive) + accepts)
        #expect(next.status == 0 && next.output == "SERVING 0.4.0\n", "\(next.messages)")
    }

    // spectra-scenario: claude-code-plugin / Two launchers install at the same time / two launchers install at the same time
    // spec-example: claude-code-plugin / two launchers install at the same time
    @Test(arguments: ["the same version", "a newer version"])
    func twoLaunchersLeaveOneSoundInstallation(_ other: String) throws {
        let home = try Home()
        try home.install("0.3.2")
        let first = try home.archive("0.4.0")
        let newer = other == "a newer version"
        let version = newer ? "0.5.0" : "0.4.0"
        // This launcher stops inside its change of the installation until the other one is done. With the lock the other
        // one cannot get done, and the wait ends after four seconds.
        let pause = """
            link() { [ -e "$HOME/inside" ] || { touch "$HOME/inside"; \
            for _ in $(seq 40); do [ -e "$HOME/done" ] && break; sleep 0.1; done; }; \
            ln -s "$1" "$WORK/link" && mv -fh "$WORK/link" "$2"; };
            """
        let second = try Home()
        let otherArchive = newer ? try second.archive("0.5.0") : first
        let gathered = Outcomes()
        DispatchQueue.concurrentPerform(iterations: 2) { index in
            if index == 1 {
                for _ in 0..<500 where !FileManager.default.fileExists(atPath: home.url.appendingPathComponent("inside").path) {
                    usleep(20_000)
                }
            }
            let outcome = try? home.run(
                index == 0 ? delivers(first) + accepts + pause : delivers(otherArchive) + accepts,
                wanted: index == 0 ? "0.4.0" : version)
            if index == 1 {
                FileManager.default.createFile(atPath: home.url.appendingPathComponent("done").path, contents: nil)
            }
            if let outcome { gathered.add(outcome) }
        }
        let results = gathered.all
        #expect(results.count == 2 && results.allSatisfy { $0.status == 0 })
        #expect(results.contains { $0.output == "SERVING \(version)\n" })
        let after = try home.run(wanted: version)
        #expect(after.status == 0 && after.output == "SERVING \(version)\n", "\(after.messages)")
        let directory = home.active.resolvingSymlinksInPath().path
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory).sorted() == ["Che VPN.app", "che-vpn"])
        #expect(!home.installed.contains { $0.hasPrefix(".") })
    }

    // spectra-scenario: claude-code-plugin / A newer version appears during the download / a newer version is there when the change is made
    // spec-example: claude-code-plugin / a newer version is there when the change is made
    @Test func aNewerVersionThatAppearedMeanwhileStays() throws {
        let home = try Home()
        let archive = try home.archive("0.4.0")
        let build = home.libexec.path + "/che-vpn-build-1111111111111111"
        try home.write(Home.program("0.5.0"), to: home.url.appendingPathComponent("newer"))
        // It appears after the download was checked and before this launcher changes anything.
        let stubs = """
            verify() { [ -e '\(build)' ] || { mkdir '\(build)'; cp "$HOME/newer" '\(build)/che-vpn'; ln -s '\(build)' "$ACTIVE"; }; };
            """
        let result = try home.run(delivers(archive) + stubs)
        #expect(result.status == 0 && result.output == "SERVING 0.5.0\n", "\(result.messages)")
        #expect(home.installed == ["che-vpn", "che-vpn-build-1111111111111111"])
    }

    // spectra-scenario: claude-code-plugin / Only the link of the command is missing / only the command is missing
    // spec-example: claude-code-plugin / only the command is missing
    @Test func anInstallationWithoutItsCommandIsCompletedWithoutADownload() throws {
        let home = try Home()
        try home.install("0.5.0")
        try FileManager.default.removeItem(at: home.command)
        let result = try home.run(delivers(try home.archive("0.4.0")) + accepts)
        #expect(result.status == 0 && result.output == "SERVING 0.5.0\n", "\(result.messages)")
        #expect(!FileManager.default.fileExists(atPath: home.url.appendingPathComponent("asked").path))
    }

    // spectra-scenario: claude-code-plugin / The change fails at the last step / the last step fails
    // spec-example: claude-code-plugin / the last step fails
    @Test(arguments: [true, false]) func aFailureInTheLastStepLeavesTheOldVersion(installed: Bool) throws {
        let home = try Home()
        if installed { try home.install("0.3.2") }
        let links = { [home.active, home.command].map { try? FileManager.default.destinationOfSymbolicLink(atPath: $0.path) } }
        let (before, linked) = (home.installed, links())
        let result = try home.run(delivers(try home.archive("0.4.0")) + accepts + activeCannotBeReplaced)
        #expect(result.status == 1 && result.output.isEmpty)
        #expect(home.installed == before)
        #expect(links() == linked)
    }

    // spectra-scenario: claude-code-plugin / Links are left over / links left over
    // spec-example: claude-code-plugin / links left over
    @Test(arguments: ["both links", "only the link of the version, and the command cannot be linked"])
    func linksLeftOverLeadToTheNewVersion(_ left: String) throws {
        let home = try Home()
        let archive = try home.archive("0.4.0")
        // Somebody removed the directory of this very release by hand, and the links still lead there.
        let sum = SHA256.hash(data: try Data(contentsOf: archive)).map { String(format: "%02x", $0) }.joined()
        for directory in [home.libexec, home.command.deletingLastPathComponent()] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let build = home.libexec.path + "/che-vpn-build-" + sum.prefix(16)
        try FileManager.default.createSymbolicLink(atPath: home.active.path, withDestinationPath: build)
        if left == "both links" {
            try FileManager.default.createSymbolicLink(atPath: home.command.path, withDestinationPath: home.active.path + "/che-vpn")
            // Nothing has to be linked: a launcher that tries anyway fails here.
            let result = try home.run(delivers(archive) + accepts + activeCannotBeReplaced)
            #expect(result.status == 0 && result.output == "SERVING 0.4.0\n", "\(result.messages)")
        } else {
            let stub = "mv() { [ \"$1\" = -fh ] && [ \"$3\" = \"$CLI\" ] && return 1; command mv \"$@\"; }; "
            let result = try home.run(delivers(archive) + accepts + stub)
            #expect(result.status == 1 && result.output.isEmpty)
            // The version could not be reached before, and it cannot now.
            #expect(!FileManager.default.fileExists(atPath: build))
            #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: home.command.path)) == nil)
        }
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: home.active.path) == build)
    }

    // spectra-scenario: claude-code-plugin / The path of the home directory is unusual / home directories
    // spec-example: claude-code-plugin / home directories
    @Test(arguments: ["a [b] *", "plain", "linked", "harmless rules", "links of make install",
        "ends with a line break\n", "given with .. in it"]) func theHomeDirectoryIsNotAPattern(_ name: String) throws {
        let outer = try Home()
        let home = try Home(inside: outer.url.appendingPathComponent(name))
        try home.install("0.3.2")
        if name == "harmless rules" {
            // Every home directory of macOS has one that denies. The others let the person write and others read.
            for item in [home.url, home.url.appendingPathComponent(".local"), home.libexec] {
                try rule("everyone deny writeextattr", on: item)
                try rule("user:\(NSUserName()) allow add_file", on: item)
                try rule("user:\(NSUserName()) allow delete_child", on: item, inherited: true)
                try rule("everyone allow list,search", on: item)
            }
        }
        if name == "linked" {
            let local = home.url.appendingPathComponent(".local")
            let elsewhere = outer.url.appendingPathComponent("elsewhere")
            try FileManager.default.moveItem(at: local, to: elsewhere)
            try FileManager.default.createSymbolicLink(atPath: local.path, withDestinationPath: elsewhere.path)
        }
        if name == "links of make install" {
            // make install keeps exactly two slashes at the start of a path in its links.
            for link in [home.active, home.command] {
                let target = try FileManager.default.destinationOfSymbolicLink(atPath: link.path)
                try FileManager.default.removeItem(at: link)
                try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "/" + target)
            }
        }
        if name.hasSuffix("\n") {
            // Exactly as make install writes it: the line break is a part of the name.
            let result = try home.run(delivers(try home.archive("0.4.0")) + accepts, environment: ["HOME": home.url.path])
            #expect(result.status == 0 && result.output == "SERVING 0.4.0\n", "\(result.messages)")
            return
        }
        if name.contains("..") {
            // make install keeps the .. in its links.
            try FileManager.default.createDirectory(at: outer.url.appendingPathComponent("x"), withIntermediateDirectories: true)
            let given = outer.url.path + "/x/../" + name
            for link in [home.active, home.command] {
                let target = try FileManager.default.destinationOfSymbolicLink(atPath: link.path)
                try FileManager.default.removeItem(at: link)
                try FileManager.default.createSymbolicLink(
                    atPath: link.path, withDestinationPath: given + target.dropFirst(home.url.path.count))
            }
            let result = try home.run(delivers(try home.archive("0.4.0")) + accepts, environment: ["HOME": given])
            #expect(result.status == 0 && result.output == "SERVING 0.4.0\n", "\(result.messages)")
            return
        }
        // With slashes at the end, and two at the start.
        let result = try home.run(
            delivers(try home.archive("0.4.0")) + accepts, environment: ["HOME": home.url.path.replacingOccurrences(of: "/private", with: "//private") + "//"])
        #expect(result.status == 0 && result.output == "SERVING 0.4.0\n", "\(result.messages)")
    }

    // spectra-scenario: claude-code-plugin / Other accounts can write what would be run / others can write what would be run
    // spec-example: claude-code-plugin / others can write what would be run
    @Test(arguments: ["0.3.2", "0.4.0", "none", "not even .local"], [
        "", ".local", ".local/bin", ".local/libexec", "the installed program", "another file beside it",
        "an access rule on the installed program", "an access rule on .local/libexec",
        ".local is a link to an open directory", ".local is a link into an open directory",
        ".local/libexec is a link to an open directory",
        ".local/libexec is a link to a directory with an access rule",
        "the home directory, .local is a link to a private one", "a link on the way lies in an open directory",
        "one access rule among many", "access rule on the home directory",
        "the home directory, as open as /tmp", ".local is a link to a name with a line break",
        ".local lies on a volume without owners", "a link with .. passes an open directory",
        "the build directory holds another disk",
        ".local/bin lies in an open directory whose name ends with a bar",
        "the build directory holds a link to an open file", "the build directory holds a link to a private file",
    ])
    func nothingThatOthersCanWriteIsRun(_ installed: String, _ place: String) throws {
        let home = try Home()
        let ran = home.url.appendingPathComponent("ran")
        if place.contains("build directory holds another disk") && !["0.3.2", "0.4.0"].contains(installed) { return }
        if installed == "not even .local" {
            guard ["", "access rule on the home directory", "the home directory, as open as /tmp"].contains(place) else { return }
        } else if installed == "none" {
            if place.contains("installed program") || place.contains("beside it") || place.contains("build") { return }
            for directory in [home.libexec, home.command.deletingLastPathComponent()] {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
        } else {
            try home.install(installed)
            let program = home.active.resolvingSymlinksInPath().appendingPathComponent("che-vpn")
            try home.write("#!/bin/sh\ntouch \"$HOME/ran\"\necho che-vpn \(installed)\n", to: program)
            try home.write("x", to: program.deletingLastPathComponent().appendingPathComponent("Che VPN.app/note"))
        }
        let build = home.active.resolvingSymlinksInPath()
        let target =
            switch place {
            case "the installed program": build.appendingPathComponent("che-vpn")
            case "another file beside it": build.appendingPathComponent("Che VPN.app/note")
            default: home.url.appendingPathComponent(place)
            }
        let local = home.url.appendingPathComponent(".local")
        // Somewhere outside the home directory that only the person can change.
        let outside = try Home()
        func link(_ item: URL, to target: URL) throws {
            try FileManager.default.createSymbolicLink(atPath: item.path, withDestinationPath: target.path)
        }
        func open(_ item: URL) throws {
            try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: item.path)
        }
        defer { try? FileManager.default.removeItem(atPath: home.url.path + "|") }
        var mounted: URL?
        defer { if let mounted { _ = try? tool("/usr/bin/hdiutil", "detach", "-quiet", "-force", mounted.path) } }
        let volume = outside.url.appendingPathComponent("volume")
        defer { if place.contains("volume") { _ = try? tool("/usr/bin/hdiutil", "detach", "-quiet", "-force", volume.path) } }
        switch place {
        case "the build directory holds another disk":
            // One that keeps owners, all of them the person's. Only it is not the disk that was checked.
            let image = outside.url.appendingPathComponent("inner.dmg").path
            let point = build.appendingPathComponent("Che VPN.app/disk")
            try FileManager.default.createDirectory(at: point, withIntermediateDirectories: true)
            #expect(try tool("/usr/bin/hdiutil", "create", "-quiet", "-size", "5m", "-fs", "HFS+", "-volname", "w", image) == 0)
            #expect(
                try tool("/usr/bin/hdiutil", "attach", "-quiet", "-nobrowse", "-owners", "on", "-mountpoint", point.path, image) == 0)
            mounted = point
        case "a link with .. passes an open directory":
            // The open directory is never left by name: the system goes up from where it went in.
            let target = outside.url.appendingPathComponent("local")
            try FileManager.default.moveItem(at: local, to: target)
            try FileManager.default.createDirectory(at: outside.url.appendingPathComponent("x"), withIntermediateDirectories: true)
            try open(outside.url.appendingPathComponent("x"))
            try FileManager.default.createSymbolicLink(atPath: local.path, withDestinationPath: outside.url.path + "/x/../local")
        case ".local/bin lies in an open directory whose name ends with a bar":
            // A name that a list of checked directories with this separator would confuse with the home directory.
            let barred = URL(fileURLWithPath: home.url.path + "|")
            try FileManager.default.createDirectory(at: barred, withIntermediateDirectories: true)
            try open(barred)
            let bin = local.appendingPathComponent("bin")
            try FileManager.default.moveItem(at: bin, to: barred.appendingPathComponent("bin"))
            try FileManager.default.createSymbolicLink(atPath: bin.path, withDestinationPath: barred.path + "/bin")
        case "the home directory, as open as /tmp":
            // Others can not exchange what is there, but make what is not there yet.
            try FileManager.default.setAttributes([.posixPermissions: 0o1777], ofItemAtPath: home.url.path)
        case ".local is a link to a name with a line break":
            let private_ = outside.url.appendingPathComponent("local")
            try FileManager.default.moveItem(at: local, to: private_)
            try FileManager.default.copyItem(atPath: private_.path, toPath: private_.path + "\n")
            try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: private_.path + "\n")
            try FileManager.default.createSymbolicLink(atPath: local.path, withDestinationPath: private_.path + "\n")
        case ".local lies on a volume without owners":
            let image = outside.url.appendingPathComponent("image.dmg").path
            #expect(try tool("/usr/bin/hdiutil", "create", "-quiet", "-size", "5m", "-fs", "HFS+", "-volname", "v", image) == 0)
            #expect(
                try tool(
                    "/usr/bin/hdiutil", "attach", "-quiet", "-nobrowse", "-owners", "off", "-mountpoint", volume.path,
                    image) == 0)
            let target = volume.appendingPathComponent("local")
            try FileManager.default.moveItem(at: local, to: target)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: volume.path)
            try link(local, to: target)
        case "the build directory holds a link to an open file", "the build directory holds a link to a private file":
            let shared = outside.url.appendingPathComponent("shared")
            try home.write("#!/bin/sh\ntouch \"$HOME/ran\"\necho che-vpn \(installed)\n", to: shared)
            try FileManager.default.setAttributes(
                [.posixPermissions: place.contains("open") ? 0o777 : 0o755], ofItemAtPath: shared.path)
            try FileManager.default.removeItem(at: build.appendingPathComponent("che-vpn"))
            try link(build.appendingPathComponent("che-vpn"), to: shared)
        case "access rule on the home directory": try allowEveryone("add_file,delete_child", on: home.url)
        case ".local/libexec is a link to a directory with an access rule":
            let target = outside.url.appendingPathComponent("libexec")
            try FileManager.default.moveItem(at: home.libexec, to: target)
            try link(home.libexec, to: target)
            try allowEveryone("add_file,delete_child", on: target)
        case "the home directory, .local is a link to a private one":
            let target = outside.url.appendingPathComponent("local")
            try FileManager.default.moveItem(at: local, to: target)
            try link(local, to: target)
            try open(home.url)
        case "a link on the way lies in an open directory":
            let target = outside.url.appendingPathComponent("local")
            let shared = outside.url.appendingPathComponent("shared")
            try FileManager.default.moveItem(at: local, to: target)
            try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
            try link(shared.appendingPathComponent("hop"), to: target)
            try link(local, to: shared.appendingPathComponent("hop"))
            try open(shared)
        case "one access rule among many":
            // Enough output for a reader that stops at the first match to break the pipe behind it.
            if installed == "none" { return }
            let all = Process()
            all.executableURL = URL(fileURLWithPath: "/bin/bash")
            all.arguments = [
                "-c", "cd \"$1/Che VPN.app\" && touch {1..2500} && chmod -R +a 'everyone allow write,append' \"$1\"",
                "test", build.path,
            ]
            try all.run()
            all.waitForEnd()
        case "an access rule on the installed program":
            try allowEveryone("write,append", on: build.appendingPathComponent("che-vpn"))
        case "an access rule on .local/libexec": try allowEveryone("add_file,delete_child", on: home.libexec)
        case ".local is a link to an open directory", ".local is a link into an open directory":
            let open = home.url.appendingPathComponent("open")
            let inner = place.contains("into") ? open.appendingPathComponent("inner") : open
            try FileManager.default.createDirectory(
                at: inner.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: local, to: inner)
            try FileManager.default.createSymbolicLink(atPath: local.path, withDestinationPath: inner.path)
            try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: open.path)
        case ".local/libexec is a link to an open directory":
            let open = home.url.appendingPathComponent("open")
            try FileManager.default.moveItem(at: home.libexec, to: open)
            try FileManager.default.createSymbolicLink(atPath: home.libexec.path, withDestinationPath: open.path)
            try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: open.path)
        default: try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: target.path)
        }
        let before = home.installed
        let result = try home.run(delivers(try home.archive("0.4.0")) + accepts)
        #expect(result.status == 1 && result.output.isEmpty)
        // The place is named, whatever the language.
        // That is the first place in the order of the checks that the open item is on the way to, or in.
        let named =
            switch place {
            case "", "access rule on the home directory", "the home directory, .local is a link to a private one",
                "the home directory, as open as /tmp":
                home.url.path
            case ".local/bin": local.appendingPathComponent("bin").path
            case ".local/libexec", "an access rule on .local/libexec", ".local/libexec is a link to an open directory",
                ".local/libexec is a link to a directory with an access rule":
                local.appendingPathComponent("libexec").path
            case ".local", "a link on the way lies in an open directory", ".local is a link to an open directory",
                ".local is a link into an open directory", ".local is a link to a name with a line break",
                ".local lies on a volume without owners", "a link with .. passes an open directory":
                local.path
            case ".local/bin lies in an open directory whose name ends with a bar": local.appendingPathComponent("bin").path
            default: try FileManager.default.destinationOfSymbolicLink(atPath: home.active.path)
            }
        #expect(result.messages.contains("其他帳號可以改寫 \(named) 或"), "\(result.messages)")
        #expect(result.messages.contains("寫入權限"))
        #expect(!FileManager.default.fileExists(atPath: ran.path))
        #expect(!FileManager.default.fileExists(atPath: home.url.appendingPathComponent("asked").path))
        #expect(home.installed == before)
        if installed == "not even .local" { #expect(!FileManager.default.fileExists(atPath: local.path)) }
    }

    // spectra-scenario: claude-code-plugin / The disk is of another kind / disks
    // spec-example: claude-code-plugin / disks
    @Test(arguments: [
        ("/dev/disk3s5 900 400 500 45% /System/Volumes/Data", "/dev/disk3s5 on /System/Volumes/Data (apfs, local)", true),
        ("map auto_home 0 0 0 100% /System/Volumes/Data/home", "map auto_home on /System/Volumes/Data/home (autofs)", true),
        ("server:/homes 9 4 5 45% /Volumes/n", "server:/homes on /Volumes/n (nfs, nodev)", true),
        // The computer itself makes up the owners and permissions of these.
        ("//person@server/all homes 9 4 5 45% /Volumes/h", "//person@server/all homes on /Volumes/h (smbfs, nodev)", false),
        ("https://server/dav 9 4 5 45% /Volumes/d", "https://server/dav on /Volumes/d (webdav, nodev)", false),
        ("afp://server/h 9 4 5 45% /Volumes/a", "afp://server/h on /Volumes/a (afpfs, nodev)", false),
        ("/dev/disk9s1 9 4 5 45% /Volumes/f", "/dev/disk9s1 on /Volumes/f (msdos, local)", false),
        ("/dev/disk9s1 9 4 5 45% /Volumes/x", "/dev/disk9s1 on /Volumes/x (exfat, local)", false),
        // A program makes up the owners of these. Kinds that are not listed count as such.
        ("sshfs@0 9 4 5 45% /Volumes/s", "sshfs@0 on /Volumes/s (macfuse, nodev)", false),
        // The same through NFS, from a program on this computer.
        ("localhost:/home 9 4 5 45% /Volumes/t", "localhost:/home on /Volumes/t (nfs, nodev, nosuid)", false),
        ("127.0.0.1:/home 9 4 5 45% /Volumes/t", "127.0.0.1:/home on /Volumes/t (nfs, nodev)", false),
        ("fuse-t:/home 9 4 5 45% /Volumes/t", "fuse-t:/home on /Volumes/t (nfs, nodev)", false),
        ("home 9 4 5 45% /Volumes/t", "home on /Volumes/t (nfs, nodev)", false),
        ("localhost.example.org:/homes 9 4 5 45% /Volumes/n", "localhost.example.org:/homes on /Volumes/n (nfs, nodev)", true),
        ("/dev/disk9s1 9 4 5 45% /Volumes/v", "/dev/disk9s1 on /Volumes/v (hfs, local, noowners)", false),
        ("/dev/disk9s1 9 4 5 45% /Volumes/v", "/dev/disk9s1 on /Volumes/v (hfs, noowners, local)", false),
        ("/dev/disk9s1 9 4 5 45% /Volumes/v", "/dev/disk9s10 on /Volumes/w (apfs, local)", false),
    ])
    func aDiskHasToKeepOwners(df: String, mount: String, accepted: Bool) throws {
        let home = try Home()
        try home.install("0.4.0")
        let result = try home.run("df() { echo Filesystem; echo '\(df)'; }; mount() { echo '\(mount)'; }; ")
        #expect((result.status == 0) == accepted && result.output == (accepted ? "SERVING 0.4.0\n" : ""), "\(result.messages)")
        if !accepted { #expect(result.messages.contains("diskutil enableOwnership")) }
        // And as macOS really reports them: the disk of this computer, and the place for homes from a server.
        let real = try home.run("main() { keeps_owners / && keeps_owners \"$(cd /home && pwd -P)\"; }; ")
        #expect(real.status == 0)
    }

    // spectra-scenario: claude-code-plugin / A launcher is killed
    // spectra-scenario: claude-code-plugin / A launcher is killed / a launcher is killed
    // spec-example: claude-code-plugin / a launcher is killed
    @Test(arguments: [
        "while it waits for the lock", "while it holds the lock and a program it started hangs",
        "while it holds the lock and a program that only names its directory runs",
        "while a program it started changes the link",
        // What looks for that program is a shell of its own, and gets no function of the person either.
        "while a program it started changes the link, and the person has a function in place of pgrep",
    ])
    func aKilledLauncherDoesNotKeepTheLock(_ when: String) throws {
        let home = try Home()
        try home.install("0.3.2")
        let archive = try home.archive("0.4.0")
        let lock = home.libexec.appendingPathComponent(".che-vpn-install.lock")
        let marker = "29.\(Int.random(in: 100...999))"
        var other: Process?
        var stubs = delivers(archive) + accepts
        if when.contains("waits") {
            let holder = Process()
            holder.executableURL = URL(fileURLWithPath: "/usr/bin/lockf")
            holder.arguments = ["-k", lock.path, "/bin/sleep", marker]
            try holder.run()
            other = holder
        } else if when.contains("changes the link") {
            // The program that replaces the link is slow: the lock has to wait for it, and the link is then the new one.
            stubs += "mv() { if [ \"$1\" = -fh ] && [ \"$3\" = \"$ACTIVE\" ]; then touch \"$HOME/hung\"; "
                // Under the name mv, as the launcher starts it, and without the output for the server.
                + "(exec 3>&- 5<&-; exec -a mv /bin/sh -c '/bin/sleep 5; exec /bin/mv -fh \"$0\" \"$1\"' \"$2\" \"$3\"); "
                + "else command mv \"$@\"; fi; }; "
        } else if when.contains("only names its directory") {
            // Such as a program that watches the directory: it moves nothing into place.
            stubs += "links_are_ours() { [ -z \"$HOLDER\" ] || { touch \"$HOME/hung\"; "
                + "/bin/sh -c '/bin/sleep \(marker); :' \"$WORK/release.zip\" 3>&-; }; }; "
        } else {
            // A program that keeps running, with everything the launcher gives it, after the launcher is gone.
            // Not the output for the server, which this test reads to its end.
            stubs += "links_are_ours() { [ -z \"$HOLDER\" ] || { touch \"$HOME/hung\"; /bin/sleep \(marker) 3>&-; }; }; "
        }
        let environment = when.contains("pgrep") ? ["BASH_FUNC_pgrep%%": "() { return 1; }"] : [:]
        let killed = try home.run(stubs, environment: environment) { process in
            for _ in 0..<1500 {
                let waiting = when.contains("waits") && (try? tool("/usr/bin/pgrep", "-f", "lockf -s -k -t 60 \(lock.path)")) == 0
                if waiting || FileManager.default.fileExists(atPath: home.url.appendingPathComponent("hung").path) { break }
                usleep(20_000)
            }
            usleep(300_000)
            kill(process.processIdentifier, SIGKILL)
        }
        #expect(killed.status != 0 && killed.output.isEmpty)
        if let other { kill(other.processIdentifier, SIGTERM); other.waitForEnd() }
        defer { _ = try? tool("/usr/bin/pkill", "-f", "sleep \(marker)") }
        if when.contains("changes the link") {
            usleep(1_000_000)
            #expect(try tool("/usr/bin/lockf", "-s", "-t", "0", lock.path, "/usr/bin/true") != 0)
        }
        // Free again on its own, before any other launcher could clean up after the killed one.
        var free = false
        for _ in 0..<150 where !free {
            free = try tool("/usr/bin/lockf", "-s", "-t", "0", lock.path, "/usr/bin/true") == 0
            if !free { usleep(100_000) }
        }
        #expect(free)
        if when.contains("changes the link") {
            #expect(try FileManager.default.destinationOfSymbolicLink(atPath: home.active.path).hasSuffix("0000000000000000") == false)
        }
        let begin = ContinuousClock.now
        let next = try home.run(delivers(archive) + accepts)
        #expect(next.status == 0 && next.output == "SERVING 0.4.0\n", "\(next.messages)")
        #expect(ContinuousClock.now - begin < .seconds(20))
    }

    // spec-example: claude-code-plugin / a launcher is killed
    @Test func theNextLauncherWaitsForWhatTheKilledOneStillMoves() throws {
        let home = try Home()
        try home.install("0.3.2")
        let archive = try home.archive("0.4.0")
        // The program that replaces the link says when it runs, goes on only after the next launcher asked for the lock,
        // and says whether what it moves is still there.
        let slow = "mv() { if [ \"$1\" = -fh ] && [ \"$3\" = \"$ACTIVE\" ]; then "
            + "(exec 3>&- 5<&-; exec -a mv /bin/sh -c 'touch \"$HOME/hung\"; "
            + "i=0; while [ ! -e \"$HOME/next\" ] && [ $i -lt 200 ]; do sleep 0.1; i=$((i + 1)); done; sleep 1; "
            + "[ ! -L \"$0\" ] || touch \"$HOME/kept\"; exec /bin/mv -fh \"$0\" \"$1\"' \"$2\" \"$3\"); "
            + "else command mv \"$@\"; fi; }; "
        let made = { FileManager.default.fileExists(atPath: home.url.appendingPathComponent($0).path) }
        _ = try home.run(delivers(archive) + accepts + slow) { process in
            for _ in 0..<1500 where !made("hung") { usleep(20_000) }
            kill(process.processIdentifier, SIGKILL)
        }
        #expect(made("hung") && !made("kept"))
        let next = try home.run(
            delivers(archive) + accepts
                + "eval \"real_$(declare -f lock)\"; lock() { touch \"$HOME/next\"; real_lock; }; ")
        #expect(next.status == 0 && next.output == "SERVING 0.4.0\n", "\(next.messages)")
        #expect(made("kept"))
        #expect(home.installed.filter { $0.hasPrefix("che-vpn-build-") }.count == 2)
        #expect(home.installed.filter { $0.hasPrefix(".") }.isEmpty)
    }

    // spec-example: claude-code-plugin / a launcher is killed
    @Test func aSignalForTheWholeGroupDoesNotFreeTheLock() throws {
        let home = try Home()
        let archive = try home.archive("0.4.0")
        // TERM for every program of the group, as when a client ends the launcher and all it started. The launcher puts
        // things back, which takes a while here, and only then may another one have the lock.
        let stubs = delivers(archive) + accepts
            + "eval \"real_$(declare -f make_command)\"; "
            + "make_command() { real_make_command; [ ! -L \"$CLI\" ] || touch \"$HOME/made\"; kill -TERM 0; }; "
            + "eval \"real_$(declare -f in_use)\"; in_use() { sleep 1; "
            + "lockf -s -t 0 \"$BASE/.che-vpn-install.lock\" true; echo $? > \"$HOME/asked-for-the-lock\"; real_in_use; }; "
        let result = try home.run(stubs)
        #expect(result.status != 0 && result.output.isEmpty, "\(result.messages)")
        #expect(FileManager.default.fileExists(atPath: home.url.appendingPathComponent("made").path))
        // 75: held by someone else.
        #expect(try String(contentsOf: home.url.appendingPathComponent("asked-for-the-lock"), encoding: .utf8) == "75\n")
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: home.command.path)) == nil)
        // bash says nothing about the jobs it keeps.
        #expect(!result.messages.contains("lockf") && !result.messages.contains("Done"), "\(result.messages)")
        // Free again as soon as the launcher has ended.
        #expect(try tool("/usr/bin/lockf", "-s", "-t", "2", home.libexec.path + "/.che-vpn-install.lock", "/usr/bin/true") == 0)
        let next = try home.run(delivers(archive) + accepts)
        #expect(next.status == 0 && next.output == "SERVING 0.4.0\n", "\(next.messages)")
    }

    // spec-example: claude-code-plugin / a launcher is killed
    @Test(arguments: [true, false]) func whatAKilledLauncherLeavesIsCompletedByTheNext(moved: Bool) throws {
        let home = try Home()
        let archive = try home.archive("0.4.0")
        // Nothing can put things back after KILL: here the link of the command is made, and then also the new version is
        // in its place, but not active.
        let stubs = delivers(archive) + accepts
            + (moved
                ? "switch_to() { kill -KILL $$; }; "
                : "eval \"real_$(declare -f make_command)\"; make_command() { real_make_command; kill -KILL $$; }; ")
        let killed = try home.run(stubs)
        #expect(killed.status != 0 && killed.output.isEmpty)
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: home.command.path)) != nil)
        let builds = home.installed.filter { $0.hasPrefix("che-vpn-build-") }
        #expect(builds.count == (moved ? 1 : 0))
        func file(_ name: String) throws -> Int? {
            try FileManager.default.attributesOfItem(atPath: home.libexec.path + "/" + name)[.systemFileNumber] as? Int
        }
        let before = try builds.first.map(file)
        let next = try home.run(delivers(archive) + accepts)
        #expect(next.status == 0 && next.output == "SERVING 0.4.0\n", "\(next.messages)")
        #expect(home.installed.filter { $0.hasPrefix("che-vpn-build-") }.count == 1)
        // The same directory, not another one with its name.
        if moved { #expect(try before == file(builds[0])) }
        #expect(home.installed.filter { $0.hasPrefix(".") }.isEmpty)
    }

    // spectra-scenario: claude-code-plugin / The lock cannot be taken / the lock cannot be taken
    // spec-example: claude-code-plugin / the lock cannot be taken
    @Test func aLockThatCannotBeTakenIsNamed() throws {
        let home = try Home()
        try home.install("0.3.2")
        let lock = home.libexec.appendingPathComponent(".che-vpn-install.lock")
        #expect(FileManager.default.createFile(atPath: lock.path, contents: nil, attributes: [.posixPermissions: 0]))
        let result = try home.run(delivers(try home.archive("0.4.0")) + accepts)
        #expect(result.status == 1 && result.output.isEmpty)
        #expect(result.messages.contains("無法鎖定") && !result.messages.contains("另一個啟動程式"), "\(result.messages)")
    }

    // spectra-scenario: claude-code-plugin / A link leads nowhere / links that lead nowhere
    // spec-example: claude-code-plugin / links that lead nowhere
    @Test(arguments: [".local", ".local/bin", ".local/libexec"]) func aLinkThatLeadsNowhereIsNamed(_ place: String) throws {
        let home = try Home()
        let item = home.url.appendingPathComponent(place)
        try FileManager.default.createDirectory(at: item.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: item.path, withDestinationPath: home.url.path + "/gone")
        let result = try home.run(delivers(try home.archive("0.4.0")) + accepts)
        #expect(result.status == 1 && result.output.isEmpty)
        #expect(result.messages.contains("\(item.path) 是指向不存在位置的連結"), "\(result.messages)")
    }
}

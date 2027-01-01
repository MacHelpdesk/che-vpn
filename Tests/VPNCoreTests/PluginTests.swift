import Foundation
import Testing

@testable import VPNCore

private let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let launcher = repository.appendingPathComponent("plugin/scripts/serve.sh")

private struct Outcome: Sendable {
    let status: Int32
    let output: String
    let messages: String
}

/// Where a version is. `old` is the layout of the versions before 0.9.0.
enum InstalledLayout: String, CaseIterable { case shared, personal, old }

/// A temporary home with the launcher of the plugin. Single functions of the launcher are replaced by `stubs`;
/// everything else is the real script.
private final class Home: Sendable {
    let url: URL
    init() throws {
        // Without a link in the path: the launcher compares the text of its links.
        url = URL(fileURLWithPath: "/private/tmp/che-vpn-plugin-\(UUID().uuidString)")
        try prepare()
    }
    init(inside: URL) throws {
        url = inside
        try prepare()
    }
    private func prepare() throws {
        try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
        // As macOS has it: administrators can write there.
        try FileManager.default.setAttributes([.posixPermissions: 0o775, .groupOwnerAccountID: 80], ofItemAtPath: shared.path)
    }
    deinit { try? FileManager.default.removeItem(at: url) }

    var command: URL { url.appendingPathComponent(".local/bin/che-vpn") }
    /// Stands for /Applications.
    var shared: URL { url.appendingPathComponent("Shared") }
    func application(_ layout: InstalledLayout) -> URL {
        layout == .shared ? shared.appendingPathComponent("Che VPN.app") : url.appendingPathComponent("Applications/Che VPN.app")
    }
    var active: URL { url.appendingPathComponent(".local/libexec/che-vpn") }
    var libexec: URL { url.appendingPathComponent(".local/libexec") }

    /// A stand-in for che-vpn. It installs as the real one does, without a check: that one has tests of its own.
    static func program(_ version: String) -> String {
        """
        #!/bin/sh
        # The real one reads the path of the home directory without empty parts.
        while [ "$HOME" != "${HOME%/}" ]; do HOME="${HOME%/}"; done
        case "$1" in
        --version) echo "che-vpn \(version)" ;;
        serve) echo "SERVING \(version)" ;;
        install)
            echo "installs: $HOME" >>"$HOME/asked"
            [ ! -e "$HOME/answer" ] || { echo "the reason" >&2; exit "$(cat "$HOME/answer")"; }
            place="$HOME/Shared"
            [ ! -e "$HOME/Applications/Che VPN.app" ] || place="$HOME/Applications"
            mkdir -p "$place" "$HOME/.local/bin"
            rm -rf "$place/Che VPN.app" "$HOME/.local/bin/che-vpn"
            cp -R "${0%/Contents/Helpers/che-vpn}" "$place/"
            ln -s "$place/Che VPN.app/Contents/Helpers/che-vpn" "$HOME/.local/bin/che-vpn" ;;
        esac
        """
    }
    func asked() -> String? { try? String(contentsOf: url.appendingPathComponent("asked"), encoding: .utf8) }

    func write(_ text: String, to file: URL) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    }

    func install(_ version: String, _ layout: InstalledLayout = .shared, program: String? = nil) throws {
        let files = FileManager.default
        try files.createDirectory(at: command.deletingLastPathComponent(), withIntermediateDirectories: true)
        if layout == .old {
            let build = libexec.appendingPathComponent("che-vpn-build-0000000000000000")
            try write(program ?? Self.program(version), to: build.appendingPathComponent("che-vpn"))
            try files.createSymbolicLink(atPath: active.path, withDestinationPath: build.path)
            try files.createSymbolicLink(
                atPath: command.path, withDestinationPath: active.appendingPathComponent("che-vpn").path)
        } else {
            let item = application(layout).appendingPathComponent("Contents/Helpers/che-vpn")
            try write(program ?? Self.program(version), to: item)
            try files.createSymbolicLink(atPath: command.path, withDestinationPath: item.path)
        }
    }

    static let cli = "Che VPN.app/Contents/Helpers/che-vpn"
    /// A release archive with stand-ins for the four programs. `change` edits the directory before it is packed.
    func archive(_ version: String, app: String? = nil, change: (URL) throws -> Void = { _ in }) throws -> URL {
        let package = url.appendingPathComponent("package")
        try write(Self.program(version), to: package.appendingPathComponent(Self.cli))
        for name in ["che-vpn-login", "che-vpn-tunnel", "che-vpn-wireguard"] {
            try write(
                "#!/bin/sh\necho \(name) \(version)\n", to: package.appendingPathComponent("Che VPN.app/Contents/MacOS/\(name)"))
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
        // Without the directory itself, as ditto packs it.
        zip.arguments = ["-qry", file.path] + (try FileManager.default.contentsOfDirectory(atPath: package.path))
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
                    + "download() { return 22; }; SHARED=\"$PERSON/Shared\"; "
                    + "own_directory() { mktemp -d \"$PERSON/download.XXXXXX\"; }; \(stubs)\nmain", "test", launcher.path,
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

    /// What is installed, hidden items included, and what a download left.
    var installed: [String] {
        let files = FileManager.default
        var all = ((try? files.contentsOfDirectory(atPath: url.path)) ?? []).filter { $0.hasPrefix("download.") }
        for folder in [".local/bin", ".local/libexec", "Shared", "Applications"] {
            let inside = (try? files.contentsOfDirectory(atPath: url.path + "/" + folder)) ?? []
            all += inside.map { name in
                let path = folder + "/" + name
                let held = try? files.destinationOfSymbolicLink(atPath: url.path + "/" + path)
                return path + (held.map { " -> " + $0 } ?? "")
            }
        }
        return all.sorted()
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
    ] as [(String?, Bool, String)], InstalledLayout.allCases)
    func theLauncherStartsAVersionThatIsNewEnough(row: (installed: String?, downloads: Bool, started: String), layout: InstalledLayout) throws {
        let home = try Home()
        if let installed = row.installed { try home.install(installed, layout) }
        let before = home.installed
        let archive = try home.archive("0.4.0")
        let result = try home.run(delivers(archive) + accepts)
        #expect(result.status == 0, "\(result.messages)")
        // Standard output carries the protocol: nothing but what the server writes.
        #expect(result.output == "SERVING \(row.started)\n")
        #expect(home.asked() == (row.downloads ? "0.4.0\ninstalls: \(home.url.path)\n" : nil))
        if row.downloads {
            // The download is gone, and the application is where it was, or in the first place.
            let place = home.application(layout == .personal && row.installed != nil ? .personal : .shared).path
            #expect(home.installed.filter { $0.hasPrefix("download.") }.isEmpty)
            #expect(
                try FileManager.default.destinationOfSymbolicLink(atPath: home.command.path) == place + "/Contents/Helpers/che-vpn")
        } else {
            #expect(home.installed == before)
        }
    }

    // spectra-scenario: claude-code-plugin / Che VPN is in use
    // spectra-scenario: claude-code-plugin / Che VPN is in use / an update that waits
    @Test(arguments: [("0.3.2", 0, "SERVING 0.3.2\n"), (nil, 1, "")] as [(String?, Int32, String)])
    func anUpdateWaitsWhileItIsInUse(installed: String?, status: Int32, output: String) throws {
        let home = try Home()
        if let installed { try home.install(installed) }
        let before = home.installed
        try home.write("75", to: home.url.appendingPathComponent("answer"))
        let archive = try home.archive("0.4.0")
        let result = try home.run(delivers(archive) + accepts)
        #expect(result.status == status && result.output == output, "\(result.messages)")
        #expect(result.messages.contains("使用中") || result.messages.contains("中斷連線後"))
        #expect(home.installed == before)
        // The next start tries again.
        try FileManager.default.removeItem(at: home.url.appendingPathComponent("answer"))
        #expect(try home.run(delivers(archive) + accepts).output == "SERVING 0.4.0\n")
    }

    // spectra-scenario: claude-code-plugin / The release does not install itself
    // spectra-scenario: claude-code-plugin / The release does not install itself / the installation is refused
    @Test(arguments: [("0.3.2", 1), ("0.3.2", 2), (nil, 1), ("0.3.2", 0)] as [(String?, Int32)])
    func anInstallationThatIsRefusedStartsNothing(installed: String?, answer: Int32) throws {
        let home = try Home()
        if let installed { try home.install(installed) }
        let before = home.installed
        try home.write("\(answer)", to: home.url.appendingPathComponent("answer"))
        let result = try home.run(delivers(try home.archive("0.4.0")) + accepts)
        #expect(result.status == 1 && result.output.isEmpty)
        // With 0 it says that it is done, and is not: the launcher looks.
        #expect(result.messages.contains(answer == 0 ? "安裝後的程式無法執行" : "the reason\nche-vpn: 沒有安裝 Che VPN 0.4.0"), "\(result.messages)")
        #expect(home.installed == before)
    }

    // spectra-scenario: claude-code-plugin / Claude Code sends its first message at once / messages of Claude Code
    // spec-example: claude-code-plugin / messages of Claude Code
    @Test(arguments: [true, false]) func theMessagesOfClaudeCodeReachTheServer(installed: Bool) throws {
        let home = try Home()
        let program = "#!/bin/sh\ncase \"$1\" in --version) cat; echo che-vpn 0.4.0;; serve) cat;; esac\n"
        if installed {
            try home.install("0.4.0", program: program)
        }
        // The one that is downloaded is greedy as well when it installs.
        let release = Home.program("0.4.0").replacingOccurrences(of: "install)", with: "install) cat;")
            .replacingOccurrences(of: "echo \"SERVING 0.4.0\"", with: "cat").replacingOccurrences(of: "--version)", with: "--version) cat;")
        let archive = try home.archive("0.4.0") { try home.write(release, to: $0.appendingPathComponent(Home.cli)) }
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
        "a name with a letter outside ASCII", "extra file", "link inside", "path out of the directory", "program missing", "command missing",
        "another version inside", "application of another version", "che-vpn-tunnel of another version",
        "che-vpn-login of another version", "che-vpn-tunnel does not know its version",
        "che-vpn-wireguard of another version", "the engine is missing",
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
            case "a name twice": try home.write("x", to: package.appendingPathComponent("Che VPN.app/Contents/Helpers/che-vpx"))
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
                    atPath: package.appendingPathComponent(login).path, withDestinationPath: "../Helpers/che-vpn")
            case "path out of the directory":
                try home.write("x", to: package.appendingPathComponent("Che VPN.app/xx/xx/outside"))
            case "program missing": try files.removeItem(at: package.appendingPathComponent(login))
            case "the engine is missing":
                try files.removeItem(at: package.appendingPathComponent("Che VPN.app/Contents/MacOS/che-vpn-wireguard"))
            case "che-vpn-tunnel of another version", "che-vpn-login of another version", "che-vpn-wireguard of another version",
                "che-vpn-tunnel does not know its version":
                let name = String(flaw.prefix { $0 != " " })
                let answer = flaw.hasSuffix("another version") ? "echo \(name) 0.3.9" : "exit 64"
                try home.write("#!/bin/sh\n\(answer)\n", to: package.appendingPathComponent("Che VPN.app/Contents/MacOS/\(name)"))
            case "command missing": try files.removeItem(at: package.appendingPathComponent(Home.cli))
            case "signed by someone else", "signed, not notarized":
                // Real programs with a valid signature that is only not the publisher's.
                let contents = package.appendingPathComponent("Che VPN.app/Contents")
                for file in [Home.cli, login, "Che VPN.app/Contents/MacOS/che-vpn-tunnel", "Che VPN.app/Contents/MacOS/che-vpn-wireguard"] {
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
                #expect(try sign(contents.appendingPathComponent("MacOS/che-vpn-wireguard"), as: "org.psychquant.che-vpn.wireguard") == 0)
                #expect(try sign(package.appendingPathComponent(Home.cli), as: "org.psychquant.che-vpn.cli") == 0)
                #expect(try sign(package.appendingPathComponent("Che VPN.app"), as: "org.psychquant.che-vpn.login") == 0)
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
        #expect(home.asked()?.contains("installs") != true)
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
        let root = home.shared
        func mode(_ item: String) throws -> Int? {
            try FileManager.default.attributesOfItem(atPath: root.appendingPathComponent(item).path)[.posixPermissions] as? Int
        }
        #expect(try mode(tunnel) == 0o755)
        #expect(try mode("Che VPN.app/Contents/MacOS/che-vpn-wireguard") == 0o755)
        #expect(try mode(note) == 0o644)
        #expect(try mode(Home.cli) == 0o755)
        for directory in ["Che VPN.app", "Che VPN.app/Contents/MacOS", "Che VPN.app/Contents/Helpers"] { #expect(try mode(directory) == 0o755) }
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
            ("che-vpn-tunnel", "org.psychquant.che-vpn.tunnel"), ("che-vpn-wireguard", "org.psychquant.che-vpn.wireguard"),
        ] {
            let check = checks.first { $0.hasPrefix(name + "|") && $0.contains("identifier \"\(identifier)\"") }
            #expect(check?.contains("certificate leaf[subject.OU] = \"6W377FS7BS\"") == true, "\(name)")
            #expect(check?.contains("anchor apple generic") == true, "\(name)")
        }
        for name in ["Che VPN.app", "che-vpn", "che-vpn-tunnel", "che-vpn-wireguard"] {
            #expect(checks.contains { $0.hasPrefix(name + "|") && $0.contains("--check-notarization") }, "\(name)")
        }
    }

    // spectra-scenario: claude-code-plugin / Something else is in the place of a link / files that belong to someone else
    // spec-example: claude-code-plugin / files that belong to someone else
    @Test(arguments: [
        "command is a file", "command links elsewhere", "command links to the application only",
        "command links to another program of the application", "active is a directory", "active links elsewhere",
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
        // The link of the version counts only when the command leads there.
        if place == home.active {
            try files.createSymbolicLink(atPath: home.command.path, withDestinationPath: place.path + "/che-vpn")
        }
        switch obstacle {
        case "command is a file": try home.write("mine", to: place)
        case "command links to the application only":
            try files.createSymbolicLink(atPath: place.path, withDestinationPath: home.application(.shared).path)
        case "command links to another program of the application":
            try files.createSymbolicLink(
                atPath: place.path, withDestinationPath: home.application(.shared).path + "/Contents/MacOS/che-vpn-login")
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
        try home.install("0.4.0", program: "#!/bin/sh\ntouch '\(home.url.path)/ran'\necho che-vpn 0.4.0\n")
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
        // No other way to a setting, and no argument of the program. The home directory is handed on.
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
        #expect(bad.installed.isEmpty, "\(bad.installed)")
    }

    // spectra-scenario: claude-code-plugin / The shell of the person is set up to change commands
    // spectra-scenario: claude-code-plugin / The shell of the person is set up to change commands / shell settings of the person
    // spec-example: claude-code-plugin / shell settings of the person
    @Test(arguments: ["function", "start file"])
    func shellSettingsDoNotReachTheLauncher(_ setting: String) throws {
        let home = try Home()
        // New enough, so that nothing is downloaded. Not in the first place: started as Claude Code does it, the launcher
        // looks for that in the real folder.
        try home.install("99.0.0", .personal)
        let file = home.url.appendingPathComponent("startup")
        try home.write("touch \"$HOME/read\"\nsw_vers() { echo 10.0; }\n", to: file)
        let environment =
            setting == "function" ? ["BASH_FUNC_sw_vers%%": "() { echo 10.0; }"] : ["BASH_ENV": file.path]
        let result = try home.runAsConfigured(environment)
        #expect(result.status == 0 && result.output == "SERVING 99.0.0\n", "\(result.messages)")
        #expect(!FileManager.default.fileExists(atPath: home.url.appendingPathComponent("read").path))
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
            // In the directory for temporary files, which the system empties.
            #expect(left.count == 1 && left[0].hasPrefix("download."))
            kill(download, SIGKILL)
        } else {
            #expect(left.isEmpty)
            // The download itself has ended, not only the shell around it.
            for _ in 0..<100 where kill(download, 0) == 0 { usleep(20_000) }
            #expect(kill(download, 0) != 0)
        }
        #expect(home.asked() == nil)
        #expect(try home.run(delivers(try home.archive("0.4.0")) + accepts).output == "SERVING 0.4.0\n")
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
        #expect(home.installed.filter { $0.hasPrefix("download.") }.isEmpty)
    }

    // spectra-scenario: claude-code-plugin / The installation is interrupted / an installation is interrupted
    // spec-example: claude-code-plugin / an installation is interrupted
    @Test func aSignalWhileItInstallsWaitsForThat() throws {
        let home = try Home()
        try home.install("0.3.2")
        // The release is not stopped halfway: the launcher ends when it is done, and starts nothing.
        let release = Home.program("0.4.0").replacingOccurrences(of: "install)", with: "install) touch \"$HOME/reached\"; sleep 1;")
        let archive = try home.archive("0.4.0") { try home.write(release, to: $0.appendingPathComponent(Home.cli)) }
        let reached = home.url.appendingPathComponent("reached")
        let result = try home.run(delivers(archive) + accepts) { process in
            for _ in 0..<3000 where !FileManager.default.fileExists(atPath: reached.path) { usleep(20_000) }
            kill(process.processIdentifier, SIGTERM)
        }
        #expect(result.status != 0 && result.output.isEmpty)
        #expect(home.installed.filter { $0.hasPrefix("download.") }.isEmpty)
        #expect(try home.run().output == "SERVING 0.4.0\n")
    }

    // spectra-scenario: claude-code-plugin / Other accounts can write where the release would go
    // spectra-scenario: claude-code-plugin / Other accounts can write where the release would go / where a release is not installed
    @Test(arguments: [
        ("nothing", "everyone", "Shared"), ("nothing", "a rule", "Shared"), ("nothing", "another group", "Shared"),
        ("a link that leads nowhere", "everyone", "Shared"), ("0.3.2 in the old layout", "everyone", "Shared"),
        ("an application in the folder of the person, without a link", "everyone", "Applications"),
    ])
    func nothingIsDownloadedForAFolderThatOthersCanWrite(there: String, who: String, folder: String) throws {
        let home = try Home()
        switch there {
        case "a link that leads nowhere":
            try home.install("0.3.2")
            try FileManager.default.removeItem(at: home.application(.shared))
        case "0.3.2 in the old layout": try home.install("0.3.2", .old)
        case "nothing": break
        default:
            try home.install("0.3.2", .personal)
            try FileManager.default.removeItem(at: home.command)
        }
        let place = home.url.appendingPathComponent(folder)
        switch who {
        case "everyone": try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: place.path)
        case "a rule": try allowEveryone("add_file,delete_child", on: place)
        default: try FileManager.default.setAttributes([.groupOwnerAccountID: 20], ofItemAtPath: place.path)
        }
        let before = home.installed
        let result = try home.run(delivers(try home.archive("0.4.0")) + accepts)
        #expect(result.status == 1 && result.output.isEmpty)
        #expect(result.messages.contains("其他帳號可以改寫 \(place.path) 或"), "\(result.messages)")
        #expect(home.asked() == nil && home.installed == before)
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

    // spectra-scenario: claude-code-plugin / Only the link of the command is missing / only the command is missing
    // spec-example: claude-code-plugin / only the command is missing
    @Test func anInstallationWithoutItsCommandIsCompleted() throws {
        let home = try Home()
        try home.install("0.3.2")
        try FileManager.default.removeItem(at: home.command)
        let result = try home.run(delivers(try home.archive("0.4.0")) + accepts)
        #expect(result.status == 0 && result.output == "SERVING 0.4.0\n", "\(result.messages)")
        #expect(home.asked()?.hasPrefix("0.4.0\n") == true)
    }

    // spectra-scenario: claude-code-plugin / Links are left over / links left over
    // spec-example: claude-code-plugin / links left over
    @Test(arguments: InstalledLayout.allCases) func aCommandThatLeadsNowhereIsMadeAnew(_ layout: InstalledLayout) throws {
        let home = try Home()
        try home.install("0.4.0", layout)
        // Somebody put the application into the trash.
        try FileManager.default.removeItem(at: layout == .old ? home.active.resolvingSymlinksInPath() : home.application(layout))
        let result = try home.run(delivers(try home.archive("0.4.0")) + accepts)
        #expect(result.status == 0 && result.output == "SERVING 0.4.0\n", "\(result.messages)")
    }

    // spectra-scenario: claude-code-plugin / The path of the home directory is unusual / home directories
    // spec-example: claude-code-plugin / home directories
    @Test(arguments: ["a [b] *", "plain", "linked", "harmless rules", "links of make install",
        "ends with a line break\n", "given with .. in it", "in the folder of the person"]) func theHomeDirectoryIsNotAPattern(_ name: String) throws {
        let outer = try Home()
        let home = try Home(inside: outer.url.appendingPathComponent(name))
        try home.install("0.3.2", .old)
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
        if name == "in the folder of the person" {
            // The layout of today, as the installation writes the link when it is given two slashes.
            for item in [home.active, home.command] { try FileManager.default.removeItem(at: item) }
            try home.install("0.3.3", .personal)
            let target = try FileManager.default.destinationOfSymbolicLink(atPath: home.command.path)
            try FileManager.default.removeItem(at: home.command)
            try FileManager.default.createSymbolicLink(atPath: home.command.path, withDestinationPath: "/" + target)
        }
        if name.hasSuffix("\n") {
            // Exactly as make install writes it: the line break is a part of the name.
            let result = try home.run(delivers(try home.archive("0.4.0")) + accepts, environment: ["HOME": home.url.path])
            #expect(result.status == 0 && result.output == "SERVING 0.4.0\n", "\(result.messages)")
            // And again with what is there now.
            #expect(try home.run().output == "SERVING 0.4.0\n")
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
            // The folder that stands for /Applications is reached through .. here, which the real one never is. So it does not
            // count as that one, and must not be open to its group.
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home.shared.path)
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
            // Without a version in the old layout nothing in that directory is used.
            if place.contains("installed program") || place.contains("beside it") || place.contains("build")
                || place.contains("libexec") { return }
            for directory in [home.libexec, home.command.deletingLastPathComponent()] {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
        } else {
            try home.install(installed, .old)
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
            let shared = outside.url.appendingPathComponent("theirs")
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
            let shared = outside.url.appendingPathComponent("theirs")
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

    // spectra-scenario: claude-code-plugin / Other accounts can write what would be run / others can write an application
    @Test(arguments: ["0.3.2", "0.4.0"], [
        ("the folder of all accounts, for administrators", true), ("the folder of all accounts, for everyone", false),
        ("the folder of all accounts, for another group", false),
        ("the folder of all accounts, by an access rule", false), ("the application", false), ("the program", false),
        ("another file", false), ("the application, for its group", false), ("the application is a link", false),
        ("the folder of the person, for its group", false),
    ])
    func anApplicationThatOthersCanWriteIsNotRun(_ installed: String, row: (place: String, started: Bool)) throws {
        let home = try Home()
        let layout = row.place.contains("the person") ? InstalledLayout.personal : .shared
        try home.install(
            installed, layout,
            program: Home.program(installed).replacingOccurrences(of: "--version)", with: "--version) touch \"$HOME/ran\";"))
        let app = home.application(layout)
        let note = app.appendingPathComponent("Contents/Resources/note")
        try home.write("x", to: note)
        func open(_ item: URL, _ mode: Int = 0o777) throws {
            try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: item.path)
        }
        switch row.place {
        case "the folder of all accounts, for everyone": try open(home.shared)
        case "the folder of all accounts, for another group":
            try FileManager.default.setAttributes([.groupOwnerAccountID: 20], ofItemAtPath: home.shared.path)
        case "the folder of all accounts, by an access rule": try allowEveryone("add_file,delete_child", on: home.shared)
        case "the application": try open(app)
        case "the program": try open(home.command.resolvingSymlinksInPath())
        case "another file": try open(note, 0o666)
        case "the application, for its group": try open(app, 0o775)
        case "the application is a link":
            let elsewhere = home.url.appendingPathComponent("elsewhere")
            try FileManager.default.moveItem(at: app, to: elsewhere)
            try FileManager.default.createSymbolicLink(atPath: app.path, withDestinationPath: elsewhere.path)
        case "the folder of the person, for its group": try open(app.deletingLastPathComponent(), 0o775)
        default: break
        }
        let result = try home.run(delivers(try home.archive("0.4.0")) + accepts)
        #expect((result.status == 0) == row.started && result.output == (row.started ? "SERVING 0.4.0\n" : ""), "\(result.messages)")
        #expect(FileManager.default.fileExists(atPath: home.url.appendingPathComponent("ran").path) == row.started)
        if !row.started {
            #expect(result.messages.contains("其他帳號可以改寫") && result.messages.contains(home.url.path), "\(result.messages)")
            #expect(home.asked() == nil)
        }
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

    // spectra-scenario: claude-code-plugin / A link leads nowhere / links that lead nowhere
    // spec-example: claude-code-plugin / links that lead nowhere
    @Test(arguments: [".local", ".local/bin"]) func aLinkThatLeadsNowhereIsNamed(_ place: String) throws {
        let home = try Home()
        let item = home.url.appendingPathComponent(place)
        try FileManager.default.createDirectory(at: item.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: item.path, withDestinationPath: home.url.path + "/gone")
        let result = try home.run(delivers(try home.archive("0.4.0")) + accepts)
        #expect(result.status == 1 && result.output.isEmpty)
        #expect(result.messages.contains("\(item.path) 是指向不存在位置的連結"), "\(result.messages)")
    }
}

import Darwin
import Foundation
import Testing

@testable import Installing

/// A home directory and an Applications folder for one test. The real ones are never touched.
private final class Place {
    let url: URL
    init() throws {
        // Without a link in the path: links are compared as they are written.
        url = URL(fileURLWithPath: "/private/tmp/che-vpn-installer-\(UUID().uuidString)")
        for name in ["home", "Applications"] {
            try FileManager.default.createDirectory(at: url.appendingPathComponent(name), withIntermediateDirectories: true)
        }
    }
    deinit {
        chmod(shared, 0o755)
        try? FileManager.default.removeItem(at: url)
    }
    var home: String { url.path + "/home" }
    var shared: String { url.path + "/Applications" }
    var app: String { shared + "/Che VPN.app" }
    var personal: String { home + "/Applications/Che VPN.app" }
    var link: String { home + "/.local/bin/che-vpn" }
    var base: String { home + "/.local/libexec" }

    func installer(_ source: String) -> Installer {
        var made = Installer(source: source, home: home, shared: shared)
        // Only what the test says is running, so that other tests do not matter.
        made.running = { [] }
        made.patience = 0.3
        return made
    }
    func leads() -> String? { try? FileManager.default.destinationOfSymbolicLink(atPath: link) }
    func lead(to target: String) throws {
        try FileManager.default.createDirectory(atPath: home + "/.local/bin", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: target)
    }
    /// Everything there with what it holds, without the lock, which always stays.
    func state() throws -> [String: String] {
        var all: [String: String] = [:]
        for name in try FileManager.default.subpathsOfDirectory(atPath: url.path)
        where !name.hasSuffix(".che-vpn-install.lock") && !name.hasPrefix("made") {
            let path = url.path + "/" + name
            let target = try? FileManager.default.destinationOfSymbolicLink(atPath: path)
            all[name] = target ?? FileManager.default.contents(atPath: path).map { "\($0.count) \($0.hashValue)" } ?? "directory"
        }
        return all
    }

    /// An application as Che VPN is one, signed for this Mac. `mark` makes another build of the same version.
    @discardableResult
    func make(
        _ version: String, at path: String? = nil, mark: String = "", identifier: String = Installer.identifier, signs: Bool = true
    ) throws -> String {
        let app = path ?? url.path + "/made-\(version)\(mark)/Che VPN.app"
        for (name, identifier) in [("MacOS/che-vpn-login", "a.login"), ("MacOS/che-vpn-tunnel", "a.tunnel"), ("Helpers/che-vpn", "a.cli")] {
            let item = app + "/Contents/" + name
            try FileManager.default.createDirectory(atPath: Links.parent(item), withIntermediateDirectories: true)
            try FileManager.default.copyItem(atPath: try program(), toPath: item)
            if signs { try Tool.run("/usr/bin/codesign", ["--force", "--sign", "-", "--identifier", identifier, item]) }
        }
        let info = [
            "CFBundleShortVersionString": version, "CFBundleExecutable": "che-vpn-login", "CFBundleIdentifier": identifier,
            "CFBundlePackageType": "APPL", "Mark": mark,
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: URL(fileURLWithPath: app + "/Contents/Info.plist"))
        if signs { try Tool.run("/usr/bin/codesign", ["--force", "--sign", "-", "--identifier", identifier, app]) }
        return app
    }

    /// A program that says that it runs, and then does nothing until it is ended.
    func program(_ mark: String = "") throws -> String {
        let made = url.path + "/made-program" + mark
        if !FileManager.default.fileExists(atPath: made) {
            try Data("#include <unistd.h>\nconst char *mark = \"\(mark)\";\nint main(void) { write(1, \".\", 1); for (;;) pause(); return mark[0]; }\n".utf8)
                .write(to: URL(fileURLWithPath: made + ".c"))
            try Tool.run("/usr/bin/cc", ["-o", made, made + ".c"])
        }
        return made
    }

    /// The layout of the versions before 0.9.0.
    func makeOld(_ digits: Character...) throws {
        for digit in digits {
            let build = base + "/che-vpn-build-" + String(repeating: digit, count: 16)
            try FileManager.default.createDirectory(atPath: build + "/Che VPN.app/Contents/MacOS", withIntermediateDirectories: true)
            try Data("old".utf8).write(to: URL(fileURLWithPath: build + "/che-vpn"))
        }
        try Data().write(to: URL(fileURLWithPath: base + "/.che-vpn-install.lock"))
        try FileManager.default.createSymbolicLink(
            atPath: base + "/che-vpn", withDestinationPath: base + "/che-vpn-build-" + String(repeating: digits.last!, count: 16))
        try lead(to: base + "/che-vpn/che-vpn")
    }
}

private func started(_ program: String) throws -> Process {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: program)
    // Until it says so it is still being started, and the system ends it when its file is exchanged then.
    let ready = Pipe()
    process.standardOutput = ready
    try process.run()
    #expect(try ready.fileHandleForReading.read(upToCount: 1)?.count == 1)
    return process
}

/// One after another: what happens to a signal is the same for the whole program.
@Suite(.serialized) struct InstallerTests {
    // spectra-scenario: packaging / The application is installed
    // spectra-scenario: packaging / The application is installed / where the application goes
    @Test(arguments: [
        ("nothing", "shared"), ("an older version in the first", "shared"), ("an older version in the second", "personal"),
        ("another build of the same version in the first", "shared"),
        ("an older version in the second, and one of another account in the first", "personal"),
        ("an older version in the first, and the second is a link to the first", "shared"),
        ("the same application with a program of an older build in it", "shared"),
    ])
    func theApplicationGoesToOnePlace(before: String, place: String) throws {
        let test = try Place()
        let source = try test.make("0.9.0")
        // As a build is whose maker lets the group write what is new.
        for item in ["", "/Contents", "/Contents/Info.plist", "/Contents/Helpers/che-vpn"] { chmod(source + item, 0o775) }
        if before.hasPrefix("an older version in the first") { try test.make("0.8.9", at: test.app) }
        if before.hasSuffix("a link to the first") {
            try FileManager.default.createSymbolicLink(atPath: test.home + "/Applications", withDestinationPath: test.shared)
        }
        if before.hasPrefix("the same application") {
            // The seal of an application asks a program in it only for its name and its maker.
            try FileManager.default.copyItem(atPath: source, toPath: test.app)
            let tunnel = test.app + "/Contents/MacOS/che-vpn-tunnel"
            try FileManager.default.removeItem(atPath: tunnel)
            try FileManager.default.copyItem(atPath: try test.program("older"), toPath: tunnel)
            try Tool.run("/usr/bin/codesign", ["--force", "--sign", "-", "--identifier", "a.tunnel", tunnel])
        }
        if before.hasPrefix("another build") { try test.make("0.9.0", at: test.app, mark: "x") }
        if before.hasPrefix("an older version in the second") { try test.make("0.8.9", at: test.personal) }
        var installer = test.installer(source)
        // A seal of this Mac holds the content of each program. One of a publisher holds only its name and its maker, and
        // passes here.
        if before.hasPrefix("the same application") { installer.known = { _ in } }
        if before.contains("another account") {
            try test.make("0.9.5", at: test.app)
            installer.owner = { $0 == test.app ? 4_000 : Installer.owner($0) }
        }
        let target = place == "shared" ? test.app : test.personal
        #expect(try installer.run() == .installed(target))
        #expect(test.leads() == target + "/Contents/Helpers/che-vpn")
        #expect(Installer.code(target) != nil && Installer.code(target) == Installer.code(source))
        guard !before.hasSuffix("a link to the first") else { return }
        let other = place == "shared" ? test.personal : test.app
        #expect(FileManager.default.fileExists(atPath: other) == before.contains("another account"))
        // Nothing that was begun stays, and only the owner can write what was installed.
        for folder in [test.shared, test.home + "/Applications"] {
            #expect(((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).allSatisfy { $0 == "Che VPN.app" })
        }
        for item in [""] + (try FileManager.default.subpathsOfDirectory(atPath: target)).map({ "/" + $0 }) {
            var info = stat()
            #expect(lstat(target + item, &info) == 0 && info.st_mode & 0o022 == 0 && info.st_uid == getuid(), "\(item)")
        }
        // The source is still there: make install keeps its build.
        #expect(FileManager.default.fileExists(atPath: source))
    }

    // spectra-scenario: packaging / A version is there already
    // spectra-scenario: packaging / A version is there already / versions that stay
    @Test(arguments: ["a newer version", "0.10.0 against 0.9.0", "the same build", "itself"])
    func aVersionThatIsNewEnoughStays(there: String) throws {
        let test = try Place()
        let source = try test.make("0.9.0")
        switch there {
        case "a newer version": try test.make("1.0.0", at: test.app)
        case "0.10.0 against 0.9.0": try test.make("0.10.0", at: test.app)
        default: try FileManager.default.copyItem(atPath: source, toPath: test.app)
        }
        let before = Installer.code(test.app)
        #expect(try test.installer(there == "itself" ? test.app : source).run() == .kept(test.app))
        #expect(Installer.code(test.app) == before)
        #expect(test.leads() == test.app + "/Contents/Helpers/che-vpn")
    }

    // spectra-scenario: packaging / The application cannot be installed
    // spectra-scenario: packaging / The application cannot be installed / what an installation is refused for
    @Test(arguments: [
        ("both places have one", "有兩份 Che VPN"), ("the folder cannot be written", "不能寫入"),
        ("everyone can write the folder", "其他帳號可以改寫"), ("another group can write the folder", "其他帳號可以改寫"),
        ("a group can write the folder of the person", "其他帳號可以改寫"),
        ("a rule lets everyone add to the folder", "其他帳號可以改寫"), ("a rule lets everyone remove from the folder", "其他帳號可以改寫"),
        ("the folder belongs to another account", "其他帳號可以改寫"),
        ("the folder cannot be written, and has an older version", "不能更新"),
        ("of another account", "是另一個帳號安裝的"), ("a file", "不是應用程式"), ("a link", "不是應用程式"),
        ("changed after it was signed", "不是完整的 Che VPN"), ("another application", "不是完整的 Che VPN"),
        ("not signed", "不是完整的 Che VPN"), ("without a version", "沒有三段數字的版本"),
        ("the new one is damaged", "codesign"), ("the system does not allow the exchange", "App 管理"),
        ("the command is a file", "保留原有檔案"), ("the command leads elsewhere", "保留原有連結"),
        ("the command cannot be written", ".local/bin"), ("no home directory", "沒有設定家目錄"),
    ])
    func nothingChangesWhenItIsRefused(reason: String, message: String) throws {
        let test = try Place()
        let source = try test.make("0.9.0")
        var installer = test.installer(source)
        let files = FileManager.default
        switch reason {
        case "both places have one":
            try test.make("0.8.1", at: test.app)
            try test.make("0.8.2", at: test.personal)
        case "the folder cannot be written": chmod(test.shared, 0o555)
        case "everyone can write the folder": chmod(test.shared, 0o777)
        case "another group can write the folder":
            chown(test.shared, getuid(), 20)
            chmod(test.shared, 0o775)
        case "a rule lets everyone add to the folder":
            try Tool.run("/bin/chmod", ["+a", "everyone allow add_file", test.shared])
        case "a rule lets everyone remove from the folder":
            try Tool.run("/bin/chmod", ["+a", "everyone allow delete_child", test.shared])
        case "the folder belongs to another account":
            // Also as in /tmp: its owner can exchange what is there all the same.
            chmod(test.shared, 0o1777)
            installer.owner = { $0 == test.shared ? 4_000 : Installer.owner($0) }
        case "a group can write the folder of the person":
            try test.make("0.8.9", at: test.personal)
            chmod(test.home + "/Applications", 0o775)
        case "the folder cannot be written, and has an older version":
            try test.make("0.8.9", at: test.app)
            chmod(test.shared, 0o555)
        case "of another account":
            try test.make("0.8.9", at: test.app)
            installer.owner = { $0 == test.app ? 4_000 : Installer.owner($0) }
        case "a file": try Data("mine".utf8).write(to: URL(fileURLWithPath: test.app))
        case "a link":
            try test.make("0.8.9", at: test.url.path + "/elsewhere/Che VPN.app")
            try files.createSymbolicLink(atPath: test.app, withDestinationPath: test.url.path + "/elsewhere/Che VPN.app")
        case "changed after it was signed":
            try test.make("0.8.9", at: test.app)
            try Data("x".utf8).write(to: URL(fileURLWithPath: test.app + "/Contents/more"))
        case "another application": try test.make("0.8.9", at: test.app, identifier: "org.example.other")
        case "not signed": try test.make("0.8.9", at: test.app, signs: false)
        case "without a version": try test.make("next", at: test.app)
        case "the new one is damaged": try Data("x".utf8).write(to: URL(fileURLWithPath: source + "/Contents/more"))
        case "the system does not allow the exchange":
            try test.make("0.8.9", at: test.app)
            installer.exchange = { _, _, _ in
                errno = EPERM
                return -1
            }
        case "the command is a file":
            try files.createDirectory(atPath: test.home + "/.local/bin", withIntermediateDirectories: true)
            try Data("mine".utf8).write(to: URL(fileURLWithPath: test.link))
        case "the command leads elsewhere": try test.lead(to: "/usr/bin/true")
        case "the command cannot be written":
            // Known only after the application was exchanged: it is put back.
            try test.make("0.8.9", at: test.app)
            try test.lead(to: test.app + "/Contents/Helpers/che-vpn")
            let exchange = installer.exchange
            let folder = test.home + "/.local/bin"
            installer.exchange = {
                defer { chmod(folder, 0o555) }
                return exchange($0, $1, $2)
            }
        case "no home directory":
            installer = Installer(source: source, home: "", shared: test.shared)
        default: break
        }
        let before = try test.state()
        #expect {
            try installer.run()
        } throws: { error in
            ((error as? Refusal)?.description ?? "\(error)").contains(message)
        }
        chmod(test.home + "/.local/bin", 0o755)
        chmod(test.shared, 0o755)
        let after = try test.state().filter { before[$0.key] != nil || !["home/.local", "home/.local/bin"].contains($0.key) }
        #expect(after == before)
    }

    // spectra-scenario: packaging / Che VPN is in use
    // spectra-scenario: packaging / Che VPN is in use / what counts as in use
    @Test(arguments: [
        ("Contents/MacOS/che-vpn-login", false), ("Contents/MacOS/che-vpn-tunnel", false), ("Contents/Helpers/che-vpn", true),
    ])
    func aVersionInUseIsNotExchanged(program: String, exchanged: Bool) throws {
        let test = try Place()
        let source = try test.make("0.9.0")
        try test.make("0.8.9", at: test.app)
        try test.lead(to: test.app + "/Contents/Helpers/che-vpn")
        let before = try test.state()
        let process = try started(test.app + "/" + program)
        defer { process.terminate() }
        // The programs of this Mac as they are.
        var installer = test.installer(source)
        installer.running = Installer.runningPrograms
        let exchange = installer.exchange
        var begun = 0
        installer.exchange = {
            begun += 1
            return exchange($0, $1, $2)
        }
        #expect(try installer.run() == (exchanged ? .installed(test.app) : .busy(test.app)))
        // The program of a connection is not even moved for a moment.
        #expect(begun == (exchanged ? 1 : 0))
        #expect(process.isRunning)
        if !exchanged { #expect(try test.state() == before) }
        // When it has ended, the update goes on.
        process.terminate()
        process.waitUntilExit()
        #expect(try installer.run() == (exchanged ? .kept(test.app) : .installed(test.app)))
        #expect(Installer.code(test.app) == Installer.code(source))
    }

    // spectra-scenario: packaging / Che VPN is started during the installation
    // spectra-scenario: packaging / Che VPN is started during the installation / started between the look and the exchange
    @Test func aVersionThatStartsMeanwhileIsPutBack() throws {
        let test = try Place()
        let source = try test.make("0.9.0")
        try test.make("0.8.9", at: test.app)
        let code = Installer.code(test.app)
        var process: Process?
        defer { process?.terminate() }
        var installer = test.installer(source)
        installer.running = Installer.runningPrograms
        let exchange = installer.exchange
        installer.exchange = {
            if process == nil { process = try? started(test.app + "/Contents/MacOS/che-vpn-login") }
            return exchange($0, $1, $2)
        }
        #expect(try installer.run() == .busy(test.app))
        #expect(process?.isRunning == true, "ended with \(process?.terminationStatus ?? -1)")
        #expect(Installer.code(test.app) == code)
        #expect(test.leads() == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: test.shared) == ["Che VPN.app"])
    }

    // spectra-scenario: packaging / A version from before 0.9.0 is there
    // spectra-scenario: packaging / A version from before 0.9.0 is there / what is left of the old layout
    @Test func theOldLayoutIsRemovedWhenNothingRunsThere() throws {
        let test = try Place()
        try test.makeOld("1", "2", "3")
        for kept in ["che-vpn-build-mine", "other"] {
            try FileManager.default.createDirectory(atPath: test.base + "/" + kept, withIntermediateDirectories: true)
        }
        var installer = test.installer(try test.make("0.9.0"))
        let used = test.base + "/che-vpn-build-2222222222222222"
        // The server of an AI client. A connection would hold the installation back.
        installer.running = { [used + "/che-vpn"] }
        #expect(!installer.oldLayoutIsInUse())
        #expect(try installer.run() == .installed(test.app))
        // The person is told to start that client again: the old program does not find the others any more.
        #expect(installer.oldLayoutIsInUse())
        #expect(test.leads() == test.app + "/Contents/Helpers/che-vpn")
        func left() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: test.base).sorted() }
        #expect(try left() == ["che-vpn-build-2222222222222222", "che-vpn-build-mine", "other"])
        // The next start of the server removes the rest.
        installer.running = { [] }
        installer.removeOldLayout()
        #expect(!installer.oldLayoutIsInUse())
        #expect(try left() == ["che-vpn-build-mine", "other"])
    }

    // spectra-scenario: packaging / A version from before 0.9.0 is there / the old layout stays as long as it is needed
    @Test(arguments: ["the command leads there", "there is no command", "the installation is refused"])
    func theOldLayoutStaysWhenTheCommandNeedsIt(when: String) throws {
        let test = try Place()
        try test.makeOld("1")
        if when == "there is no command" { unlink(test.link) }
        if when == "the installation is refused" { chmod(test.shared, 0o555) }
        let before = try test.state()
        let installer = test.installer(try test.make("0.9.0"))
        if when == "the installation is refused" { #expect(throws: Refusal.self) { try installer.run() } } else { installer.removeOldLayout() }
        #expect(try test.state() == before)
    }

    // spectra-scenario: packaging / Che VPN is in use / a version from before 0.9.0 in use
    @Test(arguments: ["che-vpn-login", "che-vpn-tunnel"]) func aConnectionOfTheOldLayoutHoldsTheUpdateBack(program: String) throws {
        let test = try Place()
        try test.makeOld("1", "2")
        var installer = test.installer(try test.make("0.9.0"))
        let before = try test.state()
        // Also from a version that is not the one in use: a connection keeps the version it began with.
        let old = test.base + "/che-vpn-build-1111111111111111/Che VPN.app"
        installer.running = { [old + "/Contents/MacOS/" + program] }
        #expect(try installer.run() == .busy(old))
        #expect(try test.state() == before)
        installer.running = { [] }
        #expect(try installer.run() == .installed(test.app))
    }

    // spectra-scenario: packaging / A version is there already / an application with a colour
    @Test func aColourOfTheFinderDoesNotHoldAnUpdateBack() throws {
        let test = try Place()
        try test.make("0.8.9", at: test.app)
        var colour = [UInt8](repeating: 0, count: 32)
        colour[9] = 0x0c
        #expect(setxattr(test.app, "com.apple.FinderInfo", colour, colour.count, 0, XATTR_NOFOLLOW) == 0)
        #expect(try test.installer(try test.make("0.9.0")).run() == .installed(test.app))
    }

    // spectra-scenario: packaging / The application cannot be installed / the old one cannot be put back
    @Test func theOldApplicationIsKeptWhenItCannotBePutBack() throws {
        let test = try Place()
        try test.make("0.8.9", at: test.app)
        let code = Installer.code(test.app)
        var installer = test.installer(try test.make("0.9.0"))
        let exchange = installer.exchange
        var times = 0
        installer.exchange = {
            times += 1
            if times == 1 {
                // The link cannot be made after this.
                chmod(test.home + "/.local/bin", 0o555)
                return exchange($0, $1, $2)
            }
            errno = EIO
            return -1
        }
        defer { chmod(test.home + "/.local/bin", 0o755) }
        var said = ""
        do { _ = try installer.run() } catch { said = (error as? Refusal)?.description ?? "\(error)" }
        let kept = try FileManager.default.contentsOfDirectory(atPath: test.shared).filter { $0 != "Che VPN.app" }
        try #require(kept.count == 1)
        let old = test.shared + "/" + kept[0] + "/Che VPN.app"
        #expect(said.contains(old), "\(said)")
        #expect(Installer.code(old) == code)
    }

    // spectra-scenario: packaging / An installation was ended by force / signals
    @Test func signalsWaitUntilTheInstallationIsDone() throws {
        let test = try Place()
        var installer = test.installer(try test.make("0.9.0"))
        func ignored() -> Bool {
            [SIGHUP, SIGINT, SIGTERM, SIGPIPE].allSatisfy {
                var now = sigaction()
                sigaction($0, nil, &now)
                return unsafeBitCast(now.__sigaction_u.__sa_handler, to: Int.self) == unsafeBitCast(SIG_IGN, to: Int.self)
            }
        }
        #expect(!ignored())
        var seen: [Bool] = []
        let (signed, exchange) = (installer.signed, installer.exchange)
        installer.signed = {
            seen.append(ignored())
            try signed($0)
        }
        installer.exchange = {
            seen.append(ignored())
            return exchange($0, $1, $2)
        }
        #expect(try installer.run() == .installed(test.app))
        #expect(seen == [true, true] && !ignored())
    }

    // spectra-scenario: packaging / Two installations at the same time
    // spectra-scenario: packaging / Two installations at the same time / the second one waits
    @Test func oneInstallationAtATime() async throws {
        let test = try Place()
        try FileManager.default.createDirectory(atPath: test.home + "/.local/bin", withIntermediateDirectories: true)
        let lock = open(test.home + "/.local/bin/.che-vpn-install.lock", O_RDWR | O_CREAT, 0o600)
        #expect(flock(lock, LOCK_EX) == 0)
        var installer = test.installer(try test.make("0.9.0"))
        #expect(throws: Refusal("另一個安裝正在進行，等不到它完成。")) { try installer.run() }
        #expect(!FileManager.default.fileExists(atPath: test.app))
        installer.patience = 20
        // The lock goes with the program that holds it.
        Task.detached {
            try? await Task.sleep(for: .milliseconds(300))
            close(lock)
        }
        #expect(try installer.run() == .installed(test.app))
    }

    // spectra-scenario: packaging / An installation was ended by force
    // spectra-scenario: packaging / An installation was ended by force / what the next installation does
    @Test func theNextInstallationCompletesOneThatWasKilled() throws {
        let test = try Place()
        let source = try test.make("0.9.0")
        // The application was exchanged, the command still leads to the old layout, and the old version is left over.
        try test.makeOld("1")
        try FileManager.default.copyItem(atPath: source, toPath: test.app)
        let left = test.shared + "/.che-vpn-" + UUID().uuidString.lowercased()
        let others = [".che-vpn-mine", ".che-vpn-", "Other.app"].map { test.shared + "/" + $0 }
        for path in [left] + others { try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true) }
        let installer = test.installer(source)
        #expect(try installer.run() == .kept(test.app))
        #expect(test.leads() == test.app + "/Contents/Helpers/che-vpn")
        // A young one can belong to an installation of another account.
        installer.removeLeftovers(test.shared)
        #expect(FileManager.default.fileExists(atPath: left))
        installer.removeLeftovers(test.shared, now: time(nil) + 3700)
        #expect(!FileManager.default.fileExists(atPath: left))
        #expect(others.allSatisfy { FileManager.default.fileExists(atPath: $0) })
    }

    // spectra-scenario: packaging / The home directory is written into the links
    // spectra-scenario: packaging / The home directory is written into the links / the home directory in the links
    @Test(arguments: [
        ("H", "H"), ("/H", "/H"), ("//H", "H"), ("H/", "H"), ("H//./a", "H/a"), ("H/a/../b", "H/a/../b"),
        ("H/./\u{301}a", "H/\u{301}a"),
        ("", nil), ("H without its first slash", nil), (".", nil), ("/", nil), ("//", nil),
    ] as [(String, String?)])
    func theHomeDirectoryIsWrittenAsTheLauncherReadsIt(given: String, written: String?) throws {
        let test = try Place()
        for name in ["a", "b", "\u{301}a"] {
            try FileManager.default.createDirectory(atPath: test.home + "/" + name, withIntermediateDirectories: true)
        }
        let home =
            given == "H without its first slash"
            ? String(test.home.dropFirst()) : given.replacingOccurrences(of: "H", with: test.home)
        // In the second place, so that the home directory is in what the link holds.
        guard let written else {
            var refused = Installer(source: try test.make("0.9.0"), home: home, shared: test.shared)
            refused.running = { [] }
            #expect(throws: Refusal("沒有設定家目錄。")) { try refused.run() }
            #expect(!FileManager.default.fileExists(atPath: test.app))
            return
        }
        let expected = written.replacingOccurrences(of: "H", with: test.home)
        try test.make("0.8.9", at: expected + "/Applications/Che VPN.app")
        var installer = Installer(source: try test.make("0.9.0"), home: home, shared: test.shared)
        installer.running = { [] }
        #expect(try installer.run() == .installed(expected + "/Applications/Che VPN.app"))
        #expect(
            try FileManager.default.destinationOfSymbolicLink(atPath: expected + "/.local/bin/che-vpn")
                == expected + "/Applications/Che VPN.app/Contents/Helpers/che-vpn")
    }

    // spectra-scenario: packaging / Something is in the place of the command
    // spectra-scenario: packaging / Something is in the place of the command / links that are replaced
    @Test(arguments: [
        ("BASE/che-vpn/che-vpn", true), ("/BASE/che-vpn/che-vpn", true), ("SHARED/Che VPN.app/Contents/Helpers/che-vpn", true),
        ("HOME/Applications/Che VPN.app/Contents/Helpers/che-vpn", true),
        ("SHARED/Che VPN.app/Contents/MacOS/che-vpn-login", false), ("SHARED/Che VPN.app/Contents/Helpers/che-vpn/", false),
        ("SHARED/Other.app/Contents/Helpers/che-vpn", false), ("BASE/che-vpn", false), ("/usr/bin/true", false),
    ])
    func theCommandIsReplacedOnlyWhenItIsOurs(held: String, replaced: Bool) throws {
        let test = try Place()
        let target = held.replacingOccurrences(of: "BASE", with: test.base).replacingOccurrences(of: "SHARED", with: test.shared)
            .replacingOccurrences(of: "HOME", with: test.home)
        try test.lead(to: target)
        let installer = test.installer(try test.make("0.9.0"))
        if replaced {
            #expect(try installer.run() == .installed(test.app))
            #expect(test.leads() == test.app + "/Contents/Helpers/che-vpn")
        } else {
            #expect(throws: Refusal("保留原有連結，未覆寫 \(test.link)")) { try installer.run() }
            #expect(test.leads() == target && !FileManager.default.fileExists(atPath: test.app))
        }
    }

    /// To Swift a slash and an accent after it are one character. To the launcher, and to the system, they are two.
    @Test func aSlashBeforeAnAccentIsASlash() {
        let path = "/home/\u{301}a/\u{301}b/"
        #expect(Array(Links.name(path).utf8) == Array("\u{301}b".utf8))
        #expect(Array(Links.parent(path).utf8) == Array("/home/\u{301}a".utf8))
        #expect(Array(Installer.tidy("//house/./\u{301}a//").utf8) == Array("//house/\u{301}a".utf8))
    }

    // spectra-scenario: packaging / Che VPN is in use / whose programs count
    @Test func onlyProgramsOfThisAccountAndTheSystemCount() throws {
        let all = try Tool.run("/bin/ps", ["-axo", "uid=,comm="]).text.split(separator: "\n").compactMap { line -> (UInt32, String)? in
            let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard parts.count == 2, let uid = UInt32(parts[0]), parts[1].hasPrefix("/") else { return nil }
            return (uid, String(parts[1]))
        }
        let ours = Set(all.filter { $0.0 == getuid() || $0.0 == 0 }.map(\.1))
        let others = Set(all.map(\.1)).subtracting(ours)
        let running = Set(Installer.runningPrograms())
        #expect(running.contains("/sbin/launchd") && !others.isEmpty)
        #expect(running.isDisjoint(with: others), "\(running.intersection(others))")
    }

    // spectra-scenario: packaging / The application is installed / who can change what was installed
    @Test func accessRulesDoNotComeAlong() throws {
        let test = try Place()
        let source = try test.make("0.9.0")
        // One on the build itself, and one of this account that everything new in the folder takes over. One that denies and
        // one that lets others read are on many folders.
        for rule in ["user:\(NSUserName()) allow add_file,write,file_inherit,directory_inherit", "everyone allow list,search", "everyone deny delete"] {
            try Tool.run("/bin/chmod", ["+a", rule, test.shared])
        }
        try Tool.run("/bin/chmod", ["+a", "everyone allow write,append", source + "/Contents/Helpers/che-vpn"])
        #expect(try test.installer(source).run() == .installed(test.app))
        let rules = try Tool.run("/usr/bin/find", [test.app, "-acl"]).text
        #expect(rules.isEmpty, "\(rules)")
    }

    @Test func theApplicationOfAProgramIsFound() {
        #expect(Installer.application(holding: "/A/Che VPN.app/Contents/Helpers/che-vpn") == "/A/Che VPN.app")
        for path in ["/A/che-vpn", "/Che VPN.app/Contents/MacOS/che-vpn-login", "Che VPN.app/Contents/Helpers/che-vpn", "/A/Other.app/Contents/Helpers/che-vpn"] {
            #expect(Installer.application(holding: path) == nil, "\(path)")
        }
    }
}

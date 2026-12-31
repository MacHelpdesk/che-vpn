import Darwin
import Foundation
import LocalChannel
import Testing

// The local channel between the sign-in program and the tunnel program, and what the tunnel program refuses. Without
// administrator rights, real credentials or a network connection.

@Test func onlyPlainAddressesAndPathsOfAGatewayAreAccepted() {
    let origins: [(String, Bool)] = [
        ("https://vpn.example.org/", true), ("https://vpn.example.org:8443/", true), ("http://vpn.example.org/", false),
        ("https://example.org:0/", false), ("https://example.org:99999/", false), ("https://user@vpn.example.org/", false),
        ("https://example.net/anything", false), ("https://evil.test/;data", false), ("https://vpn.exa\nmple.org/", false),
    ]
    for (origin, valid) in origins { #expect((cv_valid_origin(origin) != 0) == valid, "\(origin.debugDescription)") }
    let paths: [(String, Bool)] = [
        ("/login/group-path_123", true), ("https://other.example.org/", false), ("/login?code=123", false),
        ("/test\n\radditional", false), ("//other.example.org", false), ("/../other", false),
    ]
    for (path, valid) in paths { #expect((cv_valid_path(path) != 0) == valid, "\(path.debugDescription)") }
}

@Test func theInterfaceIsHandedOverOnceAndARefusalIsNotOne() throws {
    var pair: [Int32] = [-1, -1]
    var fake: [Int32] = [-1, -1]
    try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
    defer { for fd in pair { close(fd) } }
    try #require(socketpair(AF_UNIX, SOCK_DGRAM, 0, &fake) == 0)
    #expect(cv_pass_interface(pair[0], fake[0]) == 0)
    let device = cv_take_interface(pair[1])
    #expect(device >= 0 && device != fake[0])
    close(fake[0])
    #expect(send(device, "x", 1, 0) == 1)
    var byte: UInt8 = 0
    #expect(recv(fake[1], &byte, 1, 0) == 1 && byte == UInt8(ascii: "x"))
    close(device)
    close(fake[1])
    #expect(send(pair[0], "N", 1, 0) == 1 && cv_take_interface(pair[1]) == -1)
}

@Test func anAddressIsLookedForOnTheNamedInterfaceAndANewOneNeedsAnAdministrator() {
    #expect(cv_owns_ipv4("lo0", 0x7f00_0001) != 0)
    #expect(cv_owns_ipv4("doesNotExist", 0x0a00_0001) == 0)
    var name = [CChar](repeating: 0, count: 32)
    #expect(geteuid() != 0 && cv_open_utun(&name, name.count) < 0)
}

@Test func onlyTheExpectedProgramOfTheExpectedUserIsAccepted() throws {
    var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
    try #require(proc_pidpath(getpid(), &buffer, UInt32(buffer.count)) > 0)
    let own = String(cString: buffer)
    var path = [CChar](repeating: 0, count: 108)
    let listener = cv_listen(&path, path.count)
    try #require(listener >= 0)
    var info = stat()
    #expect(lstat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFSOCK && info.st_mode & 0o077 == 0)

    // Another process is not the one the caller expects at the other end.
    #expect(cv_dial(path, getuid(), getpid() + 1) == -1)
    let left = cv_accept(listener, getuid(), own, 150)
    if left >= 0 { close(left) }

    let client = cv_dial(path, getuid(), getpid())
    let server = cv_accept(listener, getuid(), own, 1000)
    try #require(client >= 0 && server >= 0)
    var text = [CChar](repeating: 0, count: 500)
    #expect(cv_send_frame(client, "demo", 4) == 0)
    #expect(cv_receive_frame(server, &text, text.count) == 4 && String(cString: text) == "demo")
    #expect(cv_send_frame(client, [97, 0, 98] as [UInt8], 3) == 0)
    #expect(cv_receive_frame(server, &text, text.count) == -1)
    #expect(cv_send_frame(client, text, 0) == -1)
    #expect(cv_send_frame(client, "large", 5) == 0)
    #expect(cv_receive_frame(server, &text, 3) == -1)
    close(client)
    close(server)

    for (user, program) in [(getuid(), "/bin/sh"), (getuid() + 1, own)] {
        let client = cv_dial(path, getuid(), getpid())
        #expect(client >= 0)
        #expect(cv_accept(listener, user, program, 1000) == -1, "\(user) \(program)")
        close(client)
    }
    cv_dispose(listener, path)
    #expect(access(path, F_OK) == -1)
}

private final class ThisBuild {}

@Test func theTunnelProgramRefusesWhatIsNotAGateway() throws {
    let tunnel = Bundle(for: ThisBuild.self).bundleURL.deletingLastPathComponent().appendingPathComponent("che-vpn-tunnel")
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-tunnel-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    func run(_ program: String, _ arguments: [String], _ input: Data = Data()) throws -> (Int32, String, String) {
        let files = ["in", "out", "err"].map { folder.appendingPathComponent($0) }
        for file in files { try (file == files[0] ? input : Data()).write(to: file) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        process.standardInput = try FileHandle(forReadingFrom: files[0])
        process.standardOutput = try FileHandle(forWritingTo: files[1])
        process.standardError = try FileHandle(forWritingTo: files[2])
        try process.run()
        let end = ContinuousClock.now + .seconds(60)
        while process.isRunning && ContinuousClock.now < end { usleep(5000) }
        try #require(!process.isRunning, "\(arguments)")
        return (
            process.terminationStatus, try String(contentsOf: files[1], encoding: .utf8),
            try String(contentsOf: files[2], encoding: .utf8)
        )
    }
    #expect(try run(tunnel.path, ["--check"]) == (0, "che-vpn/5\n", ""))
    let invalid = try run(tunnel.path, ["0", "0", "/tmp/no"])
    #expect(invalid.0 != 0 && invalid.1.isEmpty)
    for input in [
        "", "https://example.org/\n", "https://guest@example.org/\n/\n", "https://example.org/\n/a?token=NO_ECHO\n",
        "https://example.org/\n/\nEXTRA\n", "https://example.org/\n/\0extra\n", String(repeating: "x", count: 4096),
    ] {
        #expect(try run(tunnel.path, ["--prepare-pulse"], Data(input.utf8)) == (64, "", ""), "\(input.prefix(60).debugDescription)")
    }
    let linked = try run("/usr/bin/otool", ["-L", tunnel.path]).1.lowercased()
    #expect(!linked.isEmpty && !linked.contains("openconnect") && !linked.contains("gnutls"))
}

/// The build of the package does not stop at a warning. This file checks who is at the other end of the channel.
@Test func theChannelCompilesWithoutAWarning() throws {
    let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Sources/LocalChannel")
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
    process.arguments = [
        "clang", "-fsyntax-only", "-Wall", "-Wextra", "-Werror", "-std=c11", "-D_DARWIN_C_SOURCE",
        "-I", source.appendingPathComponent("include").path, source.appendingPathComponent("channel.c").path,
    ]
    try process.run()
    let end = ContinuousClock.now + .seconds(60)
    while process.isRunning && ContinuousClock.now < end { usleep(5000) }
    try #require(!process.isRunning)
    #expect(process.terminationStatus == 0)
}

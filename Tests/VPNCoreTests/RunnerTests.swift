import Foundation
import Testing

@testable import VPNCore

private func helperScript(_ dir: URL, _ body: String) throws -> URL {
    let file = dir.appendingPathComponent("test-helper")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try ("#!/bin/sh\n" + body + "\n").write(to: file, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
    return file
}

@Test func preflightIsASeparateUnprivilegedProcessWithNoEndpointInItsArguments() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = try helperScript(
        folder,
        #"""
        test "$#" = 1 && test "$1" = "--prepare-pulse" || exit 1
        test "$(id -u)" != 0 || exit 2
        read -r origin && read -r path || exit 3
        test "$origin" = 'https://vpn.example.org:8443/' || exit 4
        test "$path" = '/staff/signin' || exit 5
        if read -r extra; then exit 6; fi
        echo "che-vpn/check/1 K"
        """#)
    let check = PulseCheck(executable: file)
    try await check.run(try Endpoint("https://vpn.example.org:8443/staff/signin"), cancelled: { false })
}

@Test func unknownOrMismatchedCheckResponsesNeverStartAWebSession() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    for (text, expected): (String, Failure) in [
        ("che-vpn/check/1 P", .pulseNegotiation), ("che-vpn/check/1 E", .certificateInvalid),
        ("che-vpn/check/1 B", .httpForbidden), ("che-vpn/check/1 H", .hostCheckRequired),
        ("che-vpn/check/1 F", .transportError), ("che-vpn/check/1 ?", .helperUnavailable),
        ("che-vpn/check/1 K bad", .helperUnavailable), ("che-vpn/check/2 K", .helperUnavailable),
        ("K", .helperUnavailable), ("", .helperUnavailable),
    ] {
        let file = try helperScript(folder, "cat >/dev/null\necho '\(text)'")
        let check = PulseCheck(executable: file)
        await #expect(throws: expected) {
            try await check.run(try Endpoint("https://vpn.example.org/"), cancelled: { false })
        }
    }
}

@Test func processTimeoutAndCancellationAreBounded() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = try helperScript(folder, "cat >/dev/null\nexec /bin/sleep 15")
    let check = PulseCheck(executable: file, timeout: .milliseconds(150))
    let start = ContinuousClock.now
    await #expect(throws: Failure.timeout) {
        try await check.run(try Endpoint("https://vpn.example.org/"), cancelled: { false })
    }
    await #expect(throws: CancellationError.self) {
        try await check.run(try Endpoint("https://vpn.example.org/"), cancelled: { true })
    }
    #expect(start.duration(to: .now) < .seconds(3))
}

/// A helper that does not end when it is asked to is ended, and the check answers.
@Test func aHelperThatIgnoresTheRequestToEndDoesNotHoldTheCheck() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = try helperScript(
        folder, "trap '' TERM\ncat >/dev/null\nn=0\nwhile [ $n -lt 300 ]; do /bin/sleep 0.1; n=$((n+1)); done")
    let check = PulseCheck(executable: file, timeout: .milliseconds(600))
    let start = ContinuousClock.now
    await #expect(throws: Failure.timeout) {
        try await check.run(try Endpoint("https://vpn.example.org/"), cancelled: { false })
    }
    #expect(start.duration(to: .now) < .seconds(15))
}

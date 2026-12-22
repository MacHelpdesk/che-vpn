import Darwin
import Foundation

/// One short-lived, unprivileged attempt at the normal Pulse negotiation.
/// There is no credential, cookie or user-controlled executable in the MCP input.
struct PulseCheck: Sendable {
    let executable: URL
    var timeout: Duration = .seconds(16)

    static func installed(_ entry: Endpoint, cancelled: @escaping @Sendable () -> Bool) async throws {
        guard let location = Bundle.main.executableURL else { throw Failure.helperUnavailable }
        let directory = location.resolvingSymlinksInPath().deletingLastPathComponent()
        let app = directory.appendingPathComponent("Che VPN.app")
        let base =
            FileManager.default.fileExists(atPath: app.path)
            ? app.appendingPathComponent("Contents/MacOS") : directory
        let check = Self(executable: base.appendingPathComponent("che-vpn-tunnel"))
        try await check.run(entry, cancelled: cancelled)
    }

    /// Not `waitUntilExit`: called after an `await` that came after `run`, it can stay forever on a program that has
    /// ended. `isRunning` tells the end wherever it is asked.
    private static func ended(_ child: Process, within limit: Duration) -> Bool {
        let last = ContinuousClock.now.advanced(by: limit)
        while child.isRunning {
            guard ContinuousClock.now < last else { return false }
            usleep(5000)
        }
        return true
    }

    func run(_ entry: Endpoint, cancelled: @escaping @Sendable () -> Bool) async throws {
        try Task.checkCancellation()
        if cancelled() { throw CancellationError() }
        guard getuid() != 0, getuid() == geteuid() else { throw Failure.helperUnavailable }
        let child = Process()
        let input = Pipe()
        let output = Pipe()
        child.executableURL = executable
        child.arguments = ["--prepare-pulse"]
        child.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C"]
        child.currentDirectoryURL = URL(fileURLWithPath: "/", isDirectory: true)
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        child.standardInput = input.fileHandleForReading
        let body = entry.origin.absoluteString + "\n" + entry.url.path(percentEncoded: true) + "\n"
        guard body.utf8.count < 2400 else { throw Failure.helperUnavailable }
        do {
            try input.fileHandleForWriting.write(contentsOf: Data(body.utf8))
            try input.fileHandleForWriting.close()
            try child.run()
        } catch { throw Failure.helperUnavailable }
        let deadline = ContinuousClock.now.advanced(by: timeout)
        defer {
            // Only the process we started. It never owns a tunnel or modifies networking.
            if child.isRunning {
                child.terminate()
                if !Self.ended(child, within: .seconds(2)) {
                    kill(child.processIdentifier, SIGKILL)
                    _ = Self.ended(child, within: .seconds(2))
                }
            }
        }
        while child.isRunning {
            try Task.checkCancellation()
            if cancelled() { throw CancellationError() }
            guard ContinuousClock.now < deadline else { throw Failure.timeout }
            try await Task.sleep(for: .milliseconds(100))
        }
        try Task.checkCancellation()
        if cancelled() { throw CancellationError() }
        if child.terminationReason == .uncaughtSignal && child.terminationStatus == SIGALRM {
            throw Failure.timeout
        }
        guard child.terminationReason == .exit, child.terminationStatus == 0,
            let data = try? output.fileHandleForReading.read(upToCount: 64)
        else { throw Failure.helperUnavailable }
        let prefix = Data("che-vpn/check/1 ".utf8)
        guard data.count == prefix.count + 2, data.starts(with: prefix), data.last == 10
        else { throw Failure.helperUnavailable }
        switch data[prefix.count] {
        case 75: return
        case 80: throw Failure.pulseNegotiation
        case 69: throw Failure.certificateInvalid
        case 66: throw Failure.httpForbidden
        case 72: throw Failure.hostCheckRequired
        case 71: throw Failure.gatewayRedirect
        case 70: throw Failure.transportError
        case 85, 73, 76, 77, 84: throw Failure.unsupportedGateway
        default: throw Failure.helperUnavailable
        }
    }
}

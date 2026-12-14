import Darwin
import Foundation
import LocalChannel
import VPNCore

enum TunnelEvent: Equatable, Sendable {
    case connected, recovering, disconnected
    case failed(Failure)

    init(code: UInt8) {
        switch code {
        case 66: self = .failed(.httpForbidden)
        case 73: self = .failed(.sessionRejected)
        case 74: self = .failed(.deviceNegotiation)
        case 65: self = .failed(.gatewayDenied)
        case 76: self = .failed(.loginExpired)
        case 80: self = .failed(.pulseNegotiation)
        case 72: self = .failed(.hostCheckRequired)
        case 85: self = .failed(.unsupportedGateway)
        case 71: self = .failed(.gatewayRedirect)
        case 77: self = .failed(.protocolMismatch)
        case 67: self = .connected
        case 68: self = .disconnected
        case 82: self = .recovering
        case 69: self = .failed(.certificateInvalid)
        case 78: self = .failed(.configurationFailed)
        case 84: self = .failed(.tunnelRejected)
        default: self = .failed(.transportError)
        }
    }
}

enum Tunnel {
    // Arguments are passed as data. No URL, session material or server text enters AppleScript.
    static let authorizationScript = """
        on run argv
            if (count of argv) is not 4 then error number 64
            set commandLine to "/usr/bin/env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin HOME=/var/root LC_ALL=C"
            repeat with a in argv
                set commandLine to commandLine & " " & quoted form of (contents of a)
            end repeat
            set commandLine to commandLine & " </dev/null >/dev/null 2>&1 &"
            do shell script commandLine with prompt "Che VPN 需要建立本次 VPN 通道，並設定路由和 DNS。" with administrator privileges
        end run
        """

    static func authorizationArguments(helper: URL, path: String) -> [String] {
        ["-e", authorizationScript, "--", helper.path, String(getuid()), String(getpid()), path]
    }

    static var helper: URL? {
        Bundle.main.executableURL?.resolvingSymlinksInPath()
            .deletingLastPathComponent().appendingPathComponent("che-vpn-tunnel")
    }

    private static func run(_ url: URL, _ arguments: [String], checkVersion: Bool = false) -> Bool {
        let process = Process()
        process.executableURL = url
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = checkVersion ? output.fileHandleForWriting : FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationReason == .exit, process.terminationStatus == 0 else { return false }
            if checkVersion {
                try output.fileHandleForWriting.close()
                return try output.fileHandleForReading.read(upToCount: 64) == Data("che-vpn/2\n".utf8)
            }
            return true
        } catch { return false }
    }

    static func check() -> Bool {
        guard let helper else { return false }
        return run(helper, ["--check"], checkVersion: true)
    }

    private static func connectHelper() throws -> Int32 {
        guard let helper else { throw Failure.helperUnavailable }
        var path = [CChar](repeating: 0, count: 108)
        let listener = cv_listen(&path, path.count)
        guard listener >= 0 else { throw Failure.helperUnavailable }
        defer { cv_dispose(listener, path) }
        let socketName = path.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        let args = authorizationArguments(helper: helper, path: socketName)
        guard run(URL(fileURLWithPath: "/usr/bin/osascript"), args) else { throw Failure.notAuthorized }
        let fd = cv_accept(listener, 0, helper.path, 15_000)
        guard fd >= 0 else { throw Failure.helperUnavailable }
        return fd
    }

    static func runSession(_ worker: Worker, grant: consuming Data) -> TunnelEvent {
        defer { grant.resetBytes(in: grant.startIndex..<grant.endIndex) }
        do {
            guard try !worker.shouldStop() else { return .disconnected }
            let fd = try connectHelper()
            defer { close(fd) }
            guard try !worker.shouldStop() else { return .disconnected }
            guard try worker.change(.connecting, phase: .tunnel) else { return .disconnected }
            let header = Data(("che-vpn/2/" + worker.entry.transport.rawValue).utf8)
            let origin = Data(worker.entry.origin.absoluteString.utf8)
            let path = Data(worker.entry.url.path(percentEncoded: true).utf8)
            guard header.withUnsafeBytes({ cv_send_frame(fd, $0.baseAddress, $0.count) }) == 0,
                origin.withUnsafeBytes({ cv_send_frame(fd, $0.baseAddress, $0.count) }) == 0,
                path.withUnsafeBytes({ cv_send_frame(fd, $0.baseAddress, $0.count) }) == 0,
                grant.withUnsafeBytes({ cv_send_frame(fd, $0.baseAddress, $0.count) }) == 0
            else { return .failed(.helperUnavailable) }
            grant.resetBytes(in: grant.startIndex..<grant.endIndex)
            return try monitor(fd, worker)
        } catch let problem as Failure { return .failed(problem) } catch { return .failed(.transportError) }
    }

    static func monitor(_ fd: Int32, _ worker: Worker) throws -> TunnelEvent {
        var deadline: ContinuousClock.Instant? = .now.advanced(by: .seconds(90))
        var stopping = false
        while true {
            if !stopping, try worker.shouldStop() {
                stopping = true
                deadline = .now.advanced(by: .seconds(30))
                var stop: UInt8 = 120
                _ = send(fd, &stop, 1, 0)
            }
            if let deadline, ContinuousClock.now >= deadline { return .failed(.timeout) }
            var item = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&item, 1, 500)
            if ready == 0 || (ready < 0 && errno == EINTR) { continue }
            var byte: UInt8 = 0
            guard ready > 0, recv(fd, &byte, 1, 0) == 1 else { return .failed(.transportError) }
            let event = TunnelEvent(code: byte)
            switch event {
            case .connected:
                if !stopping {
                    deadline = nil
                    try worker.change(.connected)
                }
            case .recovering:
                if !stopping {
                    deadline = .now.advanced(by: .seconds(330))
                    try worker.change(.reconnecting)
                }
            case .disconnected, .failed: return event
            }
        }
    }
}

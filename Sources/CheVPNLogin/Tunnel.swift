import Darwin
import Foundation
import LocalChannel
import NativePulse
import os
import VPNCore

enum TunnelEvent: Equatable, Sendable {
    case disconnected
    /// `established` has no default: every place that builds a failure says whether the session had connected.
    /// `endedBy` is set only with the failure `networkCleanup`: the code of the gateway's end of session that
    /// came before the network settings could not be restored.
    case failed(Failure, gatewayErrorType: UInt32? = nil, established: Bool, endedBy: Failure? = nil)
}

/// What a failed tunnel event becomes: what is stored, and what the failure dialog shows.
struct FailureReport: Equatable {
    let failure: Failure
    let gatewayErrorType: UInt32?
    let endedBy: Failure?
    let title: String
    let text: String
    let diagnostic: String
}

enum FailureAlert {
    /// The one place that turns a tunnel event into what is stored and what the dialog shows, so that the
    /// two cannot disagree. A session that was disconnected has no failure.
    static func report(_ event: TunnelEvent, transport: VPNProtocol) -> FailureReport? {
        guard case .failed(let failure, let errorType, let established, let endedBy) = event else { return nil }
        let kept = EndOfSession(failure, endedBy: endedBy, errorType: errorType)
        return FailureReport(
            failure: failure, gatewayErrorType: kept.errorType, endedBy: kept.endedBy, title: title(established),
            text: failure.explanation(endedBy: kept.endedBy, established: established),
            diagnostic: diagnostic(
                for: failure, errorType: kept.errorType, transport: transport, endedBy: kept.endedBy))
    }

    /// Records how the tunnel ended. Returns what the dialog shows, or nil when there is nothing to say.
    static func record(_ event: TunnelEvent, _ worker: Worker) -> FailureReport? {
        guard case .failed(_, _, let established, _) = event,
            let report = report(event, transport: worker.entry.transport)
        else {
            _ = try? worker.change(.disconnected)
            return nil
        }
        // A state file that cannot be written is no reason to say nothing.
        let reported = try? worker.fail(
            report.failure, gatewayErrorType: report.gatewayErrorType, endedBy: report.endedBy,
            established: established)
        return reported == false ? nil : report
    }

    static func diagnostic(
        for failure: Failure, errorType: UInt32?, transport: VPNProtocol, endedBy: Failure? = nil
    ) -> String {
        // The number is the gateway's: it follows the code of the ended session, which is `endedBy` when
        // the reported failure is the network clean-up that came after it.
        let number = errorType.map { " (\($0))" } ?? ""
        guard let endedBy else { return failure.rawValue + number + " · " + transport.rawValue }
        return failure.rawValue + " · " + endedBy.rawValue + number + " · " + transport.rawValue
    }

    /// A connection that had been there has ended, whatever the reason: "could not be completed" would be wrong.
    /// Before that there was nothing to end.
    static func title(_ established: Bool) -> String {
        established ? "Che VPN 連線已結束" : "Che VPN 無法完成連線"
    }
}

/// What a tunnel runs on: a session that carries the traffic, and that is resumed after its transport was lost.
protocol Carrier: Sendable {
    func carry(device: Int32, channel: Int32, plan: TunnelPlan) async throws
    /// `plan` is what the gateway gave last. It has to give the same again, but for the address of this computer
    /// and its own. What holds now is returned with the session.
    func resumed(matching plan: TunnelPlan) async throws -> (session: Self, plan: TunnelPlan)
    /// Tells the gateway that this Mac ends the session. It takes a moment at most, and cannot fail.
    func leave() async
}

extension PulseSession: Carrier {
    func carry(device: Int32, channel: Int32, plan: TunnelPlan) async throws {
        try await relay(device: device, channel: channel, plan: plan)
    }
    func resumed(matching plan: TunnelPlan) async throws -> (session: PulseSession, plan: TunnelPlan) {
        try await resume(matching: plan)
    }
    func leave() async { await leave(within: Self.farewell) }
}

enum Tunnel {
    /// The number a gateway gave when it ended a session, for the dialog and the stored state.
    static func gatewayErrorType(_ error: Error) -> UInt32? {
        if case .sessionEnded(let errorType)? = error as? PulseError { return errorType }
        return nil
    }

    /// `established` is true only for an error raised by the data transfer: the session had been connected.
    /// It has no default, so that a caller cannot leave it out by accident and get the wrong dialog title.
    static func failed(_ error: Error, established: Bool) -> TunnelEvent {
        .failed(failure(error), gatewayErrorType: gatewayErrorType(error), established: established)
    }

    /// What the tunnel reports once the data transfer has ended and the network settings were restored, or
    /// were not. `established` is whether the transfer had begun: the person can stop it right before.
    /// When the settings were not restored, that is the failure: the person has to act on it. The reason
    /// the gateway ended the session, if it did, is kept next to it and not lost.
    static func conclude(transferError: Error?, restored: Bool, established: Bool) -> TunnelEvent {
        guard restored else {
            guard let error = transferError, case .sessionEnded? = error as? PulseError else {
                return .failed(.networkCleanup, established: established)
            }
            return .failed(
                .networkCleanup, gatewayErrorType: gatewayErrorType(error), established: established,
                endedBy: failure(error))
        }
        guard let error = transferError, !(error is CancellationError) else { return .disconnected }
        return failed(error, established: established)
    }

    /// What the tunnel reports when a step before the data transfer fails: signing in, the plan request and
    /// the network set-up all come before the session is established, whatever the error is.
    static func abandon(setupError: Error) -> TunnelEvent {
        if setupError is CancellationError { return .disconnected }
        return failed(setupError, established: false)
    }

    static func failure(_ error: Error) -> Failure {
        if let reason = error as? Failure { return reason }
        guard let problem = error as? PulseError else { return .transportError }
        switch problem {
        case .denied: return .gatewayDenied
        case .additionalAuthentication: return .additionalAuthentication
        case .deviceCheck: return .hostCheckRequired
        case .invalidVersion: return .pulseNegotiation
        case .invalidEndpoint, .httpUpgrade: return .gatewayRedirect
        case .malformedFrame: return .protocolMismatch
        case .certificate: return .certificateInvalid
        case .timeout: return .timeout
        case .configuration: return .configurationFailed
        case .unsupported: return .unsupportedGateway
        case .loginRequired: return .loginExpired
        case .outsideScope: return .scopeUnavailable
        case .settingsChanged: return .settingsChanged
        case .cancelled: return .loginCancelled
        case .disconnected, .transport: return .transportError
        case .sessionEnded(let errorType):
            // 8: the session timed out. 6: another session of the same account replaced this one.
            // Every other value, and a frame whose text could not be read, is a plain end of session.
            switch errorType {
            case 8: return .sessionTimedOut
            case 6: return .sessionReplaced
            default: return .sessionEnded
            }
        }
    }

    /// `leaving` runs when the person wants it to end, and `late` when the time is over, before `action` is cancelled: that
    /// closes the connection.
    static func whileActive<T: Sendable>(
        _ worker: Worker, seconds: Int, leaving: @escaping @Sendable () async -> Void = {},
        late: @escaping @Sendable () async -> Void = {}, _ action: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        guard try !worker.shouldStop() else { throw CancellationError() }
        return try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await action() }
            group.addTask {
                let start = ContinuousClock.now
                while !Task.isCancelled {
                    try await Task.sleep(for: .milliseconds(350))
                    if try worker.shouldStop() {
                        await leaving()
                        throw CancellationError()
                    }
                    if seconds > 0 && start.duration(to: .now) >= .seconds(seconds) {
                        await late()
                        throw PulseError.timeout
                    }
                }
                throw CancellationError()
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else { throw CancellationError() }
            return result
        }
    }

    /// What keeps a connection from starting. Looked at before anything is asked or shown.
    static func obstacle(_ entry: Endpoint, installed: () -> Bool) -> Failure? {
        // A connection whose scope cannot be read has nothing to connect to, whatever else is wrong.
        // Not `try?`: it would give the same nil for a global connection.
        do { _ = try entry.reach() } catch { return .scopeUnavailable }
        return installed() ? nil : .helperUnavailable
    }

    static func begin(
        _ worker: Worker, open: @escaping @Sendable (Gateway) throws -> PulseSession
    ) async throws -> PulseSession {
        guard try worker.change(.connecting, phase: .eapStart) else { throw CancellationError() }
        return try await awaitingSignIn(worker, open: open)
    }

    /// A new session, up to where the gateway asks for the sign-in.
    static func awaitingSignIn(
        _ worker: Worker, open: @escaping @Sendable (Gateway) throws -> PulseSession
    ) async throws -> PulseSession {
        let gateway = try Gateway(
            origin: worker.entry.origin.absoluteString, path: worker.entry.url.path(percentEncoded: true))
        return try await whileActive(worker, seconds: 25) {
            let session = try open(gateway)
            do {
                _ = try await session.negotiate()
                try await session.startAuthentication()
                return session
            } catch {
                session.close()
                throw error
            }
        }
    }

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

    /// Whether the tunnel program is there and takes the settings this program gives. `patience` is in seconds.
    static func check(_ program: URL? = helper, patience: Double = 10) -> Bool {
        guard let program else { return false }
        let process = Process()
        process.executableURL = program
        process.arguments = ["--check"]
        process.standardInput = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output.fileHandleForWriting
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            try output.fileHandleForWriting.close()
        } catch { return false }
        // One end for both the answer and the end of the program, whatever the program does.
        let end = ContinuousClock.now.advanced(by: .seconds(patience))
        defer { if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
        let source = output.fileHandleForReading.fileDescriptor
        var answer = Data()
        while answer.count < 64 {
            let left = max(.zero, end - .now) / .milliseconds(1)
            var item = pollfd(fd: source, events: Int16(POLLIN), revents: 0)
            let ready = poll(&item, 1, Int32(left.rounded(.up)))
            if ready < 0 && errno == EINTR { continue }
            guard ready > 0 else { return false }
            var bytes = [UInt8](repeating: 0, count: 64)
            let count = read(source, &bytes, bytes.count)
            guard count >= 0 else { return false }
            if count == 0 { break }
            answer.append(contentsOf: bytes.prefix(count))
        }
        guard answer == Data((TunnelSettings.answer + "\n").utf8) else { return false }
        // Not `waitUntilExit`: see `PulseCheck.ended`.
        while process.isRunning {
            guard ContinuousClock.now < end else { return false }
            usleep(5000)
        }
        return exitStatus(process) == 0
    }

    private static func connectHelper() throws -> Int32 {
        guard let helper else { throw Failure.helperUnavailable }
        var path = [CChar](repeating: 0, count: 108)
        let listener = cv_listen(&path, path.count)
        guard listener >= 0 else { throw Failure.helperUnavailable }
        defer { cv_dispose(listener, path) }
        let socketName = path.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        let args = authorizationArguments(helper: helper, path: socketName)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = args
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { throw Failure.notAuthorized }
        return try acceptHelper(listener, owner: 0, program: helper.path) { exitStatus(process) }
    }

    /// Nil while the program runs. Asked again and again, and not `waitUntilExit`: see `PulseCheck.ended`.
    static func exitStatus(_ process: Process) -> Int32? {
        if process.isRunning { return nil }
        return process.terminationReason == .exit ? process.terminationStatus : -1
    }

    /// Waits for the tunnel program while the program that asks for the authorization may still be running. That one
    /// can end long after the tunnel program connected, and the tunnel program leaves when it is not answered.
    /// `ended` is the exit status of the program that asks, or nil while it runs. `patience` counts from the moment it
    /// was seen to have succeeded. The installation was checked before the sign-in, so a tunnel program that does not
    /// arrive is a timeout.
    static func acceptHelper(
        _ listener: Int32, owner: uid_t, program: String, patience: Duration = .seconds(15),
        record: (StartRecord) -> Void = StartRecord.write, ended: () -> Int32?
    ) throws -> Int32 {
        var last: ContinuousClock.Instant?
        while true {
            // Asked before the look at the listener, so that a program that connected before the end is still seen.
            let status = ended()
            var item = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
            if poll(&item, 1, 50) > 0 {
                let fd = cv_accept(listener, owner, program, 0)
                if fd >= 0 {
                    record(.accepted)
                    return fd
                }
                record(.notAccepted)
            }
            guard let status else { continue }
            guard status == 0 else { throw Failure.notAuthorized }
            let end = last ?? .now.advanced(by: patience)
            guard ContinuousClock.now < end else {
                record(.missing)
                throw Failure.timeout
            }
            last = end
        }
    }

    private static func configure(_ channel: Int32, plan: AppliedPlan) throws -> Int32 {
        var timeout = timeval(tv_sec: Int(NetworkControl.patience.components.seconds), tv_usec: 0)
        guard setsockopt(channel, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0
        else {
            throw Failure.helperUnavailable
        }
        let data = try JSONEncoder().encode(plan)
        guard data.withUnsafeBytes({ cv_send_frame(channel, $0.baseAddress, $0.count) }) == 0 else {
            throw Failure.configurationFailed
        }
        let device = cv_take_interface(channel)
        guard device >= 0 else { throw Failure.configurationFailed }
        return device
    }

    private static func shutdownLink(_ channel: Int32, device: Int32) -> Bool {
        close(device)
        return NetworkControl.finish(channel)
    }

    private static func transfer(
        _ worker: Worker, initial: some Carrier, plan: TunnelPlan, scope: [ClosedRange<UInt32>]?, device: Int32,
        channel: Int32, online: @escaping @Sendable () async throws -> Void, began: () -> Void
    ) async throws {
        let latest = OSAllocatedUnfairLock(initialState: initial)
        do {
            // A session and the settings it came with stay together: a resumed one can have another address.
            try await keep(
                (session: initial, plan: plan), channel: channel,
                change: { state in
                    let changed = try worker.change(state)
                    if changed && state == .connected { began() }
                    return changed
                },
                relay: { link in
                    try await whileActive(worker, seconds: 0, leaving: { await link.session.leave() }) {
                        try await link.session.carry(device: device, channel: channel, plan: link.plan)
                    }
                },
                pause: { delay in
                    try await whileActive(worker, seconds: 0) {
                        try await online()
                        try await Task.sleep(for: .seconds(delay))
                        // It can be gone again.
                        try await online()
                    }
                },
                resume: { link in
                    let next = try await attempt(worker, leaving: { await link.session.leave() }) {
                        try await link.session.resumed(matching: link.plan)
                    }
                    latest.withLock { $0 = next.session }
                    return next
                },
                restore: { link in NetworkControl.restore(channel, try link.plan.applied(to: scope)) })
        } catch {
            // A resumed session that is not used after all is still there. One whose connection is gone hears nothing.
            await latest.withLock { $0 }.leave()
            throw error
        }
    }

    /// Transfers until the session ends, and resumes it when only its transport was lost.
    /// While there is no transport, the routes and the DNS of the tunnel lead nowhere: they are withdrawn before the
    /// first attempt, so that the computer keeps its network, and the name of the gateway can be looked up. They come
    /// back when the session is resumed: `restore` asks for those of the resumed one, and says whether they are there.
    /// Three attempts for each loss. A transport that is lost again within two minutes goes on counting, so that
    /// one that keeps failing comes to an end: when nothing is sent, a loss is noticed only after about one minute.
    /// `pause` returns when it is time for the next attempt and the computer has a network. An attempt without one could
    /// only fail, so none is spent.
    static func keep<Link>(
        _ initial: Link,
        channel: Int32,
        now: () -> ContinuousClock.Instant = { .now },
        change: (VPNState) throws -> Bool,
        relay: (Link) async throws -> Void,
        pause: (Int) async throws -> Void,
        resume: (Link) async throws -> Link,
        restore: (Link) throws -> Bool
    ) async throws {
        var active = initial
        var attempts = 0
        while true {
            guard try change(.connected) else { throw CancellationError() }
            let start = now()
            do {
                try await relay(active)
                return
            } catch let error as PulseError where lostTransport(error) {
                if start.duration(to: now()) >= .seconds(120) { attempts = 0 }
                guard try change(.reconnecting) else { throw CancellationError() }
                guard NetworkControl.withdraw(channel) else { throw Failure.configurationFailed }
                var last = PulseError.transport
                while true {
                    guard attempts < 3 else { throw last }
                    try await pause([2, 5, 15][attempts])
                    attempts += 1
                    do {
                        active = try await resume(active)
                        break
                    } catch let failure as PulseError where lostTransport(failure) {
                        last = .transport
                    } catch PulseError.certificate {
                        // The sign-in page of a wireless network can answer in place of the gateway. Nothing was sent.
                        last = .certificate
                    }
                }
                guard try restore(active) else { throw Failure.configurationFailed }
            }
        }
    }

    /// One attempt to resume the session. One that meets a certificate that is not accepted takes as long as one that gets
    /// no answer, but for a second: the person can be signing in at the page of a wireless network, and the next attempt
    /// then finds the gateway.
    static func attempt<T: Sendable>(
        _ worker: Worker, seconds: Int = 25, leaving: @escaping @Sendable () async -> Void = {},
        _ resume: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await whileActive(worker, seconds: seconds, leaving: leaving) {
            let end = ContinuousClock.now + .seconds(seconds - 1)
            do { return try await resume() } catch PulseError.certificate {
                try await Task.sleep(until: end, clock: .continuous)
                throw PulseError.certificate
            }
        }
    }

    /// `timeout` is what the system reports when the other side stopped answering.
    private static func lostTransport(_ error: PulseError) -> Bool {
        error == .transport || error == .disconnected || error == .timeout
    }

    /// From the settings the gateway gave to the end of the session. `authorize` asks the person to allow the tunnel
    /// program and gives the channel to it.
    static func run(
        _ worker: Worker, session: some Carrier, plan: TunnelPlan,
        online: @escaping @Sendable () async throws -> Void = { try await NetworkPresence.wait() },
        authorize: () throws -> Int32
    ) async -> TunnelEvent {
        do {
            // Before the authorization: nobody is asked to allow a tunnel that would carry nothing.
            let scope = try worker.entry.reach()
            let applied = try plan.applied(to: scope)
            guard try worker.change(.connecting, phase: .systemApproval) else { throw CancellationError() }
            let channel = try authorize()
            defer { close(channel) }
            guard try worker.change(.connecting, phase: .tunnel) else { throw CancellationError() }
            let device = try configure(channel, plan: applied)
            var transferError: Error?
            var established = false
            do {
                try await transfer(
                    worker, initial: session, plan: plan, scope: scope, device: device, channel: channel,
                    online: online, began: { established = true })
            } catch { transferError = error }
            return conclude(
                transferError: transferError, restored: shutdownLink(channel, device: device),
                established: established)
        } catch { return abandon(setupError: error) }
    }

    /// Hands the sign-in to the session that waits for it. A gateway can close a session that waits for some minutes,
    /// and that shows only now: then `reopen` makes another one, once, which gets the same sign-in. Not when the gateway
    /// has answered it: what is lost after that is not the wait.
    static func signedIn(
        _ worker: Worker, session: PulseSession, grant: Data, reopen: () async throws -> PulseSession
    ) async throws -> PulseSession {
        func handOver(to session: PulseSession) async throws {
            try await whileActive(worker, seconds: 30) {
                try await session.finishAuthentication(browserGrant: grant)
            }
        }
        do {
            try await handOver(to: session)
            return session
        } catch let error as PulseError where lostTransport(error) {
            session.close()
            guard await !session.grantAnswered else { throw error }
            let fresh = try await reopen()
            do { try await handOver(to: fresh) } catch {
                fresh.close()
                throw error
            }
            return fresh
        }
    }

    static func runSession(
        _ worker: Worker, session waiting: PulseSession, grant: Data, patience: Int = 30, reopen: () async throws -> PulseSession
    ) async -> TunnelEvent {
        defer { waiting.close() }
        do {
            let session = try await signedIn(worker, session: waiting, grant: grant, reopen: reopen)
            defer { session.close() }
            let event = await signedIn(worker, session: session, patience: patience)
            // Whatever it ended with: when the connection is still there, the gateway hears that nobody uses the session.
            await session.leave()
            return event
        } catch { return abandon(setupError: error) }
    }

    /// From the sign-in the gateway took to the end.
    private static func signedIn(_ worker: Worker, session: PulseSession, patience: Int) async -> TunnelEvent {
        do {
            guard try worker.change(.connecting, phase: .tunnelSetup) else { throw CancellationError() }
            let leave: @Sendable () async -> Void = { await session.leave() }
            let plan = try await whileActive(worker, seconds: patience, leaving: leave, late: leave) {
                try await session.receivePlan()
            }
            return await run(worker, session: session, plan: plan, authorize: connectHelper)
        } catch { return abandon(setupError: error) }
    }
}

import Darwin
import Foundation
import LocalChannel
import OSLog

/// What the tunnel program and the sign-in program that asks for it write to the log of the system, so that a tunnel
/// program that did not come can be told from one that refused and from one that left too early.
/// Fixed sentences and nothing else: there is no place for an address, an account or a path.
package enum StartRecord: String, CaseIterable, Sendable {
    case started = "tunnel program: started"
    case unprepared = "tunnel program: ended, it could not turn off core files"
    case refused = "tunnel program: refused a request"
    case connected = "tunnel program: took a connection"
    case ended = "tunnel program: ended a connection"
    case serviceBusy = "sign-in program: the tunnel program serves another connection"
    case serviceSilent = "sign-in program: the tunnel program did not take the request"
    case accepted = "sign-in program: the tunnel program took the request"

    package static let subsystem = "org.psychquant.che-vpn"

    package static func write(_ record: Self) {
        Logger(subsystem: subsystem, category: "start").notice("\(record.rawValue, privacy: .public)")
    }
}

/// The tunnel program as the background service that the system runs as root when it is asked for. For one connection
/// it serves the sign-in program that asked, over the channel it was given, until that one has ended.
///
/// It starts no other copy of itself. The system checks the signature when it starts the service; a program that the
/// service started by its path could be another one by then, because the person's account can write there.
package final class TunnelProgram: NSObject, NSXPCListenerDelegate, TunnelServing, @unchecked Sendable {
    /// The name under which the system knows the service. The description in the application has the same.
    package static let service = "org.psychquant.che-vpn.service"

    private let own: String
    private let owner: UInt32
    private let idle: TimeInterval
    private let serve: @Sendable (Int32) -> Void
    private let record: @Sendable (StartRecord) -> Void
    private let leave: @Sendable () -> Void
    private let lock = NSLock()
    /// How often it had something to do, and how many connections are there.
    private var turns = 0, connections = 0

    /// `own` is the place of this program, and `owner` the account that installed it there: nobody else is
    /// served. After `idle` seconds without a connection it ends. The system does not start one again at once that ended
    /// within ten seconds.
    init(
        own: String, owner: UInt32, idle: TimeInterval = 20,
        serve: @escaping @Sendable (Int32) -> Void = { channel in
            defer { close(channel) }
            _ = NetworkControl.serve(channel)
        },
        record: @escaping @Sendable (StartRecord) -> Void = StartRecord.write,
        leave: @escaping @Sendable () -> Void = { exit(0) }
    ) {
        self.own = own
        self.owner = owner
        self.idle = idle
        self.serve = serve
        self.record = record
        self.leave = leave
    }

    /// Serves until there is nothing to do. Returns the exit status when it cannot.
    package static func serve(asRoot: Bool, prepare: () -> Bool) -> Int32 {
        guard asRoot else { return 64 }
        StartRecord.write(.started)
        guard prepare() else {
            StartRecord.write(.unprepared)
            return 1
        }
        var info = stat()
        guard let rule = CodeRule.sibling(CodeRule.login), let own = ownPath(), stat(own, &info) == 0 else { return 1 }
        let program = TunnelProgram(own: own, owner: info.st_uid)
        let listener = NSXPCListener(machServiceName: service)
        program.listen(on: listener, rule: rule)
        program.waitForWork()
        withExtendedLifetime((program, listener)) { dispatchMain() }
    }

    /// Not from the bundle: the application names the sign-in program as its own.
    static func ownPath() -> String? {
        var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(getpid(), &path, UInt32(path.count)) > 0 else { return nil }
        return realPath(String(decoding: path.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self))
    }

    /// One way to write the place of a program, so that both sides can compare it.
    package static func realPath(_ path: String) -> String? {
        guard let real = realpath(path, nil) else { return nil }
        defer { free(real) }
        return String(cString: real)
    }

    /// The system refuses every program that does not meet the rule, before anything of it is read.
    func listen(on listener: NSXPCListener, rule: String) {
        listener.setConnectionCodeSigningRequirement(rule)
        listener.delegate = self
        listener.resume()
    }

    package func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: TunnelServing.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    package func connect(over channel: FileHandle, helper: String, reply: @escaping @Sendable (Int) -> Void) {
        guard let connection = NSXPCConnection.current() else { return reply(TunnelAnswer.refused.rawValue) }
        // A copy of its own: the one of the request is closed with it.
        let copy = fcntl(channel.fileDescriptor, F_DUPFD_CLOEXEC, 0)
        reply(take(copy, helper: helper, uid: connection.effectiveUserIdentifier).rawValue)
    }

    package func isBusy(reply: @escaping @Sendable (Bool) -> Void) {
        waitForWork()
        reply(lock.withLock { connections > 0 })
    }

    /// The connection is served after the answer, on a thread of its own. The channel is closed in any case.
    func take(_ channel: Int32, helper: String, uid: UInt32) -> TunnelAnswer {
        let (allowed, others) = lock.withLock {
            let allowed = channel >= 0 && helper == own && uid == owner && uid > 0
            if allowed { connections += 1 }
            return (allowed, connections > 0)
        }
        guard allowed else {
            if channel >= 0 { close(channel) }
            record(.refused)
            waitForWork()
            return others ? .busy : .refused
        }
        record(.connected)
        Thread { [self] in
            serve(channel)
            record(.ended)
            finished()
        }.start()
        return .taken
    }

    private func finished() {
        lock.withLock { connections -= 1 }
        waitForWork()
    }

    /// Ends the program after a while, unless there is a connection by then or it had something to do since.
    func waitForWork() {
        let seen = lock.withLock {
            turns += 1
            return turns
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + idle) { [weak self] in
            guard let self else { return }
            // Under the lock: a request that comes now is not taken by a program that is about to end.
            lock.withLock { if self.turns == seen && self.connections == 0 { self.leave() } }
        }
    }
}

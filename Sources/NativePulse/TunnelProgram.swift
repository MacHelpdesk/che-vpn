import Foundation
import OSLog

/// What the tunnel program and the sign-in program that waits for it write to the log of the system, so that a tunnel
/// program that did not arrive can be told from one that ended by itself and from one that left too early.
/// Fixed sentences and nothing else: there is no place for an address, an account or a path.
package enum StartRecord: String, CaseIterable, Sendable {
    case started = "tunnel program: started"
    case refused = "tunnel program: ended, not started in the way the authorization starts it"
    case unprepared = "tunnel program: ended, it could not turn off core files"
    case notConnected = "tunnel program: ended, it did not reach the sign-in program"
    case connected = "tunnel program: connected to the sign-in program"
    case ended = "tunnel program: ended after it was connected"
    case accepted = "sign-in program: accepted the tunnel program"
    case notAccepted = "sign-in program: a program connected and was not accepted, or had left"
    case missing = "sign-in program: no tunnel program arrived in time"

    package static let subsystem = "org.psychquant.che-vpn"

    package static func write(_ record: Self) {
        Logger(subsystem: subsystem, category: "start").notice("\(record.rawValue, privacy: .public)")
    }
}

/// What the tunnel program does when it is started for a connection.
package enum TunnelProgram {
    /// `arguments` are those after its own name: the user, the process and the socket of the sign-in program. Returns
    /// the exit status.
    package static func run(
        _ arguments: [String], asRoot: Bool, prepare: () -> Bool, dial: (String, UInt32, Int32) -> Int32,
        serve: (Int32) -> Int32, record: (StartRecord) -> Void = StartRecord.write
    ) -> Int32 {
        record(.started)
        guard arguments.count == 3, asRoot, let uid = UInt32(arguments[0]), uid > 0, let pid = Int32(arguments[1]),
            pid > 0
        else {
            record(.refused)
            return 64
        }
        guard prepare() else {
            record(.unprepared)
            return 1
        }
        let channel = dial(arguments[2], uid, pid)
        guard channel >= 0 else {
            record(.notConnected)
            return 1
        }
        record(.connected)
        let status = serve(channel)
        record(.ended)
        return status
    }
}

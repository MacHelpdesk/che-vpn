import CryptoKit
import Foundation

package enum VPNState: String, Codable, Sendable {
    case disconnected, connecting, connected, reconnecting, disconnecting, failed, unknown
    case authenticationRequired = "authentication_required"
}

enum Intent: String, Sendable {
    case connect, reconnect, disconnect
}

enum Decision: Equatable {
    case start, stop, unchanged, inProgress, checkLogin, busy, unsafe, retryRequired
}

struct Profile: Sendable {
    let localKey: String
    let state: VPNState

    var id: String { Self.id(for: localKey) }

    func decide(_ intent: Intent, others: [Profile]) -> Decision {
        if state == .unknown { return .unsafe }
        if state == .disconnecting { return .inProgress }
        if intent == .disconnect {
            return state == .disconnected || state == .failed ? .unchanged : .stop
        }
        switch state {
        case .authenticationRequired: return .checkLogin
        case .connecting, .reconnecting, .disconnecting: return .inProgress
        case .connected: return .unchanged
        case .failed, .disconnected:
            if state == .failed && intent != .reconnect { return .retryRequired }
            guard others.allSatisfy({ $0.state == .disconnected || $0.state == .failed }) else {
                return .busy
            }
            return .start
        case .unknown: return .unsafe
        }
    }

    static func id(for localKey: String) -> String {
        let digest = SHA256.hash(data: Data(localKey.utf8))
        return "vpn_" + digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}

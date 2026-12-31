import Foundation
import LocalChannel
import NativePulse
import ServiceManagement
import VPNCore
import os

/// The tunnel program as a background service, as the sign-in program sees it.
struct TunnelService: Sendable {
    enum State: Equatable, Sendable {
        case allowed
        /// Never allowed on this Mac, or switched off in the settings of the system. The system does not say which.
        case needsPermission
        /// Not registered, or it cannot be.
        case missing
    }

    /// Without the signature of a developer nobody could be told apart, so nothing is registered.
    var isSigned: Bool
    var state: @Sendable () -> State
    var register: @Sendable () -> Void
    /// Whether it was done.
    var unregister: @Sendable () -> Bool
    /// Asks the tunnel program at this path to serve the channel. Nil without an answer.
    var start: @Sendable (_ channel: FileHandle, _ helper: String) -> TunnelAnswer?
    /// Whether it serves a connection now. Not when there is no answer.
    var isBusy: @Sendable () -> Bool
    var openSettings: @Sendable () -> Void
    /// Between two looks at a service that was just registered again.
    var pause: @Sendable () -> Void = { usleep(200_000) }

    /// Whether another account of this Mac is connected: this one has a single connection, and it is not there yet or any
    /// more. Asked again for a moment, because the service needs one to clean up after a connection that has just ended.
    func isInUse(record: (StartRecord) -> Void = StartRecord.write) -> Bool {
        for _ in 0..<5 {
            guard isBusy() else { return false }
            pause()
        }
        record(.serviceBusy)
        return true
    }

    /// Registers the service. Before each connection: the system starts the one of the version that did this last.
    func prepare() -> State {
        guard isSigned else { return .missing }
        register()
        return state()
    }

    /// Has the tunnel program serve this connection, and returns the channel to it. A service whose program was deleted, or
    /// that is of another version, does not do it: registered again, it is the one of this version, and needs no new
    /// permission. So that is tried, once.
    func launch(helper: String, record: (StartRecord) -> Void = StartRecord.write) throws(Failure) -> Int32 {
        /// Nil when it does not take it. One that serves another account is left alone: that connection would end.
        /// A channel for each time, so that an answer that comes too late has nothing to do with the next one.
        func asked() throws(Failure) -> Int32? {
            var ends: [Int32] = [-1, -1]
            guard cv_pair(&ends) == 0 else { throw .helperUnavailable }
            let theirs = FileHandle(fileDescriptor: ends[1], closeOnDealloc: true)
            let answer = start(theirs, helper)
            // Kept open here, the end of the tunnel program would not be noticed.
            try? theirs.close()
            if answer != .taken { close(ends[0]) }
            switch answer {
            case .taken:
                record(.accepted)
                return ends[0]
            case .busy:
                record(.serviceBusy)
                throw .timeout
            case .refused, nil:
                record(.serviceSilent)
                return nil
            }
        }
        if let channel = try asked() { return channel }
        guard state() != .needsPermission else { throw .notAuthorized }
        _ = unregister()
        // The system can refuse to take it while it still removes the old one.
        for _ in 0..<25 {
            guard prepare() == .missing else { break }
            pause()
        }
        guard state() != .needsPermission else { throw .notAuthorized }
        if let channel = try asked() { return channel }
        throw state() == .needsPermission ? .notAuthorized : .timeout
    }

    private static let place = "「系統設定 → 一般 → 登入項目與延伸功能」"

    /// What `che-vpn service` says. Nil when the arguments are none it knows, or when it could not be done.
    func answer(_ arguments: [String]) -> String? {
        switch arguments {
        case []:
            switch state() {
            case .allowed: "已允許。建立通道時不再詢問管理者密碼。要收回，請在\(Self.place)關掉 Che VPN。"
            case .needsPermission: "還沒有允許，或已經關掉。下次連線時會說明怎麼允許；也可以現在就在\(Self.place)打開 Che VPN。"
            case .missing: "沒有登記。下次連線時會自動登記。"
            }
        case ["off"]:
            {
                // The connection of another account would end with the service.
                if isInUse() { return nil }
                guard unregister() || state() == .missing else { return nil }
                return "已取消登記。下次連線時會再登記，而且不會重新詢問；要收回允許，請在\(Self.place)關掉 Che VPN。"
            }()
        default: nil
        }
    }

    static let system: TunnelService = {
        // Made for each use: it is not said to be safe to share.
        @Sendable func service() -> SMAppService { .daemon(plistName: TunnelProgram.service + ".plist") }
        let rule = CodeRule.sibling(CodeRule.tunnel)
        return TunnelService(
            isSigned: rule != nil,
            state: {
                switch service().status {
                case .enabled: .allowed
                case .requiresApproval: .needsPermission
                default: .missing
                }
            },
            // It fails as long as the person has not allowed it. The state says so.
            register: { try? service().register() },
            unregister: { (try? service().unregister()) != nil },
            start: { channel, helper in
                // One whose program is gone never answers.
                rule.flatMap { rule in
                    ask(rule: rule, seconds: 10) { service, reply in
                        service.connect(over: channel, helper: helper) { reply(TunnelAnswer(rawValue: $0)) }
                    }
                } ?? nil
            },
            isBusy: { rule.flatMap { rule in ask(rule: rule, seconds: 2) { $0.isBusy(reply: $1) } } ?? false },
            openSettings: { SMAppService.openSystemSettingsLoginItems() })
    }()

    /// Waits for the answer. Nil without one.
    private static func ask<Answer: Sendable>(
        rule: String, seconds: Int, _ request: (TunnelServing, @escaping @Sendable (Answer) -> Void) -> Void
    ) -> Answer? {
        let connection = NSXPCConnection(machServiceName: TunnelProgram.service, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: TunnelServing.self)
        connection.setCodeSigningRequirement(rule)
        connection.resume()
        defer { connection.invalidate() }
        let done = DispatchSemaphore(value: 0)
        let answer = OSAllocatedUnfairLock<Answer?>(initialState: nil)
        guard let service = connection.remoteObjectProxyWithErrorHandler({ _ in done.signal() }) as? TunnelServing
        else { return nil }
        request(service) { value in
            answer.withLock { $0 = value }
            done.signal()
        }
        _ = done.wait(timeout: .now() + .seconds(seconds))
        return answer.withLock { $0 }
    }
}

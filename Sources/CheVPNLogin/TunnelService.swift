import Foundation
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

    var state: @Sendable () -> State
    var register: @Sendable () -> Void
    var unregister: @Sendable () -> Void
    /// Asks the tunnel program at this path to come to the socket. False without an answer as well.
    var start: @Sendable (_ socket: String, _ helper: String) -> Bool
    var openSettings: @Sendable () -> Void
    /// Between two looks at a service that was just registered again.
    var pause: @Sendable () -> Void = { usleep(200_000) }

    /// Registers the service. Before each connection: the system starts the one of the version that did this last.
    func prepare() -> State {
        register()
        return state()
    }

    /// Has the tunnel program come to the socket. A service whose program was deleted, or that is of another version, does not do
    /// it: registered again, it is the one of this version, and needs no new permission. So that is tried, once.
    func launch(
        socket: String, helper: String, record: (StartRecord) -> Void = StartRecord.write
    ) throws(Failure) {
        if start(socket, helper) { return }
        record(.serviceSilent)
        guard state() != .needsPermission else { throw .notAuthorized }
        unregister()
        // The system can refuse to take it while it still removes the old one.
        for _ in 0..<25 {
            guard prepare() == .missing else { break }
            pause()
        }
        guard state() != .needsPermission else { throw .notAuthorized }
        if start(socket, helper) { return }
        record(.serviceSilent)
        throw state() == .needsPermission ? .notAuthorized : .timeout
    }

    private static let place = "「系統設定 → 一般 → 登入項目與延伸功能」"

    /// What `che-vpn service` says. Nil when the arguments are none it knows.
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
                unregister()
                return "已取消登記。下次連線時會再登記，而且不會重新詢問；要收回允許，請在\(Self.place)關掉 Che VPN。"
            }()
        default: nil
        }
    }

    static let system: TunnelService = {
        // Made for each use: it is not said to be safe to share.
        @Sendable func service() -> SMAppService { .daemon(plistName: TunnelProgram.service + ".plist") }
        // Without it nobody could be told apart, so nothing is registered.
        let rule = CodeRule.sibling(CodeRule.tunnel)
        return TunnelService(
            state: {
                guard rule != nil else { return .missing }
                return switch service().status {
                case .enabled: .allowed
                case .requiresApproval: .needsPermission
                default: .missing
                }
            },
            // It fails as long as the person has not allowed it. The state says so.
            register: { if rule != nil { try? service().register() } },
            unregister: { if rule != nil { try? service().unregister() } },
            start: { socket, helper in rule.map { ask(socket, helper, rule: $0) } ?? false },
            openSettings: { SMAppService.openSystemSettingsLoginItems() })
    }()

    /// Not on the main thread: it waits for the answer.
    private static func ask(_ socket: String, _ helper: String, rule: String) -> Bool {
        let connection = NSXPCConnection(machServiceName: TunnelProgram.service, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: TunnelServing.self)
        connection.setCodeSigningRequirement(rule)
        connection.resume()
        defer { connection.invalidate() }
        let done = DispatchSemaphore(value: 0)
        let started = OSAllocatedUnfairLock(initialState: false)
        guard let service = connection.remoteObjectProxyWithErrorHandler({ _ in done.signal() }) as? TunnelServing
        else { return false }
        service.connect(to: socket, helper: helper) { answer in
            started.withLock { $0 = answer }
            done.signal()
        }
        // One whose program is gone never answers.
        _ = done.wait(timeout: .now() + 10)
        return started.withLock { $0 }
    }
}

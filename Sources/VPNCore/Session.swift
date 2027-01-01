import Foundation

package enum Failure: String, Error, Codable, Sendable {
    case workerStopped, launchFailed, notAuthorized, signInFailed, timeout, transportError
    case httpForbidden, sessionRejected, deviceNegotiation, additionalAuthentication, networkCleanup
    case gatewayDenied, loginExpired, pulseNegotiation, hostCheckRequired, unsupportedGateway, gatewayRedirect,
        protocolMismatch
    case tunnelRejected, configurationFailed, certificateInvalid, helperUnavailable, loginCancelled
    /// The gateway ended the session: while data was being transferred, while the session was being resumed,
    /// or during the first tunnel setup after a successful sign-in.
    case sessionTimedOut, sessionReplaced, sessionEnded
    /// None of the addresses the person limited the connection to is given by the gateway, or the scope cannot be read.
    case scopeUnavailable
    /// The gateway took the session back after a lost transport, but gave other routes, DNS or other settings than
    /// before.
    case settingsChanged
    /// The server of an outward connection did not answer the first handshake.
    case noHandshake
    /// What is kept of the server of an outward connection is missing, or is not what this version writes.
    case outwardUnreadable
    /// The keychain does not give the private key of this Mac.
    case keyUnavailable
    /// A code the state file holds that this version does not know: another version of Che VPN wrote it
    /// (a newer one while this process was still running, or the one installed before a downgrade).
    /// It is how such a code is reported, not what is stored: `Session.failureCode` keeps the text. Only a file that
    /// would be too large gets it in place of the text.
    case unrecognized
}

package enum Phase: String, Codable, Sendable {
    case idle, consent, tunnel, online, recovering, stopping, unknown
    case checkingPulse = "checking_pulse"
    case openingLogin = "opening_login"
    case webLogin = "web_login"
    case eapStart = "eap_start"
    case eapConfirm = "eap_confirm"
    case tunnelSetup = "tunnel_setup"
    case systemApproval = "system_approval"
}

enum NextAction: String, Codable, Sendable {
    case wait, none, retry
    case choosePreference = "choose_preference"
    case finishLogin = "finish_login"
    case approveNetwork = "approve_network"
    case checkCompatibility = "check_compatibility"
    case checkCertificate = "check_certificate"
    case checkInstallation = "check_installation"
    case checkNetwork = "check_network"
    case checkPolicy = "check_policy"
    case review = "review_failure"

    static func forStatus(_ state: VPNState, phase: Phase, failure: Failure?) -> Self {
        if state == .failed {
            switch failure {
            case .pulseNegotiation, .unsupportedGateway, .protocolMismatch, .deviceNegotiation:
                return .checkCompatibility
            case .certificateInvalid: return .checkCertificate
            case .hostCheckRequired, .httpForbidden, .gatewayDenied, .additionalAuthentication:
                return .checkPolicy
            case .helperUnavailable, .launchFailed: return .checkInstallation
            case .transportError, .workerStopped, .noHandshake: return .checkNetwork
            case .timeout, .loginExpired, .loginCancelled, .sessionTimedOut, .sessionEnded, .settingsChanged:
                return .retry
            default: return .review
            }
        }
        if state == .connected || state == .disconnected { return .none }
        if phase == .consent { return .choosePreference }
        if phase == .webLogin { return .finishLogin }
        if phase == .systemApproval { return .approveNetwork }
        return state == .unknown ? .review : .wait
    }
}

enum Direction: String, Codable, Sendable { case outward }

struct Status: Codable, Sendable {
    let id: String
    let slot: Int
    let state: VPNState
    let failure: Failure?
    let phase: Phase
    let transport: VPNProtocol
    let nextAction: NextAction
    /// The number the gateway gave when it ended the session. Absent when none was read.
    var gatewayErrorType: UInt32? = nil
    /// The ended-session code of a session the gateway ended before its network clean-up failed.
    var endedBy: Failure? = nil
    /// The name the person gave the connection. Absent when it has none.
    var name: String? = nil
    /// How many borrows the session in use has. Absent when it has none. Never which ones.
    var borrows: Int? = nil
    /// Whether the return of the last borrow disconnects. Present together with `borrows`.
    var closesOnReturn: Bool? = nil
    /// Whether only addresses the person chose go through the VPN. Absent for a global connection. Never which ones.
    var scope: ScopeState? = nil
    /// Whether the window may send the login by itself. Absent when not. Never on which sites.
    var autoLogin: AutoLoginState? = nil
    /// Where the connection leads. Absent for one into an institution.
    var direction: Direction? = nil

    /// Whether the connection had been there. The phase of a failure is the last one before it. An older record without
    /// a phase says nothing about it: then the text stays the one of an ended connection.
    var established: Bool {
        switch phase {
        case .online, .recovering, .stopping, .unknown, .idle: true
        case .consent, .tunnel, .checkingPulse, .openingLogin, .webLogin, .eapStart, .eapConfirm, .tunnelSetup,
            .systemApproval:
            false
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id, slot, state, failure, phase, transport, name, borrows, scope, direction
        case closesOnReturn = "closes_on_return"
        case autoLogin = "auto_login"
        case endedBy = "ended_by"
        case nextAction = "next_action"
        case gatewayErrorType = "gateway_error_type"
    }
}

struct Receipt {
    let decision: Decision
    let launch: UUID?
    let status: Status
    /// The borrow that was recorded. Nil when none was asked for, or when there is no session in use to borrow.
    var borrow: String? = nil
}

/// The borrows of one session. They are a part of the session, so a new session starts without them. A version that
/// does not know them drops them as a whole when it writes the file: then nothing says any more that the session was
/// opened to be borrowed, and it stays up.
struct Loan: Codable, Sendable, Equatable {
    static let limit = 64
    /// The session was opened to be borrowed, and the person has not asked for it since.
    var opened: Bool
    /// The borrows that were not returned.
    var ids: [String]

    init(opened: Bool, ids: [String] = []) {
        self.opened = opened
        self.ids = ids
    }

    private enum CodingKeys: String, CodingKey { case opened, ids }

    /// Never throws: borrows that cannot be read must not make every connection unreadable. They count as none, and
    /// the session as the person's.
    init(from decoder: any Decoder) throws {
        self.init(opened: false)
        guard let values = try? decoder.container(keyedBy: CodingKeys.self),
            let opened = try? values.decode(Bool.self, forKey: .opened),
            let ids = try? values.decode([String].self, forKey: .ids),
            // Without a borrow nothing shows that the session was opened to be borrowed.
            (1...Self.limit).contains(ids.count), Set(ids).count == ids.count, ids.allSatisfy(Self.isIdentifier)
        else { return }
        self.init(opened: opened, ids: ids)
    }

    /// Nil when no borrow is left.
    func without(_ borrow: String) -> Loan? {
        let left = ids.filter { $0 != borrow }
        return left.isEmpty ? nil : Loan(opened: opened, ids: left)
    }

    static func isIdentifier(_ text: String) -> Bool { text.wholeMatch(of: /bor_[a-f0-9]{16}/) != nil }

    static func identifier() -> String { "bor_" + String(format: "%016llx", UInt64.random(in: .min ... .max)) }
}

struct Session: Codable, Sendable {
    let id: String
    let run: UUID
    let created: Date
    var attached = false
    /// The state, the phase and the protocol are kept as the state file holds them, for the same reason as the failure
    /// code below. A value this version does not know is read as `unknown`, and an unknown protocol as none.
    var stateCode: String
    var state: VPNState {
        get { VPNState(rawValue: stateCode) ?? .unknown }
        set { stateCode = newValue.rawValue }
    }
    /// The failure code exactly as the state file holds it, also when this version does not know it.
    /// Keeping the text means that writing the file back never replaces a code another version recorded.
    var failureCode: String?
    /// The stored code as this version understands it: `unrecognized` for a code it does not know. A code
    /// this version does not know must not make the whole state file unreadable, because after an upgrade
    /// an older process keeps running and shares the file with the newer one.
    /// `unrecognized` is only ever reported: setting it changes nothing, so that a failure that was read and is given
    /// back never replaces the code that another version recorded.
    var failure: Failure? {
        get { failureCode.map { Failure(rawValue: $0) ?? .unrecognized } }
        set { if newValue != .unrecognized { failureCode = newValue?.rawValue } }
    }
    // Legacy sessions lacked phase information. Never guess the stage of a previous failure.
    var phaseCode: String?
    var phase: Phase? {
        get { phaseCode.map { Phase(rawValue: $0) ?? .unknown } }
        set { phaseCode = newValue?.rawValue }
    }
    var transportCode: String?
    var transport: VPNProtocol? {
        get { transportCode.flatMap(VPNProtocol.init) }
        set { transportCode = newValue?.rawValue }
    }
    /// The number the gateway gave when it ended this session. Never the text it sent with it.
    var gatewayErrorType: UInt32?
    /// With the failure `networkCleanup`: the code of the gateway's end of session that came before the
    /// clean-up failed, as text, like `failureCode`. Absent in every other case.
    var endedCode: String?
    /// Who still needs this session. Absent when nobody borrowed it.
    var loan: Loan?
    /// Whether the person asked for this session, in a terminal. Absent when an AI tool or another program did.
    var byPerson: Bool?
    /// The stored code when it is one of the three ended-session codes; nothing else is reported.
    var endedBy: Failure? {
        guard let code = endedCode.flatMap(Failure.init(rawValue:)), Store.endedSession(code) else { return nil }
        return code
    }

    /// The memberwise initializer, written out so that callers keep passing a `Failure` and not its text.
    init(
        id: String, run: UUID, created: Date, attached: Bool = false, state: VPNState = .connecting,
        failure: Failure? = nil, phase: Phase? = nil, transport: VPNProtocol? = nil,
        gatewayErrorType: UInt32? = nil
    ) {
        self.id = id
        self.run = run
        self.created = created
        self.attached = attached
        self.stateCode = state.rawValue
        self.failureCode = failure == .unrecognized ? nil : failure?.rawValue
        self.phaseCode = phase?.rawValue
        self.transportCode = transport?.rawValue
        self.gatewayErrorType = gatewayErrorType
    }

    /// `failureCode` is stored under the key `failure`: the file format is unchanged.
    private enum CodingKeys: String, CodingKey {
        case id, run, created, attached, gatewayErrorType, loan, byPerson
        case stateCode = "state"
        case phaseCode = "phase"
        case transportCode = "transport"
        case failureCode = "failure"
        case endedCode = "endedBy"
    }
}

extension Store {
    private var workerFile: URL { directory.appendingPathComponent("worker.lock") }

    private func workerRunning() throws -> Bool { try Lease.isHeld(workerFile) }

    /// Whether the code is one of the three that say the gateway ended the session.
    static func endedSession(_ failure: Failure?) -> Bool {
        failure == .sessionTimedOut || failure == .sessionReplaced || failure == .sessionEnded
    }

    /// The states in which a session can be borrowed, and in which a return can end it.
    static func inUse(_ state: VPNState) -> Bool {
        switch state {
        case .connecting, .authenticationRequired, .connected, .reconnecting: true
        case .disconnected, .disconnecting, .failed, .unknown: false
        }
    }

    /// Whether any connection is there, or on its way in either direction.
    func hasConnection() throws -> Bool {
        try snapshot(read()).contains { $0.state != .disconnected && $0.state != .failed }
    }

    func snapshot(_ value: Registry, now: Date = Date()) throws -> [Status] {
        var session = value.session
        if let active = session, active.state != .failed && active.state != .disconnected {
            // Never infer a live VPN from a stale file, even after a crash or reboot.
            let timedOut = !(0..<30).contains(now.timeIntervalSince(active.created))
            if active.attached || timedOut, try !workerRunning() {
                session?.state = .failed
                session?.failure = .workerStopped
            }
        }
        return value.endpoints.enumerated().map { offset, entry in
            let current = session?.id == entry.id ? session : nil
            let state = current?.state ?? .disconnected
            let phase = current?.phase ?? (state == .disconnected ? .idle : .unknown)
            let failed = state == .failed
            let loan = Self.inUse(state) ? current?.loan.flatMap { $0.ids.isEmpty ? nil : $0 } : nil
            let endedBy = failed && current?.failure == .networkCleanup ? current?.endedBy : nil
            return Status(
                id: entry.id, slot: offset + 1, state: state,
                failure: current?.failure, phase: phase, transport: current?.transport ?? entry.transport,
                nextAction: .forStatus(state, phase: phase, failure: current?.failure),
                gatewayErrorType: failed && (Self.endedSession(current?.failure) || endedBy != nil)
                    ? current?.gatewayErrorType : nil,
                endedBy: endedBy, name: ProfileName.shown(entry.name),
                borrows: loan?.ids.count, closesOnReturn: loan?.opened,
                scope: entry.scope?.state, autoLogin: entry.autoLoginState(during: Self.inUse(state) ? current?.run : nil),
                direction: entry.leadsOutward ? .outward : nil)
        }
    }

    func pendingEndpoint(_ run: UUID, phase: Phase) throws -> Endpoint? {
        let registry = try read()
        guard let active = registry.session, active.run == run, !active.attached, active.state == .connecting,
            active.phase == phase
        else { return nil }
        return registry.endpoints.first { $0.id == active.id && active.transport == $0.transport }
    }

    /// Ends a start whose scope, or whose server, cannot be read. Nothing is asked of the gateway or of the person for it. Returns the
    /// status as this write left it: read later, it could be about another start, or the connection could be gone.
    /// Nil when this start was not ended here.
    func refuseUnreadable(_ run: UUID) throws -> Status? {
        try amend { value in
            guard let current = value.session, current.run == run, !current.attached, current.state == .connecting,
                let index = value.endpoints.firstIndex(where: { $0.id == current.id }),
                let failure = value.endpoints[index].unreadable
            else { return (nil, false) }
            value.session?.state = .failed
            value.session?.failure = failure
            return (try snapshot(value)[index], true)
        }
    }

    /// Only the owner of an outstanding Pulse request may enable the login window. Returns the status as this write left
    /// it, for the same reason as `refuseUnreadable`. Nil when there was no such request any more.
    @discardableResult
    func completeCheck(_ run: UUID, failure: Failure?, now: Date = Date()) throws -> Status? {
        try update { value in
            guard let current = value.session, current.run == run, !current.attached,
                current.state == .connecting, current.phase == .checkingPulse,
                current.transport == .pulse
            else { return nil }
            let expired = !(0..<30).contains(now.timeIntervalSince(current.created))
            if let failure = expired ? Failure.timeout : failure {
                value.session?.state = .failed
                value.session?.failure = failure
            } else {
                value.session?.phase = .openingLogin
            }
            return try snapshot(value, now: now).first { $0.id == current.id }
        }
    }

    /// Ends a start for the caller that asked for it, unless someone borrowed the session meanwhile.
    /// The answer says whether the start has ended.
    @discardableResult
    func cancelPending(_ run: UUID) throws -> Bool {
        try update { value in
            guard let current = value.session, current.run == run, !current.attached,
                current.state == .connecting, current.loan == nil
            else { return false }
            value.session?.state = .disconnected
            value.session?.phase = .idle
            return true
        }
    }

    func status(_ id: String) throws -> Status {
        guard let status = try snapshot(read()).first(where: { $0.id == id }) else {
            throw VPNError.notFound
        }
        return status
    }

    private var checkFile: URL { directory.appendingPathComponent("check.lock") }

    /// A check never replaces the last active session, even if it fails.
    func reserveCheck(_ id: String) throws -> (Endpoint, Lease) {
        _ = try read()
        let lease = try Lease(checkFile, wait: false)
        let registry = try read()
        guard let entry = registry.endpoints.first(where: { $0.id == id }) else { throw VPNError.notFound }
        guard try snapshot(registry).allSatisfy({ $0.state == .disconnected || $0.state == .failed }),
            try !workerRunning()
        else { throw VPNError.busy }
        return (entry, lease)
    }

    /// Runs a change during which no connection can start: a start of any connection takes the same lock file.
    /// Busy when this connection is in use, or when a check or another such change holds the file.
    /// The change gets the entry as it is once the lock is held, and the lock, to hand it to a program it starts.
    func whileIdle<T>(_ id: String, _ change: (Endpoint, Lease) throws -> T) throws -> T {
        _ = try read()
        let lease = try Lease(checkFile, wait: false)
        return try withExtendedLifetime(lease) {
            _ = try forgetIdentifier(id)
            guard let entry = try read().endpoints.first(where: { $0.id == id }) else { throw VPNError.notFound }
            return try change(entry, lease)
        }
    }

    /// With `borrowing`, a session that is in use afterwards gets a borrow. Without it, asking for a connection makes
    /// a session in use the person's: no return ends it from then on.
    /// Without `starting`, nothing is changed when a session would have to be started, and the decision says so.
    func request(
        _ intent: Intent, id: String, borrowing: Bool = false, starting: Bool = true, byPerson: Bool = false,
        now: Date = Date()
    ) throws -> Receipt {
        try update { value in
            let statuses = try snapshot(value, now: now)
            let profiles = zip(value.endpoints, statuses).map { entry, status in
                Profile(localKey: entry.key.uuidString, state: status.state)
            }
            guard let index = profiles.firstIndex(where: { $0.id == id }) else { throw VPNError.notFound }
            let decision = profiles[index].decide(intent, others: profiles.filter { $0.id != id })
            var launch: UUID?
            if decision == .start && !starting {
                return Receipt(decision: decision, launch: nil, status: statuses[index])
            }
            switch decision {
            case .start:
                // The control lock covers the session reservation. A concurrent check will then
                // see the pending state when it re-reads the registry.
                _ = try Lease(checkFile, wait: false)
                guard try !workerRunning() else { throw VPNError.busy }
                let run = UUID()
                let transport = value.endpoints[index].transport
                let phase: Phase = transport == .pulse ? .checkingPulse : .openingLogin
                value.session = Session(id: id, run: run, created: now, phase: phase, transport: transport)
                value.session?.byPerson = byPerson ? true : nil
                launch = run
            case .stop: Self.stop(&value)
            case .busy: throw VPNError.busy
            case .unsafe: throw VPNError.unavailable
            case .unchanged, .inProgress, .retryRequired, .checkLogin: break
            }
            var borrow: String?
            if borrowing, launch != nil || Self.inUse(statuses[index].state) {
                var loan = value.session?.loan ?? Loan(opened: launch != nil)
                guard loan.ids.count < Loan.limit else { throw VPNError.borrowLimit }
                let new = Loan.identifier()
                loan.ids.append(new)
                value.session?.loan = loan
                borrow = new
            } else if !borrowing, intent != .disconnect, value.session?.id == id {
                value.session?.loan?.opened = false
            }
            let status = try snapshot(value, now: now)[index]
            if let new = borrow, !Self.inUse(status.state) {
                // The login program ended in this very moment.
                let left = value.session?.loan?.without(new)
                value.session?.loan = left
                borrow = nil
            }
            return Receipt(decision: decision, launch: launch, status: status, borrow: borrow)
        }
    }

    /// Ends one borrow. Nil when no session holds it: then nothing is known about it and nothing is changed.
    /// The connection is ended in the same change, so that no borrow can come in between.
    /// `unread`: the caller never got the identifier, so that nobody could return the borrow later.
    func giveBack(_ borrow: String, unread: Bool = false, now: Date = Date()) throws -> (status: Status, stopped: Bool)? {
        struct Gone: Error {}
        do {
            return try update { value in
                // Thrown, not returned: a change that throws does not write the file.
                guard let session = value.session, let loan = session.loan, loan.ids.contains(borrow),
                    let index = value.endpoints.firstIndex(where: { $0.id == session.id })
                else { throw Gone() }
                let state = try snapshot(value, now: now)[index].state
                // Whether the connection has to end cannot be told, and the borrow is the only record of that.
                guard unread || state != .unknown else { throw VPNError.unavailable }
                let left = loan.without(borrow)
                value.session?.loan = left
                let stops = left == nil && loan.opened && Self.inUse(state)
                if stops { Self.stop(&value) }
                return (try snapshot(value, now: now)[index], stops)
            }
        } catch is Gone { return nil }
    }

    /// The status of the session that holds this borrow. Nil when no session holds it: another session of the same
    /// connection is not the one that was borrowed.
    func borrowed(_ borrow: String) throws -> Status? {
        let value = try read()
        guard let session = value.session, session.loan?.ids.contains(borrow) == true else { return nil }
        return try snapshot(value).first { $0.id == session.id }
    }

    private static func stop(_ value: inout Registry) {
        let attached = value.session?.attached == true
        value.session?.state = attached ? .disconnecting : .disconnected
        value.session?.phase = attached ? .stopping : .idle
    }

    package func attach(_ run: UUID) throws -> Worker {
        try update { value in
            guard let active = value.session, active.run == run,
                let entry = value.endpoints.first(where: { $0.id == active.id })
            else { throw VPNError.notFound }
            let lease = try Lease(workerFile, wait: false)
            guard !active.attached, active.state == .connecting, active.phase == .openingLogin,
                active.transport == entry.transport,
                (0..<30).contains(Date().timeIntervalSince(active.created))
            else { throw VPNError.busy }
            value.session?.attached = true
            // An outward connection has no sign-in page.
            value.session?.state = entry.leadsOutward ? .connecting : .authenticationRequired
            value.session?.phase = entry.leadsOutward ? .tunnel : entry.askOnFirstLogin ? .consent : .webLogin
            return Worker(
                store: self, run: run, entry: entry, lease: lease, byPerson: active.byPerson == true)
        }
    }

    func launchFailed(_ run: UUID) throws {
        try update { value in
            if value.session?.run == run && value.session?.attached == false
                && value.session?.state == .connecting && value.session?.phase == .openingLogin
            {
                value.session?.state = .failed
                value.session?.failure = .launchFailed
            }
        }
    }
}

/// What a failure keeps of the gateway's end of the session. What is stored and what the dialog shows both come from
/// here, so that they cannot disagree.
package struct EndOfSession: Equatable, Sendable {
    /// Kept with a failed network clean-up only, and only when it is an ended-session code.
    package let endedBy: Failure?
    /// The number belongs to an ended session: the failure itself, or the one before the clean-up.
    package let errorType: UInt32?

    package init(_ failure: Failure?, endedBy: Failure?, errorType: UInt32?) {
        let cleanUp = failure == .networkCleanup && Store.endedSession(endedBy)
        self.endedBy = cleanUp ? endedBy : nil
        self.errorType = cleanUp || Store.endedSession(failure) ? errorType : nil
    }
}

package struct Worker: Sendable {
    let store: Store
    let run: UUID
    package let entry: Endpoint
    let lease: Lease
    /// Whether the person asked for this connection, and not an AI tool or another program.
    package let byPerson: Bool

    @discardableResult
    package func change(
        _ state: VPNState, failure: Failure? = nil, phase: Phase? = nil, gatewayErrorType: UInt32? = nil,
        endedBy: Failure? = nil
    ) throws -> Bool {
        let changed = try store.update { value in
            apply(state, failure: failure, phase: phase, gatewayErrorType: gatewayErrorType, endedBy: endedBy, to: &value)
        }
        // The local failure dialog may outlive the tunnel. It must not own the next session.
        if changed && (state == .disconnected || state == .failed) { lease.release() }
        return changed
    }

    /// Records how a tunnel failed. `established` is whether the connection had been there. False when there is nothing
    /// to report: the person had asked to disconnect before the connection was there, and what stopped it then does
    /// not matter any more, unless network settings may be left. The look at what the person asked and the record are
    /// one step, so that a request in between cannot make the stored state and the dialog disagree.
    package func fail(
        _ failure: Failure, gatewayErrorType: UInt32?, endedBy: Failure?, established: Bool
    ) throws -> Bool {
        let reported = try store.update { value in
            let current = value.session?.run == run ? value.session : nil
            let asked = current?.state == .disconnecting && !established
            if asked && failure != .networkCleanup && failure != .configurationFailed {
                _ = apply(.disconnected, to: &value)
                return false
            }
            // The phase of a failure says whether the connection had been there, and `stopping` hides it.
            if asked { value.session?.phase = .tunnel }
            _ = apply(.failed, failure: failure, gatewayErrorType: gatewayErrorType, endedBy: endedBy, to: &value)
            return true
        }
        lease.release()
        return reported
    }

    private func apply(
        _ state: VPNState, failure: Failure? = nil, phase: Phase? = nil, gatewayErrorType: UInt32? = nil,
        endedBy: Failure? = nil, to value: inout Registry
    ) -> Bool {
        guard let current = value.session, current.run == run,
            current.state != .disconnected, current.state != .failed
        else { return false }
        if current.state == .disconnecting && state != .disconnected && state != .failed {
            return false
        }
        value.session?.state = state
        value.session?.failure = failure
        let kept = EndOfSession(state == .failed ? failure : nil, endedBy: endedBy, errorType: gatewayErrorType)
        value.session?.endedCode = kept.endedBy?.rawValue
        value.session?.gatewayErrorType = kept.errorType
        switch state {
        case .connected: value.session?.phase = .online
        case .reconnecting: value.session?.phase = .recovering
        case .disconnecting: value.session?.phase = .stopping
        case .disconnected: value.session?.phase = .idle
        case .authenticationRequired: value.session?.phase = .webLogin
        case .connecting:
            switch phase {
            case .eapStart, .eapConfirm, .tunnelSetup, .systemApproval: value.session?.phase = phase
            default: value.session?.phase = .tunnel
            }
        case .unknown, .failed: break
        }
        return true
    }

    package func chooseRememberLogin(_ enabled: Bool) throws {
        try store.update { value in
            guard value.session?.run == run, value.session?.state == .authenticationRequired,
                let index = value.endpoints.firstIndex(where: { $0.key == entry.key }),
                value.endpoints[index].askOnFirstLogin
            else { throw VPNError.busy }
            value.endpoints[index].loginPreference = enabled
            value.session?.phase = .webLogin
        }
    }

    package func currentState() throws -> VPNState {
        let session = try store.read().session
        guard session?.run == run, let state = session?.state else { throw VPNError.notFound }
        return state
    }

    package func shouldStop() throws -> Bool {
        let session = try store.read().session
        return session?.run != run || session?.state == .disconnecting || session?.state == .failed
            || session?.state == .disconnected
    }
}

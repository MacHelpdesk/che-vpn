import Foundation

package enum Failure: String, Error, Codable, Sendable {
    case workerStopped, launchFailed, notAuthorized, signInFailed, timeout, transportError
    case httpForbidden, sessionRejected, deviceNegotiation
    case gatewayDenied, loginExpired, pulseNegotiation, hostCheckRequired, unsupportedGateway, gatewayRedirect,
        protocolMismatch
    case tunnelRejected, configurationFailed, certificateInvalid, helperUnavailable, loginCancelled
}

struct Status: Codable, Sendable {
    let id: String
    let slot: Int
    let state: VPNState
    let failure: Failure?
}

struct Receipt {
    let decision: Decision
    let launch: UUID?
    let status: Status
}

struct Session: Codable, Sendable {
    let id: String
    let run: UUID
    let created: Date
    var attached = false
    var state: VPNState = .connecting
    var failure: Failure?
}

extension Store {
    private var workerFile: URL { directory.appendingPathComponent("worker.lock") }

    private func workerRunning() throws -> Bool {
        do {
            _ = try Lease(workerFile, wait: false)
            return false
        } catch VPNError.busy { return true }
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
            return Status(
                id: entry.id, slot: offset + 1, state: current?.state ?? .disconnected,
                failure: current?.failure)
        }
    }

    func status(_ id: String) throws -> Status {
        guard let status = try snapshot(read()).first(where: { $0.id == id }) else {
            throw VPNError.notFound
        }
        return status
    }

    func request(_ intent: Intent, id: String, now: Date = Date()) throws -> Receipt {
        try update { value in
            let statuses = try snapshot(value, now: now)
            let profiles = zip(value.endpoints, statuses).map { entry, status in
                Profile(localKey: entry.key.uuidString, state: status.state)
            }
            guard let index = profiles.firstIndex(where: { $0.id == id }) else { throw VPNError.notFound }
            let decision = profiles[index].decide(intent, others: profiles.filter { $0.id != id })
            var launch: UUID?
            switch decision {
            case .start:
                guard try !workerRunning() else { throw VPNError.busy }
                let run = UUID()
                value.session = Session(id: id, run: run, created: now)
                launch = run
            case .stop:
                let attached = value.session?.attached == true
                value.session?.state = attached ? .disconnecting : .disconnected
            case .busy: throw VPNError.busy
            case .unsafe: throw VPNError.unavailable
            case .unchanged, .inProgress, .retryRequired, .checkLogin: break
            }
            return Receipt(decision: decision, launch: launch, status: try snapshot(value, now: now)[index])
        }
    }

    package func attach(_ run: UUID) throws -> Worker {
        try update { value in
            guard let active = value.session, active.run == run,
                let entry = value.endpoints.first(where: { $0.id == active.id })
            else { throw VPNError.notFound }
            let lease = try Lease(workerFile, wait: false)
            guard !active.attached, active.state == .connecting,
                (0..<30).contains(Date().timeIntervalSince(active.created))
            else { throw VPNError.busy }
            value.session?.attached = true
            value.session?.state = .authenticationRequired
            return Worker(store: self, run: run, entry: entry, lease: lease)
        }
    }

    func launchFailed(_ run: UUID) throws {
        try update { value in
            if value.session?.run == run && value.session?.attached == false {
                value.session?.state = .failed
                value.session?.failure = .launchFailed
            }
        }
    }
}

package struct Worker: Sendable {
    let store: Store
    let run: UUID
    package let entry: Endpoint
    let lease: Lease

    @discardableResult
    package func change(_ state: VPNState, failure: Failure? = nil) throws -> Bool {
        let changed = try store.update { value in
            guard let current = value.session, current.run == run,
                current.state != .disconnected, current.state != .failed
            else { return false }
            if current.state == .disconnecting && state != .disconnected && state != .failed {
                return false
            }
            value.session?.state = state
            value.session?.failure = failure
            return true
        }
        // The local failure dialog may outlive the tunnel. It must not own the next session.
        if changed && (state == .disconnected || state == .failed) { lease.release() }
        return changed
    }

    package func chooseRememberLogin(_ enabled: Bool) throws {
        try store.update { value in
            guard value.session?.run == run, value.session?.state == .authenticationRequired,
                let index = value.endpoints.firstIndex(where: { $0.key == entry.key }),
                value.endpoints[index].askOnFirstLogin
            else { throw VPNError.busy }
            value.endpoints[index].loginPreference = enabled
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

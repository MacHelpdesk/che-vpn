import CheMCPKit
import Foundation
import NativePulse
import Testing

@testable import CheVPNLogin
@testable import VPNCore

// spectra-scenario: connection-scope / The sign-in program starts
// spectra-scenario: connection-scope / The sign-in program starts / start by scope
@Test func aConnectionWhoseScopeCannotBeReadDoesNotStart() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-start-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(directory: folder)
    _ = try store.read()
    let scopes: [(Scope?, Bool)] = [(nil, true), (try Scope(["192.0.2.10"]), true), (Scope(stored: .array([])), false)]
    for (index, (scope, goesOn)) in scopes.enumerated() {
        var entry = try Endpoint("https://vpn.example.org/")
        entry.scope = scope
        let lease = try Lease(folder.appendingPathComponent("lock-\(index)"))
        // No session belongs to this worker, so what comes after the look at the scope ends as cancelled.
        let worker = Worker(store: store, run: UUID(), entry: entry, lease: lease)
        if goesOn {
            await #expect(throws: CancellationError.self) { _ = try await Tunnel.begin(worker) }
        } else {
            await #expect(throws: Failure.scopeUnavailable) { _ = try await Tunnel.begin(worker) }
        }
    }
}

@Test func anEmptyResultIsReportedAsTheFailureOfTheScope() {
    #expect(Tunnel.failure(PulseError.outsideScope) == .scopeUnavailable)
}

import NativePulse
import Network

/// Whether this computer has a network at all. Without one an attempt to resume the session cannot succeed.
enum NetworkPresence {
    /// How long a computer without a network is waited for, while it is awake: a closed lid does not count.
    static let patience: Duration = .seconds(600)

    /// Returns when there is a network, at once when there is one already. Throws `transport` when there is none for
    /// `patience`.
    static func wait() async throws {
        try await wait(for: NWPathMonitor().map { $0.status == .satisfied }, patience: patience)
    }

    static func wait<Changes: AsyncSequence & Sendable>(for changes: Changes, patience: Duration) async throws
    where Changes.Element == Bool {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                for try await present in changes where present { return }
                throw CancellationError()
            }
            group.addTask {
                try await Task.sleep(for: patience, clock: SuspendingClock())
                throw PulseError.transport
            }
            defer { group.cancelAll() }
            try await group.next()
        }
    }
}

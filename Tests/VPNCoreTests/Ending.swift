import Foundation
import Testing

extension Process {
    /// Waits for the program with a limit. `waitUntilExit` can stay forever on a program that has ended, when it is
    /// called after an `await` that came after `run`.
    func waitForEnd(within limit: Duration = .seconds(120), sourceLocation: SourceLocation = #_sourceLocation) {
        let last = ContinuousClock.now.advanced(by: limit)
        while isRunning && ContinuousClock.now < last { usleep(5000) }
        guard isRunning else { return }
        kill(processIdentifier, SIGKILL)
        Issue.record("程式在時限內沒有結束", sourceLocation: sourceLocation)
        // The outcome of a program that still runs cannot be asked for.
        while isRunning && ContinuousClock.now < last.advanced(by: .seconds(10)) { usleep(5000) }
    }
}

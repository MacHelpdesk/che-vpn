/// A single nudge for a hidden login window. Never resubmit or assume the server's timeout.
struct LoginReminder {
    private var sent = false

    mutating func shouldNotify(elapsed: Duration, isActive: Bool) -> Bool {
        guard !sent, !isActive, elapsed >= .seconds(90) else { return false }
        sent = true
        return true
    }
}

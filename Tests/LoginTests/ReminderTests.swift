import Testing

@testable import CheVPNLogin

@Test func remindsOnceIfLoginMayBeHiddenBeforeTwoMinuteTimeout() {
    var reminder = LoginReminder()
    let observed = [
        reminder.shouldNotify(elapsed: .seconds(89), isActive: false),
        reminder.shouldNotify(elapsed: .seconds(92), isActive: true),
        reminder.shouldNotify(elapsed: .seconds(95), isActive: false),
        reminder.shouldNotify(elapsed: .seconds(108), isActive: false),
        reminder.shouldNotify(elapsed: .seconds(180), isActive: false),
    ]
    #expect(observed == [false, false, true, false, false])
}

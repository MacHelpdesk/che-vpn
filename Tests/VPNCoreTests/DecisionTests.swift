import Testing

@testable import VPNCore

func fixture(_ state: VPNState, key: String = "local") -> Profile {
    Profile(localKey: key, state: state)
}

@Test func oneRequestDoesNotToggleAConnectedVPN() {
    let online = fixture(.connected)
    #expect(online.decide(.connect, others: []) == .unchanged)
    #expect(online.decide(.reconnect, others: []) == .unchanged)
    #expect(online.decide(.disconnect, others: []) == .stop)
    let offline = fixture(.disconnected)
    #expect(offline.decide(.disconnect, others: []) == .unchanged)
    #expect(offline.decide(.connect, others: []) == .start)
    #expect(offline.decide(.reconnect, others: []) == .start)
}

@Test func refusesToStartWhileOtherProfilesAreActiveOrIndeterminate() {
    for state: VPNState in [.connected, .connecting, .authenticationRequired, .unknown, .disconnecting] {
        #expect(fixture(.disconnected).decide(.connect, others: [fixture(state, key: "other")]) == .busy)
    }
    #expect(fixture(.disconnected).decide(.connect, others: [fixture(.disconnected, key: "other")]) == .start)
}

@Test func doesNotCancelOrResubmitAnAuthenticationChallenge() {
    for intent: Intent in [.connect, .reconnect] {
        #expect(fixture(.authenticationRequired).decide(intent, others: []) == .checkLogin)
        for state: VPNState in [.connecting, .reconnecting, .disconnecting] {
            #expect(fixture(state).decide(intent, others: []) == .inProgress)
        }
        #expect(fixture(.unknown).decide(intent, others: []) == .unsafe)
    }
    #expect(fixture(.failed).decide(.connect, others: []) == .retryRequired)
    #expect(fixture(.failed).decide(.reconnect, others: []) == .start)
}

@Test func explicitDisconnectStopsOnlyActiveWorkAndNeverTogglesOffToOn() {
    for state: VPNState in [.connecting, .authenticationRequired, .reconnecting, .connected] {
        #expect(fixture(state).decide(.disconnect, others: []) == .stop)
    }
    #expect(fixture(.failed).decide(.disconnect, others: []) == .unchanged)
    #expect(fixture(.disconnecting).decide(.disconnect, others: []) == .inProgress)
    #expect(fixture(.unknown).decide(.disconnect, others: []) == .unsafe)
}

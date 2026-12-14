import Foundation
import Testing

@testable import CheVPNLogin
@testable import VPNCore

@MainActor
@Test func administratorPromptIsValidAppleScriptWithoutExecutingIt() throws {
    let compiled = try #require(NSAppleScript(source: Tunnel.authorizationScript))
    var error: NSDictionary?
    #expect(compiled.compileAndReturnError(&error))
    #expect(error == nil)
}

@Test func quittingLoginCannotCancelAnUnrelatedProfile() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(directory: folder)
    let one = try store.add("https://first.example.org/").id
    let two = try store.add("https://second.example.org/").id
    let run = try #require(try store.request(.connect, id: one).launch)
    let worker = try store.attach(run)
    #expect(try store.request(.disconnect, id: two).status.state == .disconnected)
    #expect(try !worker.shouldStop())
    #expect(try store.request(.disconnect, id: one).status.state == .disconnecting)
    #expect(try worker.shouldStop())
    #expect(try !worker.change(.connected))
}

@Test func realLocalChannelReportsConnectionAndPerformsACleanDisconnect() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(directory: folder)
    let item = try store.add("https://one.example.org")
    let run = try #require(try store.request(.connect, id: item.id).launch)
    let worker = try store.attach(run)
    try worker.change(.connecting)
    var pair: [Int32] = [0, 0]
    try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
    let fd = pair[0]
    let peer = pair[1]
    defer {
        close(fd)
        close(peer)
    }
    let task = Task.detached { try Tunnel.monitor(fd, worker) }
    func sendState(_ byte: UInt8) throws {
        var value = byte
        try #require(send(peer, &value, 1, 0) == 1)
    }
    for (event, target): (UInt8, VPNState) in [(67, .connected), (82, .reconnecting), (67, .connected)] {
        try sendState(event)
        for _ in 0..<120 {
            if try store.status(item.id).state == target { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(try store.status(item.id).state == target)
    }
    _ = try store.request(.disconnect, id: item.id)
    var p = pollfd(fd: peer, events: Int16(POLLIN), revents: 0)
    try #require(poll(&p, 1, 3000) == 1)
    var byte: UInt8 = 0
    #expect(recv(peer, &byte, 1, 0) == 1)
    #expect(byte == 120)
    try sendState(68)
    let event = try await task.value
    #expect(event == .disconnected)
}

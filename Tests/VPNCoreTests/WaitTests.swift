import Foundation
import CheMCPKit
import Testing

@testable import VPNCore

private func text(_ value: Value?) -> String? {
    if case .string(let s)? = value { return s }
    return nil
}

/// The whole message: it names the argument, the range, the default and the way to wait longer, and nothing that was
/// given. Written out here, so that a change of it is a change of this test.
private let range = "timeout_seconds（等待的秒數）只能是 1 到 45 的整數，預設 15。要等更久，請再呼叫一次。"

private struct Ran {
    let status: Int32
    let out: String
    let err: String
}
/// Runs the program that was built, with `home` as the home directory of its settings.
private func run(_ arguments: [String], home: URL) throws -> Ran {
    let process = Process()
    let out = Pipe()
    // A file: a program that says much would else wait for a reader, and this test for its output.
    let said = scratch()
    defer { try? FileManager.default.removeItem(at: said) }
    try Data().write(to: said)
    process.executableURL = products.appendingPathComponent("che-vpn")
    process.arguments = arguments
    process.environment = ["HOME": home.path, "CFFIXED_USER_HOME": home.path, "PATH": "/usr/bin:/bin"]
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = out
    process.standardError = try FileHandle(forWritingTo: said)
    try process.run()
    let printed = out.fileHandleForReading.readDataToEndOfFile()
    process.waitForEnd()
    return Ran(
        status: process.terminationStatus, out: String(decoding: printed, as: UTF8.self),
        err: String(decoding: try Data(contentsOf: said), as: UTF8.self))
}
private func scratch() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-wait-\(UUID().uuidString)")
}

// spectra-scenario: mcp-tools / An argument of a wait does not fit
// spectra-scenario: mcp-tools / An argument of a wait does not fit / arguments a wait refuses
// spec-example: mcp-tools / arguments a wait refuses
@Test func aWaitSaysWhichSecondsItTakes() async throws {
    let folder = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(directory: folder)
    let id = try store.add("https://vpn.example.org/portal").id
    let api = API(store: store, launch: { _ in Issue.record("a wait opens nothing") })
    let rows: [(String, Value, Value?, Bool)] = [
        (id, 0, nil, true), (id, -1, nil, true), (id, 46, nil, true), (id, 240, "connected", true), (id, 1.5, nil, true),
        (id, "30", nil, true), (id, 60, "other", true), (id, 30, "other", false), ("1", 60, nil, false),
    ]
    let file = try #require(
        FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first { $0.pathExtension == "json" })
    for settings in ["there", "unreadable", "gone"] {
        // Reading them would then be another error.
        if settings == "unreadable" { try Data("not settings".utf8).write(to: file) }
        // Whoever looks at the settings makes their directory first: it would be back.
        if settings == "gone" { try FileManager.default.removeItem(at: folder) }
        for (index, row) in rows.enumerated() {
            var args: [String: Value] = ["profile_id": .string(row.0), "timeout_seconds": row.1]
            args["target"] = row.2
            let result = await api.call("vpn_wait", args)
            let fields = result.structuredContent?.objectValue ?? [:]
            #expect(text(fields["code"]) == "invalidArguments" && result.isError == true, "row \(index + 1), \(settings)")
            #expect(
                text(fields["message"]) == (row.3 ? range : VPNError.invalidArguments.message), "row \(index + 1), \(settings)")
        }
        // An argument that is not known comes before the seconds.
        let unknown = await api.call("vpn_wait", ["profile_id": .string(id), "timeout_seconds": 60, "extra": 1])
        #expect(text(unknown.structuredContent?.objectValue?["message"]) == VPNError.invalidArguments.message)
    }
    #expect(!FileManager.default.fileExists(atPath: folder.path))
    _ = try? store.status(id)
    #expect(FileManager.default.fileExists(atPath: folder.path), "reading does not leave the trace this test looks for")
}

// spectra-scenario: mcp-tools / The connection is in the target state already
// spectra-scenario: mcp-tools / The connection is in the target state already / seconds a wait takes
// spec-example: mcp-tools / seconds a wait takes
@Test func aWaitEndsAtOnceWhenTheTargetIsReached() async throws {
    let folder = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(directory: folder)
    let id = try store.add("https://vpn.example.org/portal").id
    let clock = Slept()
    let api = API(store: store, launch: { _ in Issue.record("a wait opens nothing") }, pace: clock.pace)
    for seconds: Value? in [1, 45, nil] {
        var args: [String: Value] = ["profile_id": .string(id), "target": "disconnected"]
        args["timeout_seconds"] = seconds
        let result = await api.call("vpn_wait", args)
        #expect(text(result.structuredContent?.objectValue?["code"]) == "target_reached" && result.isError != true)
        #expect(clock.naps.isEmpty, "\(String(describing: seconds))")
    }
}

/// A clock that moves only when somebody sleeps.
private final class Slept: @unchecked Sendable {
    private let lock = NSLock()
    private var list = [Duration]()
    private let start = ContinuousClock.now
    var naps: [Duration] { lock.withLock { list } }
    var total: Duration { naps.reduce(.zero, +) }
    func reset() { lock.withLock { list = [] } }
    var pace: Pace {
        Pace(now: { self.start + self.total }, sleep: { nap in self.lock.withLock { self.list.append(nap) } })
    }
}

// spectra-scenario: mcp-tools / The target is not reached
// spectra-scenario: mcp-tools / The target is not reached / how long a wait lasts
@Test func aWaitLastsTheSecondsItWasGivenOrFifteen() async throws {
    let folder = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(directory: folder)
    let id = try store.add("https://vpn.example.org/portal").id
    let clock = Slept()
    let api = API(store: store, launch: { _ in Issue.record("a wait opens nothing") }, pace: clock.pace)
    for (seconds, expected) in [(1, 1), (45, 45), (nil, 15)] as [(Value?, Int)] {
        clock.reset()
        var args: [String: Value] = ["profile_id": .string(id), "target": "connected"]
        args["timeout_seconds"] = seconds
        let result = await api.call("vpn_wait", args)
        #expect(text(result.structuredContent?.objectValue?["code"]) == "timeout" && result.isError != true)
        // It looks again after each nap, so it can end one nap late.
        #expect(clock.naps.allSatisfy { $0 == .milliseconds(350) })
        #expect(clock.total >= .seconds(expected) && clock.total < .seconds(expected) + .milliseconds(350), "\(expected)")
    }
}

// spectra-scenario: mcp-tools / The wait is asked for in the terminal
// spectra-scenario: mcp-tools / The wait is asked for in the terminal / a wait in the terminal
// spec-example: mcp-tools / a wait in the terminal
@Test func theTerminalCommandWaitSaysWhichSecondsItTakes() throws {
    let home = scratch()
    defer { try? FileManager.default.removeItem(at: home) }
    let support = home.appendingPathComponent("Library/Application Support")
    try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
    // Written here and not by the program: a program that did not use this home would not know the identifier.
    let id = try Store(directory: support.appendingPathComponent("che-vpn")).add("https://vpn.example.org/portal").id
    enum Expect { case range, general, reached, usage }
    let rows: [([String], Expect)] = [
        ([id, "60"], .range), ([id, "240", "connected"], .range), ([id, "abc"], .range), ([id, "connected"], .range),
        ([id, "connected", "30"], .range), (["1", "abc"], .general), ([id, "1", "disconnected"], .reached), ([], .usage),
    ]
    for (arguments, expect) in rows {
        let ran = try run(["wait"] + arguments, home: home)
        #expect(ran.status == (expect == .reached ? 0 : 1), "\(arguments)")
        guard expect != .usage else {
            #expect(ran.out.isEmpty && ran.err == VPNError.invalidArguments.message + "\n")
            continue
        }
        #expect(ran.err.isEmpty, "\(arguments): \(ran.err)")
        let reply = try #require(JSONSerialization.jsonObject(with: Data(ran.out.utf8)) as? [String: Any], "\(arguments)")
        #expect(reply["code"] as? String == (expect == .reached ? "target_reached" : "invalidArguments"), "\(arguments)")
        let messages: [Expect: String] = [.range: range, .general: VPNError.invalidArguments.message]
        #expect(messages[expect] == nil || reply["message"] as? String == messages[expect], "\(arguments): \(ran.out)")
        #expect(!arguments.contains("abc") || !ran.out.contains("abc"), "\(ran.out)")
    }
}

// spectra-scenario: mcp-tools / The person reads the usage text
// spectra-scenario: mcp-tools / The person reads the usage text / the line of wait in the usage text
// spec-example: mcp-tools / the line of wait in the usage text
@Test func theUsageTextStatesTheRangeOfAWait() throws {
    let schema = Operation.wait.tool.inputSchema.objectValue?["properties"]?.objectValue?["timeout_seconds"]?.objectValue
    #expect(schema?["minimum"] == 1 && schema?["maximum"] == 45 && schema?["default"] == 15)
    // What is said is what happens when the seconds are not given.
    #expect(WaitSeconds.read(nil) == 15)
    let help = try run(["--help"], home: scratch())
    let line = try #require(
        help.out.split(separator: "\n").first { $0.trimmingCharacters(in: .whitespaces).hasPrefix("che-vpn wait") })
    #expect(help.status == 0 && line.contains("1 到 45") && line.contains("預設 15"), "\(line)")
}

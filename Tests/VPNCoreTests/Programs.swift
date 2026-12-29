import Foundation
import Testing

private final class ThisBuild {}

/// The programs under test. They stand beside the tests that run now, whatever the folder and the configuration of the
/// build. `CHE_VPN_PRODUCTS` names another folder, to test a layout that was packaged.
let products: URL = ProcessInfo.processInfo.environment["CHE_VPN_PRODUCTS"].map { URL(fileURLWithPath: $0) }
    ?? Bundle(for: ThisBuild.self).bundleURL.deletingLastPathComponent()

/// A home directory of its own for the programs, which find no settings of the person who runs the tests.
final class TemporaryHome: Sendable {
    let url: URL
    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-home-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: url.appendingPathComponent("Library/Application Support"), withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: url) }

    var environment: [String: String] { ["HOME": url.path, "CFFIXED_USER_HOME": url.path, "PATH": "/usr/bin:/bin"] }

    struct Ran {
        let status: Int32
        let out: String
        let err: String
    }
    /// Adds a connection and gives its identifier. Not before the program has shown that it uses this home: one that
    /// does not would write into the settings of the person who runs the tests. So this stops the test.
    func add(_ program: URL, _ address: String) throws -> String {
        let lock = url.appendingPathComponent("Library/Application Support/che-vpn/control.lock")
        if !FileManager.default.fileExists(atPath: lock.path) {
            let list = try run(program, ["list"])
            let reply = try JSONSerialization.jsonObject(with: Data(list.out.utf8)) as? [String: Any]
            try #require(reply?["code"] as? String == "profiles" && (reply?["profiles"] as? [Any])?.isEmpty == true)
            try #require(FileManager.default.fileExists(atPath: lock.path), "the program does not use the temporary home")
        }
        let added = try run(program, ["add"], input: address + "\n")
        #expect(added.status == 0, "\(added.err)")
        return added.out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// Runs a program to its end. What it reads and says goes through files, so that nobody waits for a full pipe.
    func run(_ program: URL, _ arguments: [String], input: String = "") throws -> Ran {
        let names = ["in", "out", "err"].map { url.appendingPathComponent("\(UUID().uuidString).\($0)") }
        defer { for name in names { try? FileManager.default.removeItem(at: name) } }
        for name in names { try Data(name.pathExtension == "in" ? input.utf8 : "".utf8).write(to: name) }
        let process = Process()
        process.executableURL = program
        process.arguments = arguments
        process.environment = environment
        process.standardInput = try FileHandle(forReadingFrom: names[0])
        process.standardOutput = try FileHandle(forWritingTo: names[1])
        process.standardError = try FileHandle(forWritingTo: names[2])
        try process.run()
        process.waitForEnd()
        return Ran(
            status: process.terminationStatus, out: try String(contentsOf: names[1], encoding: .utf8),
            err: try String(contentsOf: names[2], encoding: .utf8))
    }

    @discardableResult func script(_ name: String, _ body: String) throws -> URL {
        let file = url.appendingPathComponent(name)
        try Data("#!/bin/sh\n\(body)\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        return file
    }
    func write(_ name: String, _ text: String) throws { try Data(text.utf8).write(to: url.appendingPathComponent(name)) }
    func lines(_ name: String) throws -> [String] {
        try String(contentsOf: url.appendingPathComponent(name), encoding: .utf8).split(separator: "\n").map(String.init)
    }
}

/// `che-vpn serve`, spoken to over its standard input and output.
final class Serving: @unchecked Sendable {
    /// Kept: its settings are there as long as the server runs.
    private let home: TemporaryHome
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let said: URL
    /// The output was read to its end.
    private let drained = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var rest = Data()
    private var replies = [Int: [String: Any]]()
    private var asked = Set<Int>()
    /// Lines that are not the one answer to a request that was sent.
    private var stray = [String]()
    private var text = ""

    init(_ program: URL, in home: TemporaryHome) throws {
        self.home = home
        said = home.url.appendingPathComponent("serve-\(UUID().uuidString).err")
        try Data().write(to: said)
        process.executableURL = program
        process.arguments = ["serve"]
        process.environment = home.environment
        process.standardInput = input
        process.standardOutput = output
        process.standardError = try FileHandle(forWritingTo: said)
        // A server that has ended is an error of the write, not the end of the tests.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        output.fileHandleForReading.readabilityHandler = { [weak self, drained] in
            // What came is read also when nobody waits for it any more.
            let data = $0.availableData
            // At the end of the output it would be called again and again.
            guard !data.isEmpty else {
                $0.readabilityHandler = nil
                drained.signal()
                return
            }
            self?.take(data)
        }
        try process.run()
    }
    deinit {
        output.fileHandleForReading.readabilityHandler = nil
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    }

    private func take(_ data: Data) {
        lock.withLock {
            rest.append(data)
            while let end = rest.firstIndex(of: 10) {
                let line = Data(rest[..<end])
                rest = Data(rest[(end + 1)...])
                text += String(decoding: line, as: UTF8.self) + "\n"
                guard let reply = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                    let id = reply["id"] as? Int, asked.contains(id), replies[id] == nil
                else {
                    stray.append(String(decoding: line, as: UTF8.self))
                    continue
                }
                replies[id] = reply
            }
        }
    }

    /// Everything the server wrote so far.
    var answers: [Int: [String: Any]] { lock.withLock { replies } }
    var transcript: String { lock.withLock { text } }

    /// Sends the messages in one piece.
    func write(_ messages: [[String: Any]]) throws {
        let lines = try messages.map {
            try JSONSerialization.data(withJSONObject: $0.merging(["jsonrpc": "2.0"]) { $1 }) + Data([10])
        }
        lock.withLock { asked.formUnion(messages.compactMap { $0["id"] as? Int }) }
        try input.fileHandleForWriting.write(contentsOf: lines.reduce(Data(), +))
    }

    /// Whether all of them were answered, with the input still open.
    func answered(_ wanted: Set<Int>, within limit: Duration = .seconds(30)) -> Bool {
        let end = ContinuousClock.now + limit
        while !wanted.isSubset(of: answers.keys) {
            if ContinuousClock.now >= end { return false }
            usleep(2000)
        }
        return true
    }

    func request(_ method: String, _ params: [String: Any] = [:], id: Int) throws -> [String: Any] {
        try write([["id": id, "method": method, "params": params]])
        try #require(answered([id]), "no answer to \(method)")
        return try #require(answers[id]?["result"] as? [String: Any], "\(method): \(answers[id] ?? [:])")
    }

    /// The name of the server, after the handshake of a client that waits for it.
    func handshake() throws -> String? {
        let info = try request(
            "initialize",
            ["protocolVersion": "2025-11-25", "capabilities": [:], "clientInfo": ["name": "che-vpn-test", "version": "1"]], id: 1)
        try write([["method": "notifications/initialized"]])
        return (info["serverInfo"] as? [String: Any])?["name"] as? String
    }

    struct Reply {
        let fields: [String: Any]
        let isError: Bool
        var code: String? { fields["code"] as? String }
        var profiles: [[String: Any]] { fields["profiles"] as? [[String: Any]] ?? [] }
    }
    /// Calls a tool. The text of the reply holds the same as its fields.
    func call(_ tool: String, _ arguments: [String: Any] = [:], id: Int) throws -> Reply {
        let result = try request("tools/call", ["name": tool, "arguments": arguments], id: id)
        let fields = try #require(result["structuredContent"] as? [String: Any])
        let text = try #require((result["content"] as? [[String: Any]])?.first?["text"] as? String)
        #expect(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? NSDictionary == fields as NSDictionary)
        return Reply(fields: fields, isError: result["isError"] as? Bool == true)
    }

    /// Ends the input and waits for the program. Its exit status, and what it wrote to standard error. Its output held
    /// one answer to each request, and nothing else.
    func finish() throws -> (status: Int32, err: String) {
        try input.fileHandleForWriting.close()
        process.waitForEnd(within: .seconds(10))
        // The last lines can still be on their way when the program is gone.
        #expect(drained.wait(timeout: .now() + 10) == .success)
        lock.withLock { #expect(stray == [] && rest.isEmpty) }
        return (process.terminationStatus, try String(contentsOf: said, encoding: .utf8))
    }
}

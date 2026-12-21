import Foundation
import MCP
import Testing

@testable import VPNCore

private let products = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent(".build/debug")

private func text(_ value: Value?) -> String? {
    if case .string(let s)? = value { return s }
    return nil
}

/// The message names the argument, the range, the default and the way to wait longer.
private func namesTheRange(_ message: String) -> Bool {
    ["timeout_seconds", "1 到 45", "整數", "預設 15", "再呼叫一次"].allSatisfy(message.contains)
}

// spectra-scenario: mcp-tools / The seconds of a wait are outside the range or not a whole number
// spectra-scenario: mcp-tools / The seconds of a wait are outside the range or not a whole number / seconds of a wait
// spec-example: mcp-tools / seconds of a wait
@Test func aWaitSaysWhichSecondsItTakes() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-wait-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(directory: folder)
    let id = try store.add("https://vpn.example.org/portal").id
    let api = API(store: store, launch: { _ in Issue.record("a wait opens nothing") })
    enum Expect { case range, general, reached }
    let rows: [(String, Value?, Value?, Expect)] = [
        (id, 0, nil, .range), (id, -1, nil, .range), (id, 46, nil, .range), (id, 240, "connected", .range),
        (id, 1.5, nil, .range), (id, "30", nil, .range),
        (id, 1, "disconnected", .reached), (id, 45, "disconnected", .reached), (id, nil, "disconnected", .reached),
        (id, 30, "other", .general), (id, 60, "other", .range), ("1", 60, nil, .general),
    ]
    for (index, row) in rows.enumerated() {
        var args: [String: Value] = ["profile_id": .string(row.0)]
        args["timeout_seconds"] = row.1
        args["target"] = row.2
        let result = await api.call("vpn_wait", args)
        let fields = result.structuredContent?.objectValue ?? [:]
        let message = text(fields["message"]) ?? ""
        switch row.3 {
        case .range:
            #expect(text(fields["code"]) == "invalidArguments" && result.isError == true, "row \(index + 1)")
            #expect(namesTheRange(message), "row \(index + 1): \(message)")
            #expect(!message.contains("240"), "row \(index + 1)")
        case .general:
            #expect(text(fields["code"]) == "invalidArguments" && result.isError == true, "row \(index + 1)")
            #expect(message == VPNError.invalidArguments.message, "row \(index + 1): \(message)")
        case .reached:
            #expect(text(fields["code"]) == "target_reached" && result.isError != true, "row \(index + 1)")
        }
    }
}

// spectra-scenario: mcp-tools / The seconds of a wait are outside the range or not a whole number / seconds of a wait in the terminal
// spec-example: mcp-tools / seconds of a wait in the terminal
@Test func theTerminalCommandWaitSaysWhichSecondsItTakes() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-wait-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: home) }
    let support = home.appendingPathComponent("Library/Application Support")
    try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
    // The seconds are refused before any settings are read, so the identifier does not have to exist.
    let id = "vpn_0000000000000000"
    for arguments in [["60"], ["240", "connected"], ["abc"], ["connected"], ["connected", "30"]] {
        let process = Process()
        let out = Pipe()
        let err = Pipe()
        process.executableURL = products.appendingPathComponent("che-vpn")
        process.arguments = ["wait", id] + arguments
        process.environment = ["HOME": home.path, "CFFIXED_USER_HOME": home.path, "PATH": "/usr/bin:/bin"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = out
        process.standardError = err
        try process.run()
        let printed = out.fileHandleForReading.readDataToEndOfFile()
        let said = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        #expect(process.terminationStatus == 1 && said.isEmpty, "\(arguments): \(said)")
        let reply = try? JSONSerialization.jsonObject(with: printed) as? [String: Any]
        let message = reply?["message"] as? String ?? ""
        #expect(reply?["code"] as? String == "invalidArguments", "\(arguments)")
        #expect(namesTheRange(message) && !message.contains("abc"), "\(arguments): \(message)")
    }
    // No settings were opened or created.
    #expect(try FileManager.default.contentsOfDirectory(atPath: support.path).isEmpty)
}

// spectra-scenario: mcp-tools / The person reads the usage text
// spectra-scenario: mcp-tools / The person reads the usage text / the line of wait in the usage text
// spec-example: mcp-tools / the line of wait in the usage text
@Test func theUsageTextStatesTheRangeOfAWait() throws {
    let schema = Operation.wait.tool.inputSchema.objectValue?["properties"]?.objectValue?["timeout_seconds"]?.objectValue
    #expect(schema?["minimum"] == 1 && schema?["maximum"] == 45 && schema?["default"] == 15)
    let line = try #require(
        Command.usage.split(separator: "\n").first { $0.trimmingCharacters(in: .whitespaces).hasPrefix("che-vpn wait") })
    #expect(line.contains("1 到 45") && line.contains("預設 15"), "\(line)")
}

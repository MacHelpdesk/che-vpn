import Foundation

/// Why the packaging stops. The message is for the person at the terminal.
package struct Refusal: Error, CustomStringConvertible, Equatable {
    package let description: String
    package init(_ description: String) { self.description = description }
}

/// Runs the tools of the system: codesign, otool, ditto and the programs that were built.
package enum Tool {
    package struct Output {
        package let status: Int32
        package let out: Data
        package let error: Data
        package var text: String { String(decoding: out, as: UTF8.self) }
        package var messages: String { String(decoding: error, as: UTF8.self) }
    }

    /// The output goes to files: a pipe that nobody reads stops a program that writes much.
    package static func result(
        _ program: String, _ arguments: [String], input: Data? = nil, directory: URL? = nil, limit: TimeInterval = 600,
        environment: [String: String]? = nil
    ) throws -> Output {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-tool-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let files = ["in", "out", "error"].map { scratch.appendingPathComponent($0) }
        try (input ?? Data()).write(to: files[0])
        for file in files.dropFirst() { try Data().write(to: file) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        process.currentDirectoryURL = directory
        if let environment { process.environment = environment }
        process.standardInput = try FileHandle(forReadingFrom: files[0])
        process.standardOutput = try FileHandle(forWritingTo: files[1])
        process.standardError = try FileHandle(forWritingTo: files[2])
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }
        do { try process.run() } catch { throw Refusal("無法執行 \(program)。") }
        if ended.wait(timeout: .now() + limit) != .success {
            process.terminate()
            if ended.wait(timeout: .now() + 5) != .success {
                kill(process.processIdentifier, SIGKILL)
                ended.wait()
            }
            throw Refusal("\(program) 在 \(Int(limit)) 秒內沒有結束。")
        }
        return Output(
            status: process.terminationReason == .exit ? process.terminationStatus : -1,
            out: try Data(contentsOf: files[1]), error: try Data(contentsOf: files[2]))
    }

    /// For a tool that has to succeed.
    @discardableResult
    package static func run(
        _ program: String, _ arguments: [String], directory: URL? = nil, limit: TimeInterval = 600,
        environment: [String: String]? = nil
    ) throws -> Output {
        let output = try result(program, arguments, directory: directory, limit: limit, environment: environment)
        guard output.status == 0 else {
            let name = ([program] + arguments.prefix(3)).joined(separator: " ")
            throw Refusal("\(name) 失敗（\(output.status)）。\n" + output.messages + output.text)
        }
        return output
    }
}

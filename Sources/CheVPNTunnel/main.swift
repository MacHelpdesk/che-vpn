import Darwin
import Foundation
import LocalChannel
import NativePulse

func prepare() async -> Int32 {
    guard getuid() != 0, geteuid() == getuid(), isatty(STDIN_FILENO) == 0 else { return 64 }
    alarm(15)
    defer { alarm(0) }
    var input = Data()
    do {
        while let chunk = try FileHandle.standardInput.read(upToCount: 2400 - input.count), !chunk.isEmpty {
            input.append(chunk)
            guard input.count < 2400 else { return 64 }
        }
    } catch { return 64 }
    guard let text = String(data: input, encoding: .utf8) else { return 64 }
    let fields = text.components(separatedBy: "\n")
    guard fields.count == 3, fields[2].isEmpty, let gateway = try? Gateway(origin: fields[0], path: fields[1])
    else { return 64 }
    let result: String
    do {
        let session = try PulseSession(gateway: gateway)
        defer { session.close() }
        _ = try await session.negotiate()
        result = "K"
    } catch PulseError.certificate { result = "E" } catch PulseError.invalidVersion {
        result = "P"
    } catch PulseError.denied { result = "B" } catch PulseError.httpUpgrade { result = "G" } catch PulseError
        .malformedFrame
    { result = "M" } catch { result = "F" }
    print("che-vpn/check/1 \(result)")
    return 0
}

switch Array(CommandLine.arguments.dropFirst()) {
case ["--prepare-pulse"]: exit(await prepare())
case ["--check"]: print(TunnelSettings.answer)
default:
    exit(
        TunnelProgram.run(
            Array(CommandLine.arguments.dropFirst()), asRoot: getuid() == 0 && geteuid() == 0,
            prepare: {
                umask(0o077)
                signal(SIGPIPE, SIG_IGN)
                var limit = rlimit(rlim_cur: 0, rlim_max: 0)
                return setrlimit(RLIMIT_CORE, &limit) == 0
            }, dial: { cv_dial($0, $1, $2) },
            serve: { channel in
                defer { close(channel) }
                return NetworkControl.serve(channel)
            }))
}

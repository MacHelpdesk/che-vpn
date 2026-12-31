import Foundation

package enum PulseError: Error, Equatable, Sendable {
    case malformedFrame, disconnected, invalidVersion, invalidEndpoint, httpUpgrade, denied, certificate,
        timeout, cancelled
    case loginRequired, additionalAuthentication, deviceCheck, configuration, unsupported, transport
    /// Nothing the person limited the connection to is among the addresses the gateway gives.
    case outsideScope
    /// The gateway took the session back, and gave settings that differ in more than the address.
    case settingsChanged
    /// The gateway ended the session (Juniper frame 0x93), established or still being set up. Only the numeric error type is kept:
    /// the text the gateway sends with it is never stored.
    case sessionEnded(errorType: UInt32?)

    /// This Mac gives the session up although the gateway may still have it. Not when the connection is lost, or the time
    /// for an attempt is over: the session can be resumed then. Not when the gateway refused or ended it either.
    var givesUp: Bool {
        switch self {
        case .disconnected, .transport, .timeout, .certificate, .denied, .sessionEnded: false
        default: true
        }
    }
}

extension Data {
    mutating func put<T: FixedWidthInteger>(_ value: T) {
        var big = value.bigEndian
        Swift.withUnsafeBytes(of: &big) { append(contentsOf: $0) }
    }

    func byte(_ offset: Int) throws -> UInt8 {
        guard offset >= 0, offset < count else { throw PulseError.malformedFrame }
        return self[startIndex + offset]
    }

    func number<T: FixedWidthInteger & UnsignedInteger>(_ offset: Int, as: T.Type = T.self) throws -> T {
        let width = MemoryLayout<T>.size
        guard offset >= 0, offset <= count - width else { throw PulseError.malformedFrame }
        return withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: T.self).bigEndian }
    }

    func segment(_ start: Int, length: Int) throws -> Data {
        guard start >= 0, length >= 0, start <= count - length else { throw PulseError.malformedFrame }
        return subdata(in: startIndex + start..<startIndex + start + length)
    }
}

/// IF-T Binding to TLS uses a 16-byte header and an inclusive network-order length.
struct Frame: Equatable, Sendable {
    static let tcg: UInt32 = 0x5597
    static let juniper: UInt32 = 0xa4c
    /// The client is done with its session (Juniper frame without a payload). Other clients of the protocol send the same.
    static let farewell: UInt32 = 0x89
    static let limit = 1 << 20

    let vendor: UInt32
    let type: UInt32
    let sequence: UInt32
    let payload: Data

    var encoded: Data {
        precondition(payload.count <= Self.limit - 16)
        var bytes = Data(capacity: payload.count + 16)
        bytes.put(vendor)
        bytes.put(type)
        bytes.put(UInt32(16 + payload.count))
        bytes.put(sequence)
        bytes.append(payload)
        return bytes
    }
}

/// TLS reads are arbitrary chunks. Keep the next frame even when it arrived in the same read.
struct FrameDecoder {
    private var data = Data()
    mutating func feed(_ next: Data) throws {
        guard next.count <= Frame.limit + 65536 - data.count else { throw PulseError.malformedFrame }
        data.append(next)
    }

    mutating func pop() throws -> Frame? {
        guard data.count >= 16 else { return nil }
        let size = Int(try data.number(8, as: UInt32.self))
        guard (16...Frame.limit).contains(size) else { throw PulseError.malformedFrame }
        guard data.count >= size else { return nil }
        let frame = Frame(
            vendor: try data.number(0) & 0x00ff_ffff, type: try data.number(4),
            sequence: try data.number(12), payload: try data.segment(16, length: size - 16))
        data.removeFirst(size)
        return frame
    }

    func finish() throws {
        if !data.isEmpty { throw PulseError.disconnected }
    }
}

struct UpgradeDecoder {
    private var pending = Data()
    mutating func feed(_ next: Data) throws -> Data? {
        guard next.count <= 65536 else { throw PulseError.httpUpgrade }
        pending.append(next)
        guard let marker = pending.range(of: Data([13, 10, 13, 10])) else {
            guard pending.count <= 32768 else { throw PulseError.httpUpgrade }
            return nil
        }
        guard marker.upperBound <= 32768 else { throw PulseError.httpUpgrade }
        let lines = String(decoding: pending[..<marker.lowerBound], as: UTF8.self).components(
            separatedBy: "\r\n")
        let status = lines[0].split(separator: " ", maxSplits: 2)
        guard status.count >= 2, status[0] == "HTTP/1.1" else { throw PulseError.httpUpgrade }
        if status[1] == "403" || status[1] == "401" { throw PulseError.denied }
        guard status[1] == "101" else { throw PulseError.httpUpgrade }
        var sawUpgrade = false
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { throw PulseError.httpUpgrade }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces).lowercased()
            if key == "upgrade" {
                guard !sawUpgrade, ["if-t/tls 1.0", "if-t/tls", "if-t/tls 2.0"].contains(value)
                else { throw PulseError.httpUpgrade }
                sawUpgrade = true
            }
            if key == "transfer-encoding" || (key == "content-length" && value != "0") {
                throw PulseError.httpUpgrade
            }
        }
        // Some older gateways signal the switch with 101 only. The binary version reply is always checked.
        return Data(pending[marker.upperBound...])
    }
}

enum VersionExchange {
    static let request = Frame(vendor: Frame.tcg, type: 1, sequence: 0, payload: Data([0, 1, 2, 2])).encoded
    static func accept(_ frame: Frame) throws -> UInt8 {
        guard frame.vendor == Frame.tcg, frame.type == 2, frame.payload.count == 4,
            let selected = frame.payload.last, (1...2).contains(selected)
        else { throw PulseError.invalidVersion }
        return selected
    }
}

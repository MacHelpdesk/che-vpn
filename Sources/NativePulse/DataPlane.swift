import Darwin
import Foundation

enum TunnelPacket {
    private static func valid(_ packet: Data) -> Bool {
        guard packet.count >= 20, let first = packet.first, first >> 4 == 4 else { return false }
        let header = Int(first & 0x0f) * 4
        guard header >= 20, header <= packet.count,
            let length = try? packet.number(2, as: UInt16.self)
        else { return false }
        return Int(length) == packet.count
    }

    static func outgoing(_ bytes: Data, address: UInt32) -> Data? {
        guard (try? bytes.number(0, as: UInt32.self)) == UInt32(AF_INET) else { return nil }
        let packet = bytes.dropFirst(4)
        guard valid(packet), (try? packet.number(12, as: UInt32.self)) == address else { return nil }
        return packet
    }

    static func incoming(_ bytes: Data, address: UInt32) -> Data? {
        guard valid(bytes), (try? bytes.number(16, as: UInt32.self)) == address else { return nil }
        var packet = Data(capacity: bytes.count + 4)
        packet.put(UInt32(AF_INET))
        packet.append(bytes)
        return packet
    }
}

private func readDevice(device: Int32, channel: Int32) async throws -> Data? {
    try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
            var fds = [
                pollfd(fd: device, events: Int16(POLLIN), revents: 0),
                pollfd(fd: channel, events: Int16(POLLIN), revents: 0),
            ]
            let n = poll(&fds, 2, 250)
            if n == 0 || (n < 0 && errno == EINTR) {
                continuation.resume(returning: nil)
                return
            }
            guard n > 0, fds[1].revents == 0, (fds[0].revents & Int16(POLLIN)) != 0 else {
                continuation.resume(throwing: PulseError.configuration)
                return
            }
            var packet = Data(count: 65539)
            let count = packet.withUnsafeMutableBytes { recv(device, $0.baseAddress, $0.count, MSG_DONTWAIT) }
            if count < 0 && (errno == EAGAIN || errno == EINTR) {
                continuation.resume(returning: nil)
            } else if count > 0 {
                packet.count = count
                continuation.resume(returning: packet)
            } else {
                continuation.resume(throwing: PulseError.configuration)
            }
        }
    }
}

/// A transport error of the sending side of `relay`, told apart from the same error of the reader, with
/// the moment the sending side caught it: the reader's waiting time is counted from there.
private struct SenderDropped: Error {
    let error: PulseError
    let at: ContinuousClock.Instant
}

extension PulseSession {
    private func incoming(_ fd: Int32, _ address: UInt32) async throws {
        while !Task.isCancelled {
            let frame = try await nextFrame()
            guard frame.vendor == Frame.juniper else { throw PulseError.malformedFrame }
            switch frame.type {
            case 4:
                guard let data = TunnelPacket.incoming(frame.payload, address: address) else { continue }
                let written = data.withUnsafeBytes { send(fd, $0.baseAddress, $0.count, MSG_DONTWAIT) }
                if written < 0 && (errno == EAGAIN || errno == ENOBUFS || errno == EINTR) { continue }
                guard written == data.count else { throw PulseError.configuration }
            case 0x93: throw PulseError.sessionEnded(errorType: SessionEnd.errorType(frame.payload))
            case 0x96: continue
            case 1:
                // An optional ESP rekey does not change the TLS-only link.
                guard try frame.payload.number(16, as: UInt32.self) == 0x2120_2400 else {
                    throw PulseError.configuration
                }
            default: throw PulseError.unsupported
            }
        }
    }

    private func outgoing(_ fd: Int32, channel: Int32, address: UInt32) async throws {
        while !Task.isCancelled {
            guard let packet = try await readDevice(device: fd, channel: channel),
                let payload = TunnelPacket.outgoing(packet, address: address)
            else { continue }
            try await sendFrame(Frame.juniper, 4, payload)
        }
    }

    /// How long the reader may still raise the end of the session after a transport error of the sender.
    /// Data that has already arrived is read at once; the time only lets the reader get its turn. When
    /// the reader fails too, as it usually does when the network really dropped, nothing is waited for.
    package static let endNoticeGrace: Duration = .milliseconds(500)

    /// Which error the transfer reports once its sending side has failed with a transport error. The end
    /// of the session wins when the reader raised it no later than the deadline. The moment is recorded
    /// where the reader raises it, so the answer does not depend on when the result is picked up.
    package static func afterSendFailure(
        _ sendError: PulseError, deadline: ContinuousClock.Instant,
        reader: (error: PulseError, at: ContinuousClock.Instant)?
    ) -> PulseError {
        guard let reader, case .sessionEnded = reader.error, reader.at <= deadline else { return sendError }
        return reader.error
    }

    package func relay(
        device: Int32, channel: Int32, plan: TunnelPlan, grace: Duration = PulseSession.endNoticeGrace
    ) async throws {
        guard case .complete = authentication else { throw PulseError.loginRequired }
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                do {
                    try await self.incoming(device, plan.address)
                } catch let error as PulseError {
                    throw ReaderFailed(error: error, at: ContinuousClock.now)
                }
            }
            group.addTask {
                do {
                    try await self.outgoing(device, channel: channel, address: plan.address)
                } catch let error as PulseError where error == .disconnected || error == .transport {
                    throw SenderDropped(error: error, at: ContinuousClock.now)
                }
            }
            defer {
                group.cancelAll()
                close()
            }
            do {
                _ = try await group.next()
            } catch let failed as ReaderFailed {
                // The reader failed first: its error is the result, and nothing is waited for.
                throw failed.error
            } catch let dropped as SenderDropped {
                // A gateway that ends the session sends a 0x93 frame and may close the connection at once.
                // The sender can then fail before the reader has read the frame that already arrived, and
                // the end of the session would be taken for a network drop. Give the reader a moment:
                // only an end of session it raises in time replaces the transport error of the sender.
                // The deadline is counted once, from the moment the sending side caught its error, and is
                // used for the timer and for the decision. A cancelled transfer does not wait for it.
                let deadline = dropped.at + grace
                group.addTask { try await Task.sleep(until: deadline, clock: .continuous) }
                var reader: (error: PulseError, at: ContinuousClock.Instant)?
                do {
                    _ = try await group.next()
                } catch let failed as ReaderFailed {
                    reader = (failed.error, failed.at)
                } catch {}
                throw Self.afterSendFailure(dropped.error, deadline: deadline, reader: reader)
            }
        }
    }
}

/// An error of the reading side of `relay`, with the moment it was raised.
private struct ReaderFailed: Error {
    let error: PulseError
    let at: ContinuousClock.Instant
}

/// The gateway ends a session, established or still being set up, with a Juniper frame of type 0x93 whose
/// payload is the text
/// `errorType=<decimal> errorString=<text>`. Only the number is read. The text is server-supplied and is dropped here.
enum SessionEnd {
    private static let prefix = Array("errorType=".utf8)

    /// The decimal number after `errorType=`. Nil when the payload does not have that form, or when the
    /// number does not fit in 32 bits. Every digit is read, so leading zeros do not hide a value.
    static func errorType(_ payload: Data) -> UInt32? {
        guard payload.starts(with: prefix) else { return nil }
        var value: UInt32 = 0
        var seen = false
        for byte in payload.dropFirst(prefix.count) {
            guard byte >= 0x30, byte <= 0x39 else { break }
            let (scaled, overflowed) = value.multipliedReportingOverflow(by: 10)
            let (next, carried) = scaled.addingReportingOverflow(UInt32(byte - 0x30))
            guard !overflowed, !carried else { return nil }
            value = next
            seen = true
        }
        return seen ? value : nil
    }
}

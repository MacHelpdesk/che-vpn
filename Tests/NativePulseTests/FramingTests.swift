import Foundation
import Testing

@testable import NativePulse

// Synthetic protocol vectors. The real connection supplied only aggregate length/format observations.
let versionReply = Data([0, 0, 0x55, 0x97, 0, 0, 0, 2, 0, 0, 0, 20, 0, 0, 0, 0, 0, 0, 0, 2])
let emptyFrame = Data([0, 0, 0x0a, 0x4c, 0, 0, 0, 0x8f, 0, 0, 0, 16, 0, 0, 0, 1])
let upgradeReply = Data(
    "HTTP/1.1 101 Switching Protocols\r\nConnection: Upgrade\r\nUpgrade: IF-T/TLS 1.0\r\n\r\n".utf8)

@Test func versionBodyInASecondTLSReadIsRequiredForSuccess() throws {
    var decoder = FrameDecoder()
    try decoder.feed(versionReply.prefix(16))
    #expect(try decoder.pop() == nil)
    try decoder.feed(versionReply.suffix(4))
    let reply = try #require(try decoder.pop())
    #expect(try VersionExchange.accept(reply) == 2)
    #expect(try decoder.pop() == nil)
    try decoder.finish()
}

@Test func allSplitPointsAndCoalescedRecordsPreserveBoundaries() throws {
    for split in 0...versionReply.count {
        var decoder = FrameDecoder()
        try decoder.feed(versionReply.prefix(split))
        try decoder.feed(versionReply.dropFirst(split) + emptyFrame)
        let a = try #require(try decoder.pop())
        #expect(try VersionExchange.accept(a) == 2)
        let b = try #require(try decoder.pop())
        #expect(b.vendor == 0xa4c && b.type == 0x8f && b.sequence == 1 && b.payload.isEmpty)
        #expect(try decoder.pop() == nil)
    }
}

@Test func oneByteChunksNeverBecomeFalsePositives() throws {
    var decoder = FrameDecoder()
    for byte in versionReply.dropLast() {
        try decoder.feed(Data([byte]))
        #expect(try decoder.pop() == nil)
    }
    #expect(throws: PulseError.disconnected) { try decoder.finish() }
}

@Test func refusesInvalidLengthsRegardlessOfDelivery() {
    for bad: [UInt8] in [[0, 0, 0, 0], [0, 0, 0, 15], [0, 16, 0, 1], [255, 255, 255, 255]] {
        var invalid = versionReply
        invalid.replaceSubrange(8..<12, with: bad)
        #expect(throws: PulseError.malformedFrame) {
            var decoder = FrameDecoder()
            try decoder.feed(invalid)
            _ = try decoder.pop()
        }
    }
}

@Test func negotiationChecksTypeVendorAndSelectedVersion() throws {
    #expect(
        VersionExchange.request == Data([0, 0, 0x55, 0x97, 0, 0, 0, 1, 0, 0, 0, 20, 0, 0, 0, 0, 0, 1, 2, 2]))
    for (index, value): (Int, UInt8) in [(2, 2), (7, 6), (19, 0), (19, 3)] {
        var v = versionReply
        v[index] = value
        var decoder = FrameDecoder()
        try decoder.feed(v)
        let frame = try #require(try decoder.pop())
        #expect(throws: PulseError.invalidVersion) { try VersionExchange.accept(frame) }
    }
}

@Test func upgradeCanBeSplitAndShareTheFirstFrame() throws {
    for split in 0..<upgradeReply.count {
        var decoder = UpgradeDecoder()
        try #require(try decoder.feed(upgradeReply.prefix(split)) == nil)
        let rest = try decoder.feed(upgradeReply.dropFirst(split) + versionReply)
        try #require(rest == versionReply)
    }
}

@Test func rejectsRedirectsAndUnexpectedUpgradeTargets() {
    for response in [
        "HTTP/1.1 302 Found\r\nLocation: https://other.invalid\r\n\r\n",
        "HTTP/1.1 200 OK\r\n\r\n",
        "HTTP/1.1 101 OK\r\nUpgrade: other\r\n\r\n",
        "HTTP/1.1 101 OK\r\nUpgrade: IF-T/TLS 1.0\r\nUpgrade: other\r\n\r\n",
    ] {
        #expect(throws: PulseError.httpUpgrade) {
            var decoder = UpgradeDecoder()
            _ = try decoder.feed(Data(response.utf8))
        }
    }
    #expect(throws: PulseError.denied) {
        var decoder = UpgradeDecoder()
        _ = try decoder.feed(Data("HTTP/1.1 403 Forbidden\r\n\r\n".utf8))
    }
    #expect(throws: PulseError.httpUpgrade) {
        var decoder = UpgradeDecoder()
        _ = try decoder.feed(Data(repeating: 65, count: 32769))
    }
}

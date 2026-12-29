import Foundation
import OSLog
import Testing

@testable import NativePulse

// spectra-scenario: tunnel-start / The tunnel program did not arrive
// spectra-scenario: tunnel-start / The tunnel program did not arrive / what the tunnel program writes
@Test func theTunnelProgramSaysHowFarItCame() {
    // The arguments, whether it runs as root, whether it can be prepared, the channel it reaches, what it writes, and
    // its exit status.
    let given = ["501", "4242", "/private/tmp/che-vpn.XXXX/socket"]
    let rows: [([String], Bool, Bool, Int32, [StartRecord], Int32)] = [
        (given, false, true, 7, [.started, .refused], 64),
        (Array(given.prefix(2)), true, true, 7, [.started, .refused], 64),
        (["0", "4242", given[2]], true, true, 7, [.started, .refused], 64),
        (["501", "-1", given[2]], true, true, 7, [.started, .refused], 64),
        (given, true, false, 7, [.started, .unprepared], 1),
        (given, true, true, -1, [.started, .notConnected], 1),
        (given, true, true, 7, [.started, .connected, .ended], 68),
    ]
    for (index, row) in rows.enumerated() {
        var written = [StartRecord]()
        var served = [Int32]()
        let status = TunnelProgram.run(
            row.0, asRoot: row.1, prepare: { row.2 },
            dial: { path, uid, pid in
                #expect(path == given[2] && uid == 501 && pid == 4242)
                return row.3
            },
            serve: {
                served.append($0)
                #expect(written.last == .connected)
                return 68
            }, record: { written.append($0) })
        #expect(status == row.5 && written == row.4, "row \(index + 1)")
        #expect(served == (row.4.contains(.connected) ? [7] : []), "row \(index + 1)")
    }
}

// spectra-scenario: tunnel-start / The tunnel program did not arrive
@Test func aRecordIsOneOfTheFixedSentences() {
    let sentences = StartRecord.allCases.map(\.rawValue)
    #expect(Set(sentences).count == sentences.count)
    for sentence in sentences {
        #expect(sentence.hasPrefix("tunnel program: ") || sentence.hasPrefix("sign-in program: "), "\(sentence)")
        #expect(!sentence.contains { $0.isNumber || "/%\\".contains($0) }, "\(sentence)")
    }
}

// spectra-scenario: tunnel-start / A record is written
@Test func aRecordIsKeptByTheLogOfTheSystem() async throws {
    let begin = Date.now
    for record in StartRecord.allCases { StartRecord.write(record) }
    let store = try OSLogStore(scope: .currentProcessIdentifier)
    // As the README tells the person to look for them.
    let ours = NSPredicate(format: "subsystem == %@", "org.psychquant.che-vpn")
    var found = [OSLogEntryLog]()
    for _ in 0..<100 where found.count < StartRecord.allCases.count {
        try await Task.sleep(for: .milliseconds(50))
        found = try store.getEntries(at: store.position(date: begin), matching: ours).compactMap { $0 as? OSLogEntryLog }
    }
    #expect(found.map(\.composedMessage) == StartRecord.allCases.map(\.rawValue))
    // Kept on the disk, where `log show` finds them later: not only in memory, as those for debugging are.
    #expect(found.allSatisfy { $0.level == .notice })
}

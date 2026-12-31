import Foundation
import OSLog
import Testing

@testable import NativePulse

// spectra-scenario: tunnel-start / The tunnel program did not arrive
@Test func aRecordIsOneOfTheFixedSentences() {
    let sentences = StartRecord.allCases.map(\.rawValue)
    #expect(Set(sentences).count == sentences.count)
    for sentence in sentences {
        #expect(["tunnel program: ", "sign-in program: "].contains { sentence.hasPrefix($0) }, "\(sentence)")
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

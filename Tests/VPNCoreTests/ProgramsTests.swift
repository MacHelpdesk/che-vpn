import Foundation
import Testing

@testable import VPNCore

// spectra-scenario: packaging / The command starts the other programs
// spectra-scenario: packaging / The command starts the other programs / where the other programs are
@Test func theOtherProgramsAreFoundFromTheCommand() throws {
    // As links are resolved: Foundation leaves out /private.
    let root = URL(fileURLWithPath: "/tmp/che-vpn-programs-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let link = root.appendingPathComponent("bin/che-vpn")
    func lead(to program: URL) throws -> Command.Programs {
        for item in [link, program] {
            try FileManager.default.createDirectory(at: item.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        try Data().write(to: program)
        try? FileManager.default.removeItem(at: link)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: program)
        return Command.Programs(beside: link)
    }
    // In a build they are beside it, and there is no application.
    let build = try lead(to: root.appendingPathComponent("build/che-vpn"))
    #expect(build.application == nil)
    #expect(build.login.path == root.path + "/build/che-vpn-login" && build.tunnel.path == root.path + "/build/che-vpn-tunnel")
    // The same link after an installation: a program that was started before it finds the version that is there now.
    let installed = try lead(to: root.appendingPathComponent("Che VPN.app/Contents/Helpers/che-vpn"))
    #expect(installed.application?.path == root.path + "/Che VPN.app")
    #expect(installed.login.path == root.path + "/Che VPN.app/Contents/MacOS/che-vpn-login")
    #expect(installed.tunnel.path == root.path + "/Che VPN.app/Contents/MacOS/che-vpn-tunnel")
}

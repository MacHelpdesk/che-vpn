import CryptoKit
import Foundation
import Installing

/// The names under which the four programs are signed. The launcher of the plugin asks for the same ones.
package enum Identity {
    package static let cli = "org.psychquant.che-vpn.cli"
    package static let login = "org.psychquant.che-vpn.login"
    package static let tunnel = "org.psychquant.che-vpn.tunnel"
    package static let engine = "org.psychquant.che-vpn.wireguard"
    package static let service = "org.psychquant.che-vpn.service"
}

/// How the programs are signed: for this Mac only, or with the Developer ID of the publisher for a release.
package enum Signing: Equatable {
    case local
    case developerID(String)

    func arguments(_ name: String) -> [String] {
        switch self {
        case .local: ["--force", "--sign", "-", "--identifier", name]
        // The hardened runtime and a time stamp of Apple are what the notary service asks for.
        case .developerID(let identity):
            ["--force", "--sign", identity, "--identifier", name, "--options", "runtime", "--timestamp"]
        }
    }
}

/// The layout that is installed and released: the application `Che VPN.app`, with the program `che-vpn` in it.
package enum Layout {
    /// Carries the traffic of an outward connection.
    package static let engine = "che-vpn-wireguard"
    /// The directories of the sources of each program.
    static let programs = [
        "che-vpn": ["Sources/VPNCore", "Sources/CheVPN", "Sources/Installing", "Sources/Version"],
        "che-vpn-login": ["Sources/VPNCore", "Sources/CheVPNLogin", "Sources/NativePulse", "Sources/LocalChannel", "Sources/Installing", "Sources/Version"],
        "che-vpn-tunnel": ["Sources/CheVPNTunnel", "Sources/NativePulse", "Sources/LocalChannel", "Sources/Version"],
        engine: ["wireguard", "Sources/Version"],
    ]

    /// What the system is told about the background service: it is started when it is asked for.
    static var service: [String: Any] {
        [
            "Label": Identity.service, "BundleProgram": "Contents/MacOS/che-vpn-tunnel",
            "ProgramArguments": ["che-vpn-tunnel", "--service"], "MachServices": [Identity.service: true],
        ]
    }

    package static func application(_ root: URL) -> URL { root.appendingPathComponent(Installer.application) }
    /// Not beside the program that the application names as its own: this one is no application.
    package static func command(_ root: URL) -> URL { application(root).appendingPathComponent(Installer.command) }

    /// Refuses programs that are older than their sources: never a new helper together with an old program.
    package static func fresh(project: URL, products: URL) throws {
        let files = FileManager.default
        for (program, modules) in programs.sorted(by: { $0.key < $1.key }) {
            var newest = Date.distantPast
            for module in modules {
                let directory = project.appendingPathComponent(module)
                var sources = 0
                let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey]
                var unread: Error?
                let found = files.enumerator(
                    at: directory, includingPropertiesForKeys: Array(keys), errorHandler: { unread = $1; return false })
                while let file = found?.nextObject() as? URL {
                    guard ["swift", "c", "h", "go", "mod", "sum"].contains(file.pathExtension) else { continue }
                    let values = try file.resourceValues(forKeys: keys)
                    guard values.isRegularFile == true else { continue }
                    // One without a date counts as new.
                    newest = max(newest, values.contentModificationDate ?? .distantFuture)
                    sources += 1
                }
                // Without a source there is nothing to compare with, and any old program would pass.
                guard sources > 0, unread == nil else { throw Refusal("找不到 \(module) 的原始碼。") }
            }
            let built = products.appendingPathComponent(program)
            let values = try? built.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey])
            guard values?.isRegularFile == true, let date = values?.contentModificationDate, date >= newest else {
                throw Refusal("請先用 make build 建置：\(program) 不在，或比原始碼舊。")
            }
        }
    }

    /// Puts the four programs, the icon, the licences and the description of the application into `root`, and signs them.
    package static func assemble(project: URL, products: URL, into root: URL, signing: Signing) throws {
        let files = FileManager.default
        try fresh(project: project, products: products)
        let app = application(root)
        let mac = app.appendingPathComponent("Contents/MacOS")
        let resources = app.appendingPathComponent("Contents/Resources")
        try files.createDirectory(at: mac, withIntermediateDirectories: true)
        try files.createDirectory(at: resources, withIntermediateDirectories: false)
        let command = command(root)
        try files.createDirectory(at: command.deletingLastPathComponent(), withIntermediateDirectories: false)
        // The licence asks for its text with every copy, also with one that comes without this repository.
        for item in ["Resources/CheVPN.icns", "LICENSE"] {
            try Data(contentsOf: project.appendingPathComponent(item))
                .write(to: resources.appendingPathComponent(Links.name(item)))
        }
        try Data(try Notices.text(project: project).utf8).write(to: resources.appendingPathComponent(Notices.name))
        for target in [command] + ["che-vpn-login", "che-vpn-tunnel", engine].map(mac.appendingPathComponent) {
            // The bytes only: no attribute of the built file comes along.
            try Data(contentsOf: products.appendingPathComponent(target.lastPathComponent)).write(to: target)
            try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
        }
        let words = try Tool.run(command.path, ["--version"]).text.split(separator: " ")
        guard words.count == 2, words[0] == "che-vpn" else { throw Refusal("che-vpn --version 的輸出不是預期的格式。") }
        let version = words[1].trimmingCharacters(in: .whitespacesAndNewlines)
        let info: [String: Any] = [
            "CFBundleDevelopmentRegion": "zh_TW", "CFBundleName": "Che VPN", "CFBundleDisplayName": "Che VPN",
            "CFBundlePackageType": "APPL", "CFBundleIconFile": "CheVPN.icns", "CFBundleExecutable": "che-vpn-login",
            "CFBundleIdentifier": Identity.login, "CFBundleShortVersionString": version, "CFBundleVersion": "5",
            "NSHighResolutionCapable": true, "LSMinimumSystemVersion": "15.0", "NSPrincipalClass": "NSApplication",
            "NSSupportsAutomaticTermination": false, "NSSupportsSuddenTermination": false,
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Contents/Info.plist"))
        let services = app.appendingPathComponent("Contents/Library/LaunchDaemons")
        try files.createDirectory(at: services, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: service, format: .xml, options: 0)
            .write(to: services.appendingPathComponent(Identity.service + ".plist"))
        // From the inside out: the signature of the application covers the others as they are then.
        try sign(mac.appendingPathComponent("che-vpn-tunnel"), Identity.tunnel, signing)
        try sign(mac.appendingPathComponent(engine), Identity.engine, signing)
        try sign(command, Identity.cli, signing)
        try sign(app, Identity.login, signing)
    }

    static func sign(_ item: URL, _ name: String, _ signing: Signing) throws {
        try Tool.run("/usr/bin/codesign", signing.arguments(name) + [item.path])
    }

    /// Sixteen hexadecimal digits over the names and the contents: the same build gets the same directory.
    package static func digest(_ root: URL) throws -> String {
        var names: [String] = []
        let found = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey])
        let base = root.resolvingSymlinksInPath().path
        while let file = found?.nextObject() as? URL {
            guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
            names.append(String(file.resolvingSymlinksInPath().path.dropFirst(base.count + 1)))
        }
        var hash = SHA256()
        for name in names.sorted() {
            hash.update(data: Data(name.utf8))
            hash.update(data: try Data(contentsOf: root.appendingPathComponent(name)))
        }
        return String(hash.finalize().map { String(format: "%02x", $0) }.joined().prefix(16))
    }

    /// Assembles, checks, and keeps the result as `.build/che-vpn-build-<digest>`, to which `.build/package` leads.
    package static func stage(project: URL, products: URL, signing: Signing = .local) throws -> URL {
        let files = FileManager.default
        let build = project.appendingPathComponent(".build")
        let scratch = build.appendingPathComponent(".che-vpn-stage-\(UUID().uuidString)")
        try files.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: scratch) }
        let root = scratch.appendingPathComponent("output")
        try assemble(project: project, products: products, into: root, signing: signing)
        try BundleCheck.run(root)
        let artifact = build.appendingPathComponent("che-vpn-build-" + (try digest(root)))
        if !files.fileExists(atPath: artifact.path) { try files.moveItem(at: root, to: artifact) }
        try Links.put(
            build.appendingPathComponent("package").path, to: artifact.path,
            permitted: { Links.parent($0) == build.path && Links.name($0).hasPrefix("che-vpn-build-") })
        return artifact
    }
}

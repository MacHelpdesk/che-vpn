import Foundation
import Packaging

/// The packaging of Che VPN. check and release-verify look at the path they are given and work anywhere; the others
/// need the directory of the sources.
///   che-vpn-package stage [--install] [--products DIR]
///   che-vpn-package check DIR
///   che-vpn-package release-sign --identity ID [--products DIR]
///   che-vpn-package release-notarize --profile NAME
///   che-vpn-package release-finish
///   che-vpn-package release-verify ARCHIVE VERSION
var arguments = Array(CommandLine.arguments.dropFirst())
@MainActor func option(_ name: String) -> String? {
    guard let at = arguments.firstIndex(of: name), at + 1 < arguments.count else { return nil }
    let value = arguments[at + 1]
    arguments.removeSubrange(at...at + 1)
    return value
}
@MainActor func flag(_ name: String) -> Bool {
    guard let at = arguments.firstIndex(of: name) else { return false }
    arguments.remove(at: at)
    return true
}

let project = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
/// Asked for by the commands that take it, after their other options: a value that looks like an option is a value.
@MainActor func products() -> URL {
    option("--products").map { URL(fileURLWithPath: $0) } ?? project.appendingPathComponent(".build/release")
}
let work = project.appendingPathComponent(".build/release-work")
@MainActor func needsSources() throws {
    guard FileManager.default.fileExists(atPath: project.appendingPathComponent("Package.swift").path) else {
        throw Refusal("請在 che-vpn 的原始碼目錄執行。")
    }
}
do {
    let command = arguments.isEmpty ? "" : arguments.removeFirst()
    switch command {
    case "stage":
        let products = products()
        let install = flag("--install")
        guard arguments.isEmpty else { throw Refusal("不認得的引數：\(arguments.joined(separator: " "))") }
        try needsSources()
        let artifact = try Layout.stage(project: project, products: products)
        if install { print("已安裝 " + (try Installation.install(artifact))) }
    case "check":
        guard arguments.count == 1 else { throw Refusal("用法：che-vpn-package check <目錄>") }
        try BundleCheck.run(URL(fileURLWithPath: NSString(string: arguments[0]).expandingTildeInPath))
        print("Bundle OK")
    case "release-sign":
        let identity = option("--identity")
        let products = products()
        guard let identity, arguments.isEmpty else {
            throw Refusal("用法：che-vpn-package release-sign --identity <Developer ID> [--products <目錄>]")
        }
        try needsSources()
        let made = try Release.alone(in: project) {
            try Release.sign(project: project, products: products, identity: identity)
        }
        print("已簽章，尚未公證：" + made.appendingPathComponent("submission.zip").path)
    case "release-notarize":
        guard let profile = option("--profile"), arguments.isEmpty else {
            throw Refusal("用法：che-vpn-package release-notarize --profile <鑰匙圈裡的公證設定名稱>")
        }
        try needsSources()
        try Release.alone(in: project) { try Release.notarize(work: work, profile: profile) }
        print("公證通過。")
    case "release-finish":
        guard arguments.isEmpty else { throw Refusal("用法：che-vpn-package release-finish") }
        try needsSources()
        let archive = try Release.alone(in: project) { try Release.finish(project: project, work: work) }
        print("發布檔：" + archive.path)
    case "release-verify":
        guard arguments.count == 2 else { throw Refusal("用法：che-vpn-package release-verify <發布檔> <版本>") }
        try Release.verify(archive: URL(fileURLWithPath: arguments[0]), version: arguments[1])
        print("Release OK")
    default:
        throw Refusal("用法：che-vpn-package stage [--install] | check <目錄> | release-sign | release-notarize | release-finish | release-verify")
    }
} catch let refusal as Refusal {
    FileHandle.standardError.write(Data((refusal.description + "\n").utf8))
    exit(1)
} catch {
    FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
    exit(1)
}

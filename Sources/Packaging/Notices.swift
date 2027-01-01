import Foundation
import Installing

/// The licences of the packages the programs are built with. They ask that their text comes with every copy.
///
/// Written anew for every layout, from the packages this build has used: a list kept by hand would stay as it was when
/// a package changes. All pinned packages are named, also one that no program links: which of them end up in a program
/// cannot be read from the program with certainty, and a text too many does no harm.
package enum Notices {
    package static let name = "THIRD-PARTY-NOTICES.txt"

    struct Pins: Decodable {
        struct Pin: Decodable {
            struct State: Decodable {
                let revision: String
                let version: String?
            }
            let identity: String
            let location: String
            let state: State
        }
        let pins: [Pin]
    }

    /// The text for the packages of `Package.resolved`, from their sources in `.build/checkouts`.
    package static func text(project: URL) throws -> String {
        guard let data = try? Data(contentsOf: project.appendingPathComponent("Package.resolved")),
            let pins = try? JSONDecoder().decode(Pins.self, from: data).pins
        else { throw Refusal("無法讀取 Package.resolved，不能產生第三方聲明。") }
        // What a package holds of others without their licence is kept in this repository.
        let own = project.appendingPathComponent("Resources/notices")
        let named = (try? FileManager.default.contentsOfDirectory(atPath: own.path)) ?? []
        if let left = named.sorted().first(where: { name in !name.hasPrefix(".") && name != "go" && !pins.contains { $0.identity == name } }) {
            throw Refusal("Resources/notices/\(left) 不屬於任何一個用到的套件。套件換了的話，請一起更新這個資料夾。")
        }
        var parts = [
            """
            Che VPN 使用的第三方軟體

            Che VPN 的程式用下列套件建置。這裡是每個套件的授權條款與聲明，照原文收錄；有些套件不一定包含在程式裡。
            Che VPN 自己的授權條款在同一個資料夾的 LICENSE。
            """
        ]
        for pin in pins.sorted(by: { $0.identity < $1.identity }) {
            let checkout = project.appendingPathComponent(".build/checkouts").appendingPathComponent(folder(pin.location))
            let head = try? String(contentsOf: checkout.appendingPathComponent(".git/HEAD"), encoding: .utf8)
            guard head?.trimmingCharacters(in: .whitespacesAndNewlines) == pin.state.revision else {
                throw Refusal("套件 \(pin.identity) 的原始碼不是 Package.resolved 裡的那一版。請先執行 swift package resolve 再建置。")
            }
            let found = try texts(checkout)
            // Its own licence: a notice does not say it, and one further down is of code of others in the package.
            guard found.contains(where: { isLicence($0.name) }) else {
                throw Refusal("套件 \(pin.identity) 的最上層找不到授權條款，不能產生第三方聲明。")
            }
            parts.append(
                String(repeating: "=", count: 78) + "\n\(pin.identity) \(pin.state.version ?? pin.state.revision)\n\(pin.location)")
            for (name, text) in found + (try texts(own.appendingPathComponent(pin.identity), all: true)) {
                parts.append("--- \(name)\n\n" + text.trimmingCharacters(in: .newlines))
            }
        }
        parts += try modules(project: project, own: own)
        return parts.joined(separator: "\n\n") + "\n"
    }

    /// The same for what `che-vpn-wireguard` is built with: the modules of Go, and Go itself, whose runtime is in it.
    private static func modules(project: URL, own: URL) throws -> [String] {
        guard let list = try? String(contentsOf: project.appendingPathComponent("wireguard/go.mod"), encoding: .utf8) else {
            throw Refusal("無法讀取 wireguard/go.mod，不能產生第三方聲明。")
        }
        let required = list.split(whereSeparator: \.isNewline).compactMap {
            $0.wholeMatch(of: /\s*(?:require\s+)?([^\s()]+\.[^\s()]+\/[^\s()]+)\s+(v[^\s]+)(?:\s*\/\/.*)?/)
        }.map { (path: String($0.1), version: String($0.2)) }
        guard !required.isEmpty else { throw Refusal("wireguard/go.mod 沒有列出任何模組，不能產生第三方聲明。") }
        func part(
            _ title: String, _ address: String, _ found: [(name: String, text: String)], more: [(name: String, text: String)] = []
        ) throws -> [String] {
            guard found.contains(where: { isLicence($0.name) }) else {
                throw Refusal("找不到 \(title) 的授權條款，不能產生第三方聲明。請先用 make build 建置。")
            }
            return [String(repeating: "=", count: 78) + "\n\(title)\n\(address)"]
                + (found + more).map { "--- \($0.name)\n\n" + $0.text.trimmingCharacters(in: .newlines) }
        }
        // Beside the licence of Go: what the licence of a module leaves out, such as who holds the copyright.
        let go = own.appendingPathComponent("go")
        var parts = [String]()
        for (path, version) in required.sorted(by: { $0.path < $1.path }) {
            // Go writes a capital letter as "!" and the small one: some disks do not tell them apart.
            let folder = path.map { $0.isUppercase ? "!" + $0.lowercased() : String($0) }.joined() + "@" + version
            let sources = project.appendingPathComponent(".build/go/pkg/mod").appendingPathComponent(folder)
            parts += try part("\(path) \(version)", "https://\(path)", texts(sources), more: texts(go.appendingPathComponent(path), all: true))
        }
        return try parts + part("Go", "https://go.dev", texts(go))
    }

    /// The directory of a package: the last part of its address, as SwiftPM names it.
    static func folder(_ location: String) -> String {
        let last = Links.name(location)
        return last.hasSuffix(".git") ? String(last.dropLast(4)) : last
    }

    /// The licence of the package itself: at the top, or in a directory for licences there.
    static func isLicence(_ path: String) -> Bool {
        let parts = path.split(separator: "/").map(String.init)
        let other = ["notice", "readme"].contains { parts[parts.count - 1].lowercased().hasPrefix($0) }
        return !other && (parts.count == 1 || isDirectory(parts[0]))
    }
    private static func isDirectory(_ name: String) -> Bool { name.wholeMatch(of: /licen[sc]es?/.ignoresCase()) != nil }

    /// The licences and notices below a directory, the ones at its top first.
    static func texts(_ directory: URL, all: Bool = false) throws -> [(name: String, text: String)] {
        let files = FileManager.default
        guard let found = files.enumerator(atPath: directory.path) else { return [] }
        var names: [String] = []
        while let path = found.nextObject() as? String {
            let name = Links.name(path)
            if name.hasPrefix(".") {
                found.skipDescendants()
                continue
            }
            let kind = found.fileAttributes?[.type] as? FileAttributeType
            guard
                all || path.split(separator: "/").dropLast().contains(where: { isDirectory(String($0)) })
                    || name.wholeMatch(of: /(licen[sc]e|notice|copying)([-_.].*)?|licen[sc]es(\.(txt|md))?/.ignoresCase()) != nil
            else { continue }
            if kind == .typeDirectory { continue }
            // One that leads elsewhere is not followed, and not left out either.
            guard kind == .typeRegular else { throw Refusal("\(directory.lastPathComponent)/\(path) 不是一般的檔案，無法收錄。") }
            names.append(path)
        }
        let depth = { (path: String) in path.split(separator: "/").count }
        return try names.sorted { (depth($0), $0) < (depth($1), $1) }.map { path in
            guard let text = try? String(contentsOf: directory.appendingPathComponent(path), encoding: .utf8) else {
                throw Refusal("無法讀取 \(directory.lastPathComponent)/\(path)")
            }
            return (path, text)
        }
    }
}

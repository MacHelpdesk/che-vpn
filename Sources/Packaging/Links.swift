import Foundation

/// The links of an installation. Paths are compared as they are written: nothing is resolved or tidied, because the
/// launcher of the plugin compares them the same way.
package enum Links {
    /// A path with two slashes at the start is the same as with one, as the plugin writes it. A path without a slash
    /// at the start is relative to the link, and so another place. Compared byte by byte, as the launcher does: to Swift
    /// an accented letter is equal to the letter with the accent after it.
    package static func same(_ a: String, _ b: String) -> Bool {
        guard a.utf8.first == slash, b.utf8.first == slash else { return a.utf8.elementsEqual(b.utf8) }
        return a.utf8.drop { $0 == slash }.elementsEqual(b.utf8.drop { $0 == slash })
    }

    /// Taken apart byte by byte, as the launcher does: to Swift a slash and an accent after it are one character, and
    /// so no slash.
    static let slash = UInt8(ascii: "/")
    static func trimmed(_ path: String) -> Substring {
        var rest = Substring(path)
        while rest.utf8.count > 1, rest.utf8.last == slash { rest = rest[..<rest.utf8.index(before: rest.endIndex)] }
        return rest
    }
    package static func name(_ path: String) -> String {
        let rest = trimmed(path)
        return String(rest[(rest.utf8.lastIndex(of: slash).map { rest.utf8.index(after: $0) } ?? rest.startIndex)...])
    }
    package static func parent(_ path: String) -> String {
        let rest = trimmed(path)
        guard let slash = rest.utf8.lastIndex(of: slash) else { return "." }
        let head = trimmed(String(rest[..<slash]))
        return head.isEmpty ? "/" : String(head)
    }

    /// The name of the directory of a version: `che-vpn-build-` and sixteen hexadecimal digits, as the launcher of the
    /// plugin asks for it. A directory with another name belongs to someone else, also when it begins like that.
    package static func isBuild(_ name: String) -> Bool {
        let lead = "che-vpn-build-".utf8
        let digits = name.utf8.dropFirst(lead.count)
        return name.utf8.starts(with: lead) && digits.count == 16
            && digits.allSatisfy { (0x30...0x39).contains($0) || (0x61...0x66).contains($0) }
    }

    /// Refuses when `destination` is not free for a link. A file is never replaced, and a link only when `permitted`
    /// says that what it holds was put there by an installation of Che VPN.
    package static func ask(_ destination: String, permitted: (String) -> Bool) throws {
        let files = FileManager.default
        if let held = try? files.destinationOfSymbolicLink(atPath: destination) {
            guard permitted(held) else { throw Refusal("保留原有連結，未覆寫 \(destination)") }
        } else if (try? files.attributesOfItem(atPath: destination)) != nil {
            throw Refusal("保留原有檔案，未覆寫 \(destination)")
        }
    }

    /// Makes `destination` a link to `target` in one step, when it is free for that.
    package static func put(_ destination: String, to target: String, permitted: (String) -> Bool) throws {
        let files = FileManager.default
        try ask(destination, permitted: permitted)
        let pending = parent(destination) + "/.che-vpn-" + UUID().uuidString.lowercased()
        try files.createSymbolicLink(atPath: pending, withDestinationPath: target)
        guard rename(pending, destination) == 0 else {
            try? files.removeItem(atPath: pending)
            throw Refusal("無法更新連結 \(destination)")
        }
    }
}

/// `make install`: a copy in `~/.local/libexec`, the link `che-vpn` beside it, and the command in `~/.local/bin`.
package enum Installation {
    /// The home directory as it is written into the links. Empty parts and "." are dropped, ".." stays, and exactly
    /// two slashes at the start stay two: the launcher of the plugin reads the links with the same rule.
    package static func tidy(_ path: String) -> String {
        let parts = path.utf8.split(separator: Links.slash).map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "." }
        let slashes = path.utf8.prefix { $0 == Links.slash }.count
        let lead = slashes == 0 ? "" : slashes == 2 ? "//" : "/"
        let joined = lead + parts.joined(separator: "/")
        return joined.isEmpty ? "." : joined
    }
    package static var home: String { tidy(ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()) }

    /// Removes copies that an interrupted installation left. Only ones that no running installation can still need.
    static func removeLeftovers(_ base: String, before limit: Date = Date(timeIntervalSinceNow: -3600)) {
        let files = FileManager.default
        for name in (try? files.contentsOfDirectory(atPath: base)) ?? [] {
            let path = base + "/" + name
            guard name.hasPrefix(".che-vpn-"), UUID(uuidString: String(name.dropFirst(".che-vpn-".count))) != nil,
                let held = try? files.attributesOfItem(atPath: path), held[.type] as? FileAttributeType == .typeDirectory,
                let date = held[.creationDate] as? Date, date < limit
            else { continue }
            try? files.removeItem(atPath: path)
        }
    }

    @discardableResult
    package static func install(
        _ root: URL, home: String = Installation.home, check: (URL) throws -> Void = BundleCheck.run
    ) throws -> String {
        let files = FileManager.default
        let home = tidy(home)
        // As the launcher does. An empty or relative one would make links that lead from where they are.
        guard home.utf8.first == Links.slash, home.utf8.contains(where: { $0 != Links.slash }) else { throw Refusal("沒有設定家目錄。") }
        let base = home + "/.local/libexec"
        let destination = base + "/" + root.lastPathComponent
        let active = base + "/che-vpn"
        let command = home + "/.local/bin/che-vpn"
        let ofVersion = { (held: String) in Links.isBuild(Links.name(held)) && Links.same(held, base + "/" + Links.name(held)) }
        let ofCommand = { (held: String) in Links.same(held, active + "/che-vpn") }
        // Both before anything is changed.
        try Links.ask(active, permitted: ofVersion)
        try Links.ask(command, permitted: ofCommand)
        try files.createDirectory(atPath: base, withIntermediateDirectories: true)
        removeLeftovers(base)
        try files.createDirectory(atPath: home + "/.local/bin", withIntermediateDirectories: true)
        if files.fileExists(atPath: destination) { try check(URL(fileURLWithPath: destination)) } else {
            // Complete and checked before it comes to the place of a version: a copy that was interrupted never does.
            let pending = base + "/.che-vpn-" + UUID().uuidString.lowercased()
            defer { try? files.removeItem(atPath: pending) }
            // A new directory around the copy: the copy itself has the date of what was copied, and removeLeftovers of
            // another installation would take it for an old one.
            try files.createDirectory(atPath: pending, withIntermediateDirectories: false)
            let copy = pending + "/" + root.lastPathComponent
            try files.copyItem(atPath: root.path, toPath: copy)
            try check(URL(fileURLWithPath: copy))
            guard rename(copy, destination) == 0 else { throw Refusal("無法放到 \(destination)") }
        }
        // As the launcher does: the link of the command leads through the other one and changes nothing by itself. When
        // it cannot be made, the version in use stays.
        try Links.put(command, to: active + "/che-vpn", permitted: ofCommand)
        try Links.put(active, to: destination, permitted: ofVersion)
        return command
    }
}
